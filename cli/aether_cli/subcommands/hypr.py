"""Put Aether's Hyprland config into ~/.config/hypr.

The settings pages under Nexus > Hyprland write ~/.config/aether/hypr-vars.lua, and only this
tree's hyprland.lua reads that file. Without the tree, those pages change a file nothing loads,
so the package install leaves them doing nothing until this runs.

Entries are linked one by one, not the directory: scheme/ stays a real directory (Hyprland
writes scheme/current.lua there, and hyprmoncfg drops its monitor file next to it), and the
user's own files keep working.
"""

import os
import shutil
import time
from argparse import Namespace
from pathlib import Path

from aether_cli.utils.i18n import current_language, tr
from aether_cli.utils.io import confirm, fatal, info, log, warn
from aether_cli.utils.paths import config_dir, shell_root

# Files and directories the tree owns.
ENTRIES = ("hyprland.lua", "variables.lua", "hyprland", "utils")
# A file inside a directory that has to stay writable.
NESTED = (("scheme", "default.lua"),)

PACKAGED = Path("/usr/share/aether-shell/hypr")


def source_tree() -> Path | None:
    for candidate in (shell_root / "hypr", PACKAGED):
        if (candidate / "hyprland.lua").is_file():
            return candidate
    return None


def target_dir() -> Path:
    return config_dir / "hypr"


def linked(dest: Path, source: Path) -> bool:
    if dest.is_symlink() and dest.resolve() == source.resolve():
        return True
    names = list(ENTRIES) + [f"{parent}/{name}" for parent, name in NESTED]
    return all(
        (dest / name).is_symlink()
        and (dest / name).resolve() == (source / name).resolve()
        for name in names
    )


def link(source: Path, dest: Path) -> None:
    if dest.is_symlink() or dest.exists():
        dest.unlink()
    dest.symlink_to(source)


def reminder(language: str, backup: Path | None) -> None:
    if language == "zh_CN":
        backup_line = (
            f"\n  原配置已备份到 {backup}；把还需要的内容移进\n"
            "  ~/.config/aether/hypr-user.lua 后，再删除备份。"
            if backup
            else ""
        )
        info(
            "\n这个安装器做了什么\n"
            "  将 Aether 的 Hyprland 配置链接到 ~/.config/hypr，让 Hyprland 加载 Aether 的\n"
            "  shell 启动项和 Nexus > Hyprland 里的设置。已有配置会先移动到备份。"
            f"{backup_line}\n\n"
            "hypr-vars.lua 的作用\n"
            "  ~/.config/aether/hypr-vars.lua 保存 Nexus > Hyprland 各设置页写入的覆盖项。\n"
            "  Aether 的 hyprland.lua 启动时会将其合并覆盖到 variables.lua 上；在 Nexus\n"
            "  中清除某一行即可移除对应覆盖。通常不需要手动编辑这个文件。\n\n"
            "如何添加自定义配置\n"
            "  把自己的 Lua 配置写进 ~/.config/aether/hypr-user.lua；它在 Aether 配置之后\n"
            "  加载，可以覆盖前面的设置。你可以直接编辑该文件，也可以使用\n"
            "  Nexus > Hyprland > 用户配置 里的编辑器。\n\n"
            "重新登录或重启 Hyprland 后生效。",
            prefix=False,
        )
        return

    backup_line = (
        f"\n  Your previous config is kept at {backup}; move anything you still need\n"
        "  into ~/.config/aether/hypr-user.lua, then delete the backup."
        if backup
        else ""
    )
    info(
        "\nWhat this installer does\n"
        "  Links Aether's Hyprland config into ~/.config/hypr so Hyprland loads Aether's\n"
        "  shell startup and the settings pages under Nexus > Hyprland. Existing config\n"
        "  is moved to a backup first."
        f"{backup_line}\n\n"
        "What hypr-vars.lua does\n"
        "  ~/.config/aether/hypr-vars.lua stores the overrides written by\n"
        "  Nexus > Hyprland. Aether's hyprland.lua merges them over variables.lua at\n"
        "  startup; clearing a row in Nexus removes its override. You normally do not\n"
        "  need to edit this file by hand.\n\n"
        "Custom configuration\n"
        "  Put your own Lua settings in ~/.config/aether/hypr-user.lua. It loads after\n"
        "  Aether's config, so it can override anything. Edit that file directly or use\n"
        "  the editor at Nexus > Hyprland > User configuration.\n\n"
        "Log out and back in (or restart Hyprland) to apply the config.",
        prefix=False,
    )


def ask(language: str, english: str, chinese: str, default: bool) -> bool:
    try:
        return confirm(chinese if language == "zh_CN" else english, default=default)
    except KeyboardInterrupt:
        return False


def is_backup_path(path: Path) -> bool:
    try:
        inside_config = path.parent.resolve(strict=False) == config_dir.resolve(
            strict=False
        )
    except OSError:
        return False
    return (
        inside_config
        and path.name.startswith("hypr.aether-backup.")
        and not path.is_symlink()
        and path.is_dir()
    )


def backups() -> list[Path]:
    return sorted(
        (
            path
            for path in config_dir.glob("hypr.aether-backup.*")
            if is_backup_path(path)
        ),
        key=lambda path: path.name,
    )


def resolve_backup(argument: str | None, language: str) -> Path:
    if argument:
        path = Path(argument).expanduser()
        if (
            not (path.exists() or path.is_symlink())
            and not path.is_absolute()
            and ((config_dir / path).exists() or (config_dir / path).is_symlink())
        ):
            path = config_dir / path
        if not is_backup_path(path):
            fatal(
                tr(
                    f"not a valid hypr backup: {path}",
                    f"不是有效的 hypr 备份：{path}",
                    language,
                )
            )
        return path

    found = backups()
    if not found:
        fatal(
            tr(
                f"no hypr.aether-backup.* found in {config_dir}",
                f"在 {config_dir} 中找不到 hypr.aether-backup.* 备份",
                language,
            )
        )
    return found[-1]


def is_owned_link(path: Path, target: Path) -> bool:
    if not path.is_symlink():
        return False
    try:
        return path.resolve(strict=False) == target.resolve(strict=False)
    except OSError:
        return False


def nested_names() -> dict[str, set[str]]:
    result: dict[str, set[str]] = {}
    for parent, name in NESTED:
        result.setdefault(parent, set()).add(name)
    return result


def has_foreign(dest: Path, source: Path | None) -> bool:
    if not (dest.exists() or dest.is_symlink()):
        return False
    if dest.is_symlink() or not dest.is_dir():
        return True
    if source is None:
        return any(dest.iterdir())

    nested = nested_names()
    for child in dest.iterdir():
        parents = nested.get(child.name)
        if parents is not None:
            if child.is_symlink() or not child.is_dir():
                return True
            for sub in child.iterdir():
                if sub.name in parents and is_owned_link(
                    sub, source / child.name / sub.name
                ):
                    continue
                return True
        elif child.name in ENTRIES and is_owned_link(child, source / child.name):
            continue
        else:
            return True
    return False


def clear_owned(dest: Path, source: Path | None) -> None:
    nested = nested_names()
    for child in list(dest.iterdir()):
        parents = nested.get(child.name)
        if parents is not None and child.is_dir() and not child.is_symlink():
            for sub in list(child.iterdir()):
                if (
                    sub.name in parents
                    and source
                    and is_owned_link(sub, source / child.name / sub.name)
                ):
                    sub.unlink()
                else:
                    raise OSError(f"unexpected file in {child}: {sub.name}")
            child.rmdir()
        elif (
            child.name in ENTRIES
            and source
            and is_owned_link(child, source / child.name)
        ):
            child.unlink()
        else:
            raise OSError(f"unexpected entry in {dest}: {child.name}")
    dest.rmdir()


def unique_path(base: Path) -> Path:
    candidate = base
    index = 1
    while candidate.exists() or candidate.is_symlink():
        candidate = base.with_name(f"{base.name}-{index}")
        index += 1
    return candidate


def displaced_path(dest: Path) -> Path:
    return unique_path(
        dest.with_name(f"{dest.name}.aether-replaced.{time.strftime('%Y%m%d-%H%M%S')}")
    )


def staging_path(dest: Path) -> Path:
    return unique_path(dest.with_name(f".{dest.name}.aether-restoring-{os.getpid()}"))


def remove_path(path: Path) -> None:
    if path.is_symlink() or path.is_file():
        path.unlink()
    elif path.is_dir():
        shutil.rmtree(path)


def copy_backup(backup: Path, staging: Path) -> None:
    if backup.is_symlink():
        staging.symlink_to(os.readlink(backup))
    elif backup.is_dir():
        shutil.copytree(backup, staging, symlinks=True)
    else:
        shutil.copy2(backup, staging)


def install(yes: bool = False) -> None:
    source = source_tree()
    if source is None:
        fatal(
            "no Aether Hyprland config found: expected hypr/ in the checkout, or "
            "/usr/share/aether-shell/hypr from the package"
        )

    language = current_language()
    dest = target_dir()
    if linked(dest, source):
        info(f"{dest} already points at {source}")
        reminder(language, None)
        return

    backup = None
    if dest.exists() or dest.is_symlink():
        backup = dest.with_name(
            f"{dest.name}.aether-backup.{time.strftime('%Y%m%d-%H%M%S')}"
        )

    # Hyprland reads the current colours from the state directory, but it falls back to
    # ~/.config/hypr/scheme/current.lua on a machine that had them here.
    old_scheme = dest / "scheme" / "current.lua" if backup else None
    backup_scheme = backup / "scheme" / "current.lua" if backup else None
    keep_scheme = bool(old_scheme and old_scheme.is_file())
    assume_yes = yes

    if not assume_yes:
        backup_plan = (
            f"  Existing {dest} will be moved to {backup}\n"
            if backup
            else f"  No existing {dest} to back up\n"
        )
        scheme_plan = (
            f"  Old colour scheme will be copied from {old_scheme}\n"
            if keep_scheme
            else ""
        )
        if language == "zh_CN":
            info(
                "\n即将安装 Aether 的 Hyprland 配置\n"
                f"  来源：{source}\n"
                f"  目标：{dest}\n"
                + (
                    f"  已有的 {dest} 将移动到备份 {backup}\n"
                    if backup
                    else f"  当前没有需要备份的 {dest}\n"
                )
                + (
                    f"  旧配色方案会从 {old_scheme} 复制到新配置\n"
                    if keep_scheme
                    else ""
                )
                + "  Nexus > Hyprland 各设置页写入 ~/.config/aether/hypr-vars.lua，\n"
                "  只有这份配置里的 hyprland.lua 会读取它。\n",
                prefix=False,
            )
            if not ask(
                language,
                "",
                "按以上步骤安装 Aether 的 Hyprland 配置？",
                default=True,
            ):
                info("已取消；没有修改任何配置。")
                return
            if backup and not ask(
                language,
                "",
                f"将现有 {dest} 移动到备份 {backup}？",
                default=False,
            ):
                info("已取消；没有修改任何配置。")
                return
            if keep_scheme and not ask(
                language,
                "",
                f"保留旧配色方案（复制 {old_scheme} 到新配置）？",
                default=True,
            ):
                keep_scheme = False
        else:
            info(
                "\nAbout to install Aether's Hyprland config\n"
                f"  From: {source}\n"
                f"  Into: {dest}\n"
                + backup_plan
                + scheme_plan
                + "  Nexus > Hyprland pages write ~/.config/aether/hypr-vars.lua;\n"
                "  only this config's hyprland.lua reads it.\n",
                prefix=False,
            )
            if not ask(
                language,
                "Install Aether's Hyprland config with these steps?",
                "",
                default=True,
            ):
                info("Cancelled; no configuration was changed.")
                return
            if backup and not ask(
                language,
                f"Move existing {dest} to {backup}?",
                "",
                default=False,
            ):
                info("Cancelled; no configuration was changed.")
                return
            if keep_scheme and not ask(
                language,
                f"Keep the old colour scheme by copying {old_scheme} into the new config?",
                "",
                default=True,
            ):
                keep_scheme = False

    if backup:
        dest.rename(backup)
        log(f"moved your old config to {backup}")

    dest.mkdir(parents=True, exist_ok=True)
    for name in ENTRIES:
        link(source / name, dest / name)
    for parent, name in NESTED:
        (dest / parent).mkdir(exist_ok=True)
        link(source / parent / name, dest / parent / name)

    if keep_scheme and backup_scheme and backup_scheme.is_file():
        shutil.copy2(backup_scheme, dest / "scheme" / "current.lua")

    info(f"linked {dest} to {source}")
    if backup:
        info(f"your previous config is kept at {backup}")
    reminder(language, backup)


class Command:
    args: Namespace

    def __init__(self, args: Namespace) -> None:
        self.args = args

    def run(self) -> None:
        install(bool(getattr(self.args, "yes", False)))


class Restore:
    args: Namespace

    def __init__(self, args: Namespace) -> None:
        self.args = args

    def run(self) -> None:
        language = current_language()
        assume_yes = bool(getattr(self.args, "yes", False))
        dest = target_dir()
        backup = resolve_backup(getattr(self.args, "backup", None), language)

        dest_resolved = dest.resolve(strict=False)
        backup_resolved = backup.resolve(strict=False)
        if (
            backup_resolved == dest_resolved
            or dest_resolved in backup_resolved.parents
            or backup_resolved in dest_resolved.parents
        ):
            fatal(
                tr(
                    f"backup {backup} overlaps the target {dest}",
                    f"备份 {backup} 与目标 {dest} 重叠",
                    language,
                )
            )

        source = source_tree()
        has_current = dest.exists() or dest.is_symlink()
        foreign = has_foreign(dest, source) if has_current else False
        displaced = displaced_path(dest) if foreign else None

        if language == "zh_CN":
            current_line = (
                f"  当前配置：{dest} 含有不是 Aether 创建的文件，将移动到 {displaced}\n"
                if foreign
                else (
                    f"  当前配置：将移除 {dest} 中由 Aether 创建的符号链接\n"
                    if has_current
                    else f"  当前配置：{dest} 不存在\n"
                )
            )
            info(
                f"\n恢复计划\n  备份：{backup}\n  目标：{dest}\n" + current_line,
                prefix=False,
            )
            if not assume_yes and not ask(
                language, "", "按以上步骤恢复备份？", default=True
            ):
                info("已取消；没有修改任何配置。")
                return
        else:
            current_line = (
                f"  Current: {dest} contains files not created by Aether and will be "
                f"moved to {displaced}\n"
                if foreign
                else (
                    f"  Current: Aether's symlinks in {dest} will be removed\n"
                    if has_current
                    else f"  Current: no config at {dest}\n"
                )
            )
            info(
                "\nRestore plan\n"
                f"  Backup: {backup}\n"
                f"  Target: {dest}\n" + current_line,
                prefix=False,
            )
            if not assume_yes and not ask(
                language,
                "Restore the backup with these steps?",
                "",
                default=True,
            ):
                info("Cancelled; no configuration was changed.")
                return

        staging = staging_path(dest)
        try:
            copy_backup(backup, staging)
        except OSError as error:
            try:
                remove_path(staging)
            except OSError:
                pass
            fatal(
                tr(
                    f"could not read backup: {error}",
                    f"无法读取备份：{error}",
                    language,
                )
            )

        moved_current = False
        cleared = False
        try:
            if has_current:
                if foreign:
                    dest.rename(displaced)
                    moved_current = True
                else:
                    clear_owned(dest, source)
                    cleared = True
            try:
                staging.rename(dest)
            except OSError as error:
                if (
                    moved_current
                    and not (dest.exists() or dest.is_symlink())
                    and displaced is not None
                    and displaced.exists()
                ):
                    try:
                        displaced.rename(dest)
                    except OSError:
                        pass
                try:
                    remove_path(staging)
                except OSError:
                    pass
                fatal(
                    tr(
                        f"could not restore backup: {error}",
                        f"无法恢复备份：{error}",
                        language,
                    )
                )
        except OSError as error:
            try:
                remove_path(staging)
            except OSError:
                pass
            fatal(
                tr(
                    f"could not prepare {dest}: {error}",
                    f"无法准备 {dest}：{error}",
                    language,
                )
            )

        backup_removed = True
        backup_error: OSError | None = None
        try:
            remove_path(backup)
        except OSError as error:
            backup_removed = False
            backup_error = error

        if language == "zh_CN":
            info(f"已从 {backup} 恢复到 {dest}")
            if moved_current:
                info(f"当前配置已移动到 {displaced}；没有删除任何文件")
            elif cleared:
                info("已移除当前配置中由 Aether 创建的符号链接")
            else:
                info(f"{dest} 原本没有配置")
            if backup_removed:
                info(f"原备份 {backup} 已移除")
            else:
                warn(f"无法移除原备份 {backup}：{backup_error}")
            info("注销后重新登录（或重启 Hyprland）使配置生效")
        else:
            info(f"restored {backup} to {dest}")
            if moved_current:
                info(f"moved the current config to {displaced}; nothing was deleted")
            elif cleared:
                info("removed Aether's symlinks from the current config")
            else:
                info("there was no current config")
            if backup_removed:
                info(f"the old backup at {backup} was removed")
            else:
                warn(f"could not remove the old backup at {backup}: {backup_error}")
            info("log out and back in (or restart Hyprland) to apply")
