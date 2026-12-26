"""Manually install or configure the standalone aether-sddm login theme.

The supported installation is the `aether-sddm-git` package. These commands are the manual
fallback: they fetch a pinned aether-sddm checkout (or use `--source` / `AETHER_SDDM_SOURCE`)
and run its own scripts, so the theme files and Aether's postHooks stay in that repository's
format.
"""

import io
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

REPO_URL = "https://github.com/clague/aether-sddm"
PINNED_COMMIT = "194f112965c448d7378c4cfda9a2851e30a6c8fd521c7a1cd29ba4668f88c9a1"
ARCHIVE_URL = f"{REPO_URL}/archive/{PINNED_COMMIT}.tar.gz"
MAX_ARCHIVE_BYTES = 20 * 1024 * 1024
DEFAULT_THEME_DIR = Path("/usr/share/sddm/themes/aether")


def theme_dir() -> Path:
    return Path(os.environ.get("AETHER_SDDM_THEME_DIR", DEFAULT_THEME_DIR))


def explicit_source(path_arg: str | None) -> Path | None:
    explicit = path_arg or os.getenv("AETHER_SDDM_SOURCE", "").strip()
    return Path(explicit).expanduser().resolve() if explicit else None


def warn_package(language: str) -> None:
    warn(
        tr(
            "Package-manager installs are preferred: install `aether-sddm-git` instead of "
            "writing the theme into system directories by hand. Manual installs are not "
            "tracked, updated or removed by the package manager.",
            "建议优先使用包管理器安装：请安装 `aether-sddm-git`，不要手动写入系统目录。"
            "手动安装不会被包管理器跟踪、更新或卸载。",
            language,
        )
    )


def ask(language: str, english: str, chinese: str) -> bool:
    try:
        return confirm(tr(english, chinese, language), default=False)
    except KeyboardInterrupt:
        return False


def validate_source(root: Path, required: tuple[str, ...]) -> None:
    missing = [str(root / name) for name in required if not (root / name).exists()]
    if missing:
        raise ValueError(
            tr(
                f"invalid aether-sddm source {root}; missing: {', '.join(missing)}",
                f"无效的 aether-sddm 来源 {root}；缺少：{', '.join(missing)}",
            )
        )


@contextmanager
def source_tree(path_arg: str | None, required: tuple[str, ...]):
    explicit = explicit_source(path_arg)
    if explicit is not None:
        validate_source(explicit, required)
        yield explicit
        return

    info(
        tr(
            f"Downloading aether-sddm {PINNED_COMMIT[:7]} from {REPO_URL} …",
            f"正在从 {REPO_URL} 下载 aether-sddm {PINNED_COMMIT[:7]}…",
        )
    )
    try:
        with urllib.request.urlopen(ARCHIVE_URL, timeout=30) as response:
            archive = response.read(MAX_ARCHIVE_BYTES + 1)
    except OSError as error:
        fatal(
            tr(
                f"could not download aether-sddm: {error}",
                f"无法下载 aether-sddm：{error}",
            )
        )
    if len(archive) > MAX_ARCHIVE_BYTES:
        fatal(tr("aether-sddm archive is too large", "aether-sddm 压缩包过大"))

    with tempfile.TemporaryDirectory(prefix="aether-sddm-") as tmp:
        try:
            with tarfile.open(fileobj=io.BytesIO(archive), mode="r:gz") as tar:
                tar.extractall(tmp, filter="data")
        except (tarfile.TarError, OSError) as error:
            fatal(
                tr(
                    f"could not unpack aether-sddm: {error}",
                    f"无法解压 aether-sddm：{error}",
                )
            )
        roots = [path for path in Path(tmp).iterdir() if path.is_dir()]
        if len(roots) != 1:
            fatal(
                tr(
                    "unexpected aether-sddm archive layout",
                    "aether-sddm 压缩包结构异常",
                )
            )
        validate_source(roots[0], required)
        yield roots[0]


def run_script(script: Path, args: list[str]) -> None:
    try:
        result = subprocess.run(["bash", str(script), *args], check=False)
    except OSError as error:
        fatal(f"could not run {script}: {error}")
    if result.returncode != 0:
        raise SystemExit(
            result.returncode if result.returncode > 0 else 128 - result.returncode
        )


def may_download(language: str, yes: bool) -> bool:
    if yes or ask(
        language,
        "Download the pinned aether-sddm archive from GitHub and continue? "
        "Prefer installing `aether-sddm-git` with your package manager.",
        "从 GitHub 下载固定版本的 aether-sddm 压缩包并继续？"
        "建议优先用包管理器安装 `aether-sddm-git`。",
    ):
        return True
    info(
        tr(
            "Cancelled; no files were changed.",
            "已取消；没有修改任何文件。",
            language,
        )
    )
    return False


class Install:
    args: Namespace

    def __init__(self, args: Namespace) -> None:
        self.args = args

    def run(self) -> None:
        language = current_language()
        warn_package(language)
        yes = bool(getattr(self.args, "yes", False))
        source_arg = getattr(self.args, "source", None)
        if explicit_source(source_arg) is None and not may_download(language, yes):
            return

        with source_tree(source_arg, ("install.sh",)) as source:
            info(
                tr(
                    f"\naether sddm install\n  Source: {source}\n  Theme: {theme_dir()}\n"
                    "  Also writes /etc/sddm.conf.d/zz-aether.conf, wires Aether's postHooks\n"
                    "  and runs the first sync (needs sudo).",
                    f"\naether sddm 安装\n  来源：{source}\n  主题目录：{theme_dir()}\n"
                    "  还会写入 /etc/sddm.conf.d/zz-aether.conf、接入 Aether 的 postHook\n"
                    "  并执行首次同步（需要 sudo）。",
                    language,
                ),
                prefix=False,
            )
            if not yes and not ask(
                language,
                "Continue installing the Aether SDDM theme manually?",
                "继续手动安装 Aether SDDM 主题？",
            ):
                info(
                    tr(
                        "Cancelled; no files were changed.",
                        "已取消；没有修改任何文件。",
                        language,
                    )
                )
                return
            run_script(source / "install.sh", [])


class Setup:
    args: Namespace

    def __init__(self, args: Namespace) -> None:
        self.args = args

    def run(self) -> None:
        language = current_language()
        warn_package(language)
        yes = bool(getattr(self.args, "yes", False))
        no_sddm_config = bool(getattr(self.args, "no_sddm_config", False))
        script_args = ["--no-sddm-config"] if no_sddm_config else []

        if not theme_dir().is_dir():
            fatal(
                tr(
                    f"the Aether SDDM theme is not installed at {theme_dir()}; install "
                    "`aether-sddm-git` or run `aether sddm install` first",
                    f"未在 {theme_dir()} 找到 Aether SDDM 主题；请先安装 `aether-sddm-git`，"
                    "或运行 `aether sddm install`。",
                    language,
                )
            )

        source = explicit_source(getattr(self.args, "source", None))
        if source is not None:
            validate_source(source, ("scripts/setup.sh",))
            self.run_prepared(
                source / "scripts/setup.sh", script_args, no_sddm_config, language, yes
            )
            return

        installed = shutil.which("aether-sddm-setup")
        if installed:
            self.run_prepared(
                Path(installed), script_args, no_sddm_config, language, yes
            )
            return

        if not may_download(language, yes):
            return
        with source_tree(None, ("scripts/setup.sh",)) as source:
            self.run_prepared(
                source / "scripts/setup.sh", script_args, no_sddm_config, language, yes
            )

    def run_prepared(
        self,
        script: Path,
        script_args: list[str],
        no_sddm_config: bool,
        language: str,
        yes: bool,
    ) -> None:
        selection = (
            tr(
                "  Theme selection: left to KDE (--no-sddm-config)",
                "  主题选择：交给 KDE（--no-sddm-config）",
                language,
            )
            if no_sddm_config
            else tr(
                "  Theme selection: writes /etc/sddm.conf.d/zz-aether.conf",
                "  主题选择：写入 /etc/sddm.conf.d/zz-aether.conf",
                language,
            )
        )
        info(
            tr(
                f"\naether sddm setup\n  Theme: {theme_dir()}\n{selection}\n"
                "  Wires Aether's postHooks and runs the first sync (needs sudo).",
                f"\naether sddm 配置\n  主题目录：{theme_dir()}\n{selection}\n"
                "  接入 Aether 的 postHook 并执行首次同步（需要 sudo）。",
                language,
            ),
            prefix=False,
        )
        if not yes and not ask(
            language,
            "Continue configuring the Aether SDDM theme?",
            "继续配置 Aether SDDM 主题？",
        ):
            info(
                tr(
                    "Cancelled; no files were changed.",
                    "已取消；没有修改任何文件。",
                    language,
                )
            )
            return
        run_script(script, script_args)
