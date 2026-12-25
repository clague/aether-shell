"""Install or remove the aetherfox Firefox UI theme for the current user.

aetherfox is a separate repository (https://github.com/clague/aetherfox) that copies
userChrome.css, userContent.css, its JS helpers and user.js into a Firefox profile, plus two
fx-autoconfig files into /usr/lib/firefox. Existing files are overwritten, so keep a backup of
each one in Aether state and restore it on uninstall.
"""

import configparser
import hashlib
import io
import json
import os
import shutil
import subprocess
import tarfile
import tempfile
import urllib.request
from argparse import Namespace
from contextlib import contextmanager
from pathlib import Path

from aether_cli.utils.i18n import current_language, tr
from aether_cli.utils.io import confirm, fatal, info, warn
from aether_cli.utils.paths import atomic_write, c_state_dir

REPO_URL = "https://github.com/clague/aetherfox"
PINNED_COMMIT = "fb3b0845f160d5c9e1b11a25452e76d260407e35"
ARCHIVE_URL = f"{REPO_URL}/archive/{PINNED_COMMIT}.tar.gz"
MAX_ARCHIVE_BYTES = 20 * 1024 * 1024
FALLBACK_PROFILE = Path(".config/mozilla/firefox/dta72rsa.default-nightly")
SYSTEM_FILES = (
    ("system/firefox/config.js", Path("usr/lib/firefox/config.js")),
    (
        "system/firefox/defaults/pref/config-prefs.js",
        Path("usr/lib/firefox/defaults/pref/config-prefs.js"),
    ),
)


def manifest_path() -> Path:
    return c_state_dir / "aetherfox" / "installed.json"


def backup_dir() -> Path:
    return c_state_dir / "aetherfox" / "backups"


def system_root() -> Path:
    return Path(os.getenv("AETHERFOX_SYSTEM_ROOT", "/"))


def exists(path: Path) -> bool:
    return path.exists() or path.is_symlink()


def load_manifest() -> dict:
    path = manifest_path()
    if not path.is_file():
        return {"profiles": {}}
    try:
        data = json.loads(path.read_text())
    except (OSError, ValueError) as error:
        raise ValueError(
            tr(f"could not read {path}: {error}", f"无法读取 {path}：{error}")
        ) from error
    if not isinstance(data, dict) or not isinstance(data.get("profiles"), dict):
        raise ValueError(
            tr(f"invalid aetherfox manifest: {path}", f"无效的 aetherfox 清单：{path}")
        )
    return data


def save_manifest(data: dict) -> None:
    path = manifest_path()
    if not data.get("profiles"):
        try:
            path.unlink()
        except FileNotFoundError:
            pass
        cleanup_state_dirs()
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    atomic_write(path, json.dumps(data, indent=2) + "\n")


def cleanup_state_dirs() -> None:
    for folder in (backup_dir(), manifest_path().parent):
        try:
            folder.rmdir()
        except OSError:
            pass


def validate_source(root: Path) -> None:
    required = [
        root / "chrome",
        root / "user.js",
        *(root / source for source, _ in SYSTEM_FILES),
    ]
    missing = [str(path) for path in required if not path.exists()]
    if missing:
        raise ValueError(
            tr(
                f"invalid aetherfox source {root}; missing: {', '.join(missing)}",
                f"无效的 aetherfox 来源 {root}；缺少：{', '.join(missing)}",
            )
        )


def explicit_source(path_arg: str | None) -> Path | None:
    explicit = path_arg or os.getenv("AETHERFOX_SOURCE", "").strip()
    return Path(explicit).expanduser().resolve() if explicit else None


@contextmanager
def source_tree(path_arg: str | None):
    explicit = explicit_source(path_arg)
    if explicit is not None:
        validate_source(explicit)
        yield explicit
        return

    info(
        tr(
            f"Downloading aetherfox {PINNED_COMMIT[:7]} from {REPO_URL} …",
            f"正在从 {REPO_URL} 下载 aetherfox {PINNED_COMMIT[:7]}…",
        )
    )
    try:
        with urllib.request.urlopen(ARCHIVE_URL, timeout=30) as response:
            archive = response.read(MAX_ARCHIVE_BYTES + 1)
    except OSError as error:
        fatal(
            tr(f"could not download aetherfox: {error}", f"无法下载 aetherfox：{error}")
        )
    if len(archive) > MAX_ARCHIVE_BYTES:
        fatal(tr("aetherfox archive is too large", "aetherfox 压缩包过大"))

    with tempfile.TemporaryDirectory(prefix="aetherfox-") as tmp:
        try:
            with tarfile.open(fileobj=io.BytesIO(archive), mode="r:gz") as tar:
                tar.extractall(tmp, filter="data")
        except (tarfile.TarError, OSError) as error:
            fatal(
                tr(
                    f"could not unpack aetherfox: {error}",
                    f"无法解压 aetherfox：{error}",
                )
            )
        roots = [path for path in Path(tmp).iterdir() if path.is_dir()]
        if len(roots) != 1:
            fatal(tr("unexpected aetherfox archive layout", "aetherfox 压缩包结构异常"))
        validate_source(roots[0])
        yield roots[0]


def profiles_ini(path: Path) -> tuple[list[Path], Path | None]:
    parser = configparser.ConfigParser(interpolation=None)
    try:
        parser.read(path)
    except (OSError, configparser.Error):
        return [], None

    candidates: list[Path] = []
    default: Path | None = None

    for section in parser.sections():
        if section.startswith("Install"):
            value = parser.get(section, "Default", fallback="").strip()
            if value:
                candidate = Path(value).expanduser()
                if not candidate.is_absolute():
                    candidate = path.parent / candidate
                if candidate.is_dir():
                    default = candidate.resolve()

    for section in parser.sections():
        if not section.startswith("Profile"):
            continue
        value = parser.get(section, "Path", fallback="").strip()
        if not value:
            continue
        relative = parser.get(section, "IsRelative", fallback="1").strip() == "1"
        candidate = Path(value).expanduser()
        if relative or not candidate.is_absolute():
            candidate = path.parent / candidate
        if candidate.is_dir():
            candidates.append(candidate.resolve())
            if (
                default is None
                and parser.get(section, "Default", fallback="0").strip() == "1"
            ):
                default = candidate.resolve()

    return candidates, default


def known_profiles() -> tuple[list[Path], Path | None]:
    seen: list[Path] = []
    default: Path | None = None
    for base in (
        Path.home() / ".config" / "mozilla" / "firefox",
        Path.home() / ".mozilla" / "firefox",
    ):
        ini = base / "profiles.ini"
        if not ini.is_file():
            continue
        profiles, found_default = profiles_ini(ini)
        if default is None and found_default is not None:
            default = found_default
        for profile in profiles:
            if profile not in seen:
                seen.append(profile)
    return seen, default


def detect_profile() -> Path | None:
    explicit = os.getenv("FIREFOX_PROFILE", "").strip()
    if explicit:
        profile = Path(explicit).expanduser().resolve()
        return profile if profile.is_dir() else None

    seen, default = known_profiles()
    if default is not None:
        return default
    if len(seen) == 1:
        return seen[0]
    fallback = Path.home() / FALLBACK_PROFILE
    if not seen and fallback.is_dir():
        return fallback.resolve()
    return None


def resolve_profile(
    profile_arg: str | None, language: str, must_exist: bool = True
) -> Path:
    explicit = profile_arg or os.getenv("FIREFOX_PROFILE", "").strip()
    if explicit:
        profile = Path(explicit).expanduser().resolve()
        if must_exist and not profile.is_dir():
            fatal(
                tr(
                    f"Firefox profile not found: {profile}",
                    f"找不到 Firefox profile：{profile}",
                )
            )
        return profile

    seen, default = known_profiles()
    if default is not None:
        return default
    if len(seen) == 1:
        return seen[0]

    fallback = Path.home() / FALLBACK_PROFILE
    if not seen and fallback.is_dir():
        return fallback.resolve()

    if seen:
        listing = "\n".join(f"  {profile}" for profile in seen)
        fatal(
            tr(
                "multiple Firefox profiles found; pass --profile PATH:\n" + listing,
                "找到多个 Firefox profile；请用 --profile PATH 指定：\n" + listing,
                language,
            )
        )
    fatal(
        tr(
            "no Firefox profile found; pass --profile PATH or set FIREFOX_PROFILE",
            "找不到 Firefox profile；请传入 --profile PATH 或设置 FIREFOX_PROFILE",
            language,
        )
    )


def target_files(source: Path, profile: Path) -> dict[Path, Path]:
    targets: dict[Path, Path] = {}
    chrome = source / "chrome"
    for path in sorted(chrome.rglob("*")):
        if path.is_file() or path.is_symlink():
            targets[profile / "chrome" / path.relative_to(chrome)] = path

    targets[profile / "user.js"] = source / "user.js"
    root = system_root()
    for source_rel, target_rel in SYSTEM_FILES:
        targets[root / target_rel] = source / source_rel
    return targets


def writable(path: Path) -> bool:
    parent = path.parent
    while not parent.exists() and parent != parent.parent:
        parent = parent.parent
    return os.access(parent, os.W_OK)


def run_sudo(args: list[str]) -> None:
    try:
        subprocess.run(["sudo", *args], check=True)
    except (OSError, subprocess.CalledProcessError) as error:
        raise ValueError(f"sudo {' '.join(args)} failed: {error}") from error


def copy_file(source: Path, target: Path) -> None:
    if writable(target):
        target.parent.mkdir(parents=True, exist_ok=True)
        tmp = target.with_name(f".{target.name}.aetherfox.tmp")
        try:
            shutil.copy2(source, tmp)
            os.replace(tmp, target)
        finally:
            if exists(tmp):
                tmp.unlink(missing_ok=True)
    else:
        run_sudo(["install", "-Dm644", str(source), str(target)])


def backup_file(target: Path, backup: Path) -> None:
    try:
        backup.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(target, backup)
    except PermissionError:
        run_sudo(["cp", "-a", str(target), str(backup)])


def remove_file(target: Path) -> None:
    if not exists(target):
        return
    if writable(target):
        target.unlink()
    else:
        run_sudo(["rm", "-f", "--", str(target)])


def cleanup_empty_parents(target: Path, profile: Path) -> None:
    chrome = profile / "chrome"
    if not target.is_relative_to(chrome):
        return
    parent = target.parent
    try:
        while parent == chrome or chrome in parent.parents:
            parent.rmdir()
            if parent == chrome:
                break
            parent = parent.parent
    except OSError:
        pass


def ask(language: str, english: str, chinese: str) -> bool:
    try:
        return confirm(tr(english, chinese, language), default=False)
    except KeyboardInterrupt:
        return False


def install_plan(
    source: Path, profile: Path
) -> tuple[dict[Path, Path], list[Path], list[Path]]:
    targets = target_files(source, profile)
    collisions = sorted(target for target in targets if exists(target))
    system_paths = {system_root() / target_rel for _, target_rel in SYSTEM_FILES}
    system_targets = sorted(target for target in targets if target in system_paths)
    return targets, collisions, system_targets


def show_install_plan(
    language: str,
    source: Path,
    profile: Path,
    targets: dict[Path, Path],
    collisions: list[Path],
    system_targets: list[Path],
) -> None:
    info(
        tr(
            f"\naetherfox install\n  Source: {source}\n  Profile: {profile}\n"
            f"  Files to install: {len(targets)}",
            f"\naetherfox 安装\n  来源：{source}\n  Firefox profile：{profile}\n"
            f"  待安装文件数：{len(targets)}",
            language,
        ),
        prefix=False,
    )
    if system_targets:
        info(
            tr(
                "  System fx-autoconfig files (may ask for sudo):",
                "  系统级 fx-autoconfig 文件（可能需要 sudo）：",
                language,
            ),
            prefix=False,
        )
        for target in system_targets:
            info(f"    {target}", prefix=False)
    if collisions:
        info(
            tr(
                "Warning: these existing files will be overwritten:",
                "警告：以下现有文件将被覆盖：",
                language,
            ),
            prefix=False,
        )
        for target in collisions:
            info(f"  {target}", prefix=False)
        info(
            tr(
                f"Backups are kept in {backup_dir()} and restored by uninstall.",
                f"原文件会备份到 {backup_dir()}，卸载时会恢复。",
                language,
            ),
            prefix=False,
        )
    else:
        info(
            tr(
                "No existing files will be overwritten.",
                "不会覆盖现有文件。",
                language,
            ),
            prefix=False,
        )


def install_prepared(
    source: Path, profile: Path, language: str, manifest: dict | None = None
) -> None:
    targets = target_files(source, profile)
    manifest = load_manifest() if manifest is None else manifest
    key = str(profile)
    old_entries = {
        entry["target"]: entry
        for entry in manifest["profiles"].get(key, {}).get("entries", [])
        if isinstance(entry, dict) and isinstance(entry.get("target"), str)
    }

    entries = []
    for target, source_file in targets.items():
        old_entry = old_entries.get(str(target))
        backup: Path | None = None
        if old_entry is not None:
            value = old_entry.get("backup")
            backup = Path(value) if isinstance(value, str) and value else None
        if backup is None and exists(target):
            backup = backup_dir() / hashlib.sha256(str(target).encode()).hexdigest()
        if backup is not None and not backup.is_file() and exists(target):
            backup_file(target, backup)

        copy_file(source_file, target)
        entries.append(
            {
                "target": str(target),
                "backup": str(backup) if backup else None,
            }
        )

    manifest["profiles"][key] = {"entries": entries}
    save_manifest(manifest)
    info(
        tr(
            f"Installed aetherfox into {profile}. Restart Firefox to apply.",
            f"已将 aetherfox 安装到 {profile}，重启 Firefox 后生效。",
            language,
        )
    )


class Install:
    args: Namespace

    def __init__(self, args: Namespace) -> None:
        self.args = args

    def run(self) -> None:
        language = current_language()
        if (
            explicit_source(self.args.source) is None
            and not self.args.yes
            and not ask(
                language,
                "Download the pinned aetherfox archive from GitHub and continue?",
                "从 GitHub 下载固定版本的 aetherfox 压缩包并继续？",
            )
        ):
            info(
                tr(
                    "Cancelled; no files were changed.",
                    "已取消；没有修改任何文件。",
                    language,
                )
            )
            return
        with source_tree(self.args.source) as source:
            profile = resolve_profile(self.args.profile, language)
            manifest = load_manifest()
            targets, collisions, system_targets = install_plan(source, profile)
            show_install_plan(
                language, source, profile, targets, collisions, system_targets
            )

            if not self.args.yes and not ask(
                language,
                "Continue installing aetherfox into this profile?",
                "继续将 aetherfox 安装到此 Firefox profile？",
            ):
                info(
                    tr(
                        "Cancelled; no files were changed.",
                        "已取消；没有修改任何文件。",
                        language,
                    )
                )
                return

            install_prepared(source, profile, language, manifest)


class Uninstall:
    args: Namespace

    def __init__(self, args: Namespace) -> None:
        self.args = args

    def run(self) -> None:
        language = current_language()
        manifest = load_manifest()
        profiles = manifest["profiles"]
        if not profiles:
            info(tr("aetherfox is not installed.", "尚未安装 aetherfox。", language))
            return

        if self.args.profile:
            key = str(resolve_profile(self.args.profile, language, must_exist=False))
            if key not in profiles:
                fatal(
                    tr(
                        f"aetherfox is not installed for {key}",
                        f"该 profile 未安装 aetherfox：{key}",
                        language,
                    )
                )
        elif len(profiles) == 1:
            key = next(iter(profiles))
        else:
            listing = "\n".join(f"  {profile}" for profile in profiles)
            fatal(
                tr(
                    "aetherfox is installed in multiple profiles; pass --profile PATH:\n"
                    + listing,
                    "aetherfox 安装在多个 profile 中；请用 --profile PATH 指定：\n"
                    + listing,
                    language,
                )
            )

        entries = profiles[key].get("entries", [])
        restore_count = sum(1 for entry in entries if entry.get("backup"))
        remove_count = len(entries) - restore_count
        info(
            tr(
                f"\naetherfox uninstall\n  Profile: {key}\n"
                f"  Files: {len(entries)} ({restore_count} restored from backup, {remove_count} removed)",
                f"\naetherfox 卸载\n  Firefox profile：{key}\n"
                f"  文件数：{len(entries)}（恢复备份 {restore_count} 个，删除 {remove_count} 个）",
                language,
            ),
            prefix=False,
        )
        if not self.args.yes and not ask(
            language,
            "Continue uninstalling aetherfox from this profile?",
            "继续从此 Firefox profile 卸载 aetherfox？",
        ):
            info(
                tr(
                    "Cancelled; no files were changed.",
                    "已取消；没有修改任何文件。",
                    language,
                )
            )
            return

        profile = Path(key)
        for entry in entries:
            target = Path(entry["target"])
            backup = Path(entry["backup"]) if entry.get("backup") else None
            if backup is not None:
                if backup.is_file():
                    copy_file(backup, target)
                    try:
                        backup.unlink()
                    except OSError:
                        pass
                else:
                    warn(
                        tr(
                            f"backup missing, leaving {target} in place",
                            f"找不到备份，保留 {target}",
                            language,
                        )
                    )
            else:
                remove_file(target)
                cleanup_empty_parents(target, profile)

        del profiles[key]
        save_manifest(manifest)
        info(
            tr(
                "Removed aetherfox. Restart Firefox to apply.",
                "已移除 aetherfox，重启 Firefox 后生效。",
                language,
            )
        )
