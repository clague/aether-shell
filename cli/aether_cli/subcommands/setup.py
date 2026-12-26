"""Guide a new install through the optional companion pieces."""

import os
from argparse import Namespace
from pathlib import Path

from aether_cli.subcommands import aetherfox, hypr
from aether_cli.utils.i18n import current_language, tr
from aether_cli.utils.io import confirm, info, warn


def ask(language: str, english: str, chinese: str, default: bool) -> bool:
    try:
        return confirm(tr(english, chinese, language), default=default)
    except KeyboardInterrupt:
        return False


class Command:
    args: Namespace

    def __init__(self, args: Namespace) -> None:
        self.args = args

    def run(self) -> None:
        language = current_language()
        assume_yes = bool(getattr(self.args, "yes", False))

        source = hypr.source_tree()
        dest = hypr.target_dir()
        hypr_installed = bool(source and hypr.linked(dest, source))

        fox_profiles: list[str] = []
        fox_error: str | None = None
        try:
            manifest = aetherfox.load_manifest()
            fox_profiles = list(manifest["profiles"])
        except ValueError as problem:
            fox_error = str(problem)
        fox_profile = None
        if not fox_profiles and fox_error is None:
            fox_profile = aetherfox.detect_profile()

        sddm_dir = Path(
            os.environ.get("AETHER_SDDM_THEME_DIR", "/usr/share/sddm/themes/aether")
        )
        sddm_installed = sddm_dir.is_dir()

        info(
            "\nAether setup\n"
            + tr(
                f"  Hyprland config: {'installed' if hypr_installed else 'not installed'}",
                f"  Hyprland 配置：{'已安装' if hypr_installed else '未安装'}",
                language,
            )
            + "\n"
            + (
                tr(
                    f"  aetherfox: installed for {len(fox_profiles)} profile(s)",
                    f"  aetherfox：已安装到 {len(fox_profiles)} 个 profile",
                    language,
                )
                if fox_profiles
                else tr(
                    "  aetherfox: not installed"
                    + (
                        f" (Firefox profile found: {fox_profile})"
                        if fox_profile
                        else " (no Firefox profile found)"
                    ),
                    "  aetherfox：未安装"
                    + (
                        f"（检测到 Firefox profile：{fox_profile}）"
                        if fox_profile
                        else "（未检测到 Firefox profile）"
                    ),
                    language,
                )
            )
            + "\n"
            + tr(
                f"  SDDM theme: {'installed' if sddm_installed else 'not installed (optional)'}",
                f"  SDDM 主题：{'已安装' if sddm_installed else '未安装（可选）'}",
                language,
            )
            + "\n",
            prefix=False,
        )

        if not assume_yes and not ask(
            language, "Continue with setup?", "按以上步骤继续设置？", default=True
        ):
            info(
                tr(
                    "Cancelled; no configuration was changed.",
                    "已取消；没有修改任何配置。",
                    language,
                )
            )
            return

        if hypr_installed:
            info(
                tr(
                    "Hyprland config is already installed; skipping.",
                    "Hyprland 配置已安装，跳过。",
                    language,
                )
            )
        else:
            proceed = assume_yes or ask(
                language,
                "Install Aether's Hyprland config? Your existing ~/.config/hypr will be backed up first.",
                "现在安装 Aether 的 Hyprland 配置？现有 ~/.config/hypr 会先备份。",
                default=True,
            )
            if proceed:
                hypr.install(yes=True)
            else:
                info(tr("Skipped Hyprland config.", "已跳过 Hyprland 配置。", language))

        if fox_profiles:
            info(
                tr(
                    "aetherfox is already installed; skipping.",
                    "aetherfox 已安装，跳过。",
                    language,
                )
            )
        elif fox_error:
            warn(
                tr(
                    f"aetherfox manifest could not be read: {fox_error}",
                    f"无法读取 aetherfox 清单：{fox_error}",
                    language,
                )
            )
        elif fox_profile is None:
            info(
                tr(
                    "No Firefox profile found; skipping aetherfox.",
                    "未检测到 Firefox profile，跳过 aetherfox。",
                    language,
                )
            )
        else:
            if (
                aetherfox.explicit_source(None) is None
                and not assume_yes
                and not ask(
                    language,
                    f"Download the pinned aetherfox archive from GitHub and install it into {fox_profile}? (optional)",
                    f"从 GitHub 下载固定版本的 aetherfox 并安装到 {fox_profile}？（可选）",
                    default=False,
                )
            ):
                info(tr("Skipped aetherfox.", "已跳过 aetherfox。", language))
            else:
                with aetherfox.source_tree(None) as fox_source:
                    targets, collisions, system_targets = aetherfox.install_plan(
                        fox_source, fox_profile
                    )
                    aetherfox.show_install_plan(
                        language,
                        fox_source,
                        fox_profile,
                        targets,
                        collisions,
                        system_targets,
                    )
                    proceed = assume_yes or ask(
                        language,
                        f"Install aetherfox into {fox_profile}? (optional)",
                        f"将 aetherfox 安装到 {fox_profile}？（可选）",
                        default=False,
                    )
                    if proceed:
                        aetherfox.install_prepared(fox_source, fox_profile, language)
                    else:
                        info(
                            tr(
                                "Skipped aetherfox.",
                                "已跳过 aetherfox。",
                                language,
                            )
                        )

        if sddm_installed:
            info(
                tr(
                    f"  {sddm_dir} is installed. Run `aether sddm setup` (or `aether-sddm-setup`) to select it and sync Aether's colours and wallpaper.",
                    f"  已安装 {sddm_dir}。运行 `aether sddm setup`（或 `aether-sddm-setup`）选择主题并同步 Aether 的配色与壁纸。",
                    language,
                ),
                prefix=False,
            )
        else:
            info(
                tr(
                    "The SDDM login theme is optional: install `aether-sddm-git`, then run `aether sddm setup` (or `aether-sddm-setup`). Prefer the package manager; `aether sddm install` is the manual fallback.",
                    "SDDM 登录主题是可选的：安装 `aether-sddm-git`，然后运行 `aether sddm setup`（或 `aether-sddm-setup`）。请优先使用包管理器；`aether sddm install` 是手动安装的后备方式。",
                    language,
                )
            )
        info(
            tr(
                "Log out and back in (or restart Hyprland) to apply the changes; restart SDDM or reboot to use the SDDM theme.",
                "注销后重新登录（或重启 Hyprland）使更改生效；重启 SDDM 或系统后使用 SDDM 主题。",
                language,
            )
        )
