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

from aether_cli.utils.io import confirm, fatal, info, log
from aether_cli.utils.paths import config_dir, get_config, shell_root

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


def reminder_language() -> str:
    """Match the shell's language, then the locale environment; English otherwise."""
    general = get_config().get("general", {})
    language = general.get("language", "") if isinstance(general, dict) else ""
    if isinstance(language, str) and language:
        if language.lower().startswith("zh"):
            return "zh_CN"
        if language.lower().startswith("en"):
            return "en"

    for variable in ("LC_ALL", "LC_MESSAGES", "LANG"):
        value = os.getenv(variable, "")
        if value:
            return "zh_CN" if value.lower().startswith("zh") else "en"
    return "en"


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


class Command:
    args: Namespace

    def __init__(self, args: Namespace) -> None:
        self.args = args

    def run(self) -> None:
        source = source_tree()
        if source is None:
            fatal(
                "no Aether Hyprland config found: expected hypr/ in the checkout, or "
                "/usr/share/aether-shell/hypr from the package"
            )

        language = reminder_language()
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
        assume_yes = bool(getattr(self.args, "yes", False))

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
