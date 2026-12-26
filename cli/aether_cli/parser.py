"""Command line surface for the in-tree replacement of caelestia-cli.

Only the subcommands this shell uses are kept. install/update/toggle/resizer are dropfile
management or were replaced by Hyprland Lua, and clipboard/emoji are the launcher's job.
"""

import sys
from argparse import ArgumentParser, Namespace
from importlib import import_module

from aether_cli.utils.paths import wallpaper_path_path, wallpapers_dir
from aether_cli.utils.scheme import get_scheme_names, scheme_variants


def _command(module: str, name: str = "Command"):
    def load(args: Namespace):
        return getattr(import_module(module), name)(args)

    return load


def _current_wallpaper() -> str | None:
    try:
        return wallpaper_path_path.read_text()
    except OSError:
        return None


def build_parser() -> ArgumentParser:
    parser = ArgumentParser(prog="aether", description="Aether shell control")
    parser.add_argument(
        "-v", "--version", action="store_true", help="print the checkout version"
    )
    command = parser.add_subparsers(
        title="subcommands", description="valid subcommands", metavar="COMMAND"
    )

    shell_parser = command.add_parser("shell", help="start or message the shell")
    shell_parser.set_defaults(cls=_command("aether_cli.subcommands.shell"))
    shell_parser.add_argument(
        "message", nargs="*", help="a message to send to the shell"
    )
    shell_parser.add_argument(
        "-d", "--daemon", action="store_true", help="start the shell detached"
    )
    shell_parser.add_argument(
        "-r", "--restart", action="store_true", help="kill and restart the shell"
    )
    shell_parser.add_argument(
        "-s", "--show", action="store_true", help="print all shell IPC commands"
    )
    shell_parser.add_argument(
        "-l", "--log", action="store_true", help="print the shell log"
    )
    shell_parser.add_argument(
        "-k", "--kill", action="store_true", help="kill the shell"
    )
    shell_parser.add_argument("--log-rules", metavar="RULES", help="log rules to apply")

    scheme_parser = command.add_parser("scheme", help="manage the colour scheme")
    scheme_command = scheme_parser.add_subparsers(title="subcommands")

    listing = scheme_command.add_parser("list", help="list available schemes")
    listing.set_defaults(cls=_command("aether_cli.subcommands.scheme", "List"))
    listing.add_argument("-n", "--names", action="store_true", help="list scheme names")
    listing.add_argument(
        "-f", "--flavours", action="store_true", help="list scheme flavours"
    )
    listing.add_argument("-m", "--modes", action="store_true", help="list scheme modes")
    listing.add_argument(
        "-v", "--variants", action="store_true", help="list scheme variants"
    )

    get = scheme_command.add_parser("get", help="get scheme properties")
    get.set_defaults(cls=_command("aether_cli.subcommands.scheme", "Get"))
    get.add_argument(
        "-n", "--name", action="store_true", help="print the current scheme name"
    )
    get.add_argument(
        "-f", "--flavour", action="store_true", help="print the current scheme flavour"
    )
    get.add_argument(
        "-m", "--mode", action="store_true", help="print the current scheme mode"
    )
    get.add_argument(
        "-v", "--variant", action="store_true", help="print the current scheme variant"
    )

    preview = scheme_command.add_parser(
        "preview", help="print a scheme without applying it"
    )
    preview.set_defaults(cls=_command("aether_cli.subcommands.scheme", "Preview"))
    preview.add_argument(
        "-n",
        "--name",
        choices=get_scheme_names(),
        help="the name of the scheme to preview",
    )
    preview.add_argument("-f", "--flavour", help="the flavour to preview")
    preview.add_argument(
        "-m", "--mode", choices=["dark", "light"], help="the mode to preview"
    )
    preview.add_argument(
        "-v", "--variant", choices=scheme_variants, help="the variant to preview"
    )

    setter = scheme_command.add_parser("set", help="set the current scheme")
    setter.set_defaults(cls=_command("aether_cli.subcommands.scheme", "Set"))
    setter.add_argument(
        "--notify", action="store_true", help="send a notification on error"
    )
    setter.add_argument(
        "-r", "--random", action="store_true", help="switch to a random scheme"
    )
    setter.add_argument(
        "-n",
        "--name",
        choices=get_scheme_names(),
        help="the name of the scheme to switch to",
    )
    setter.add_argument("-f", "--flavour", help="the flavour to switch to")
    setter.add_argument(
        "-m", "--mode", choices=["dark", "light"], help="the mode to switch to"
    )
    setter.add_argument(
        "-v", "--variant", choices=scheme_variants, help="the variant to switch to"
    )

    shot = command.add_parser("screenshot", help="take a screenshot")
    shot.set_defaults(cls=_command("aether_cli.subcommands.screenshot"))
    shot.add_argument(
        "-w",
        "--window",
        nargs="?",
        const="active",
        metavar="STABLE_ID",
        help="capture a window's own surface (default: the active window)",
    )
    shot.add_argument(
        "-r", "--region", nargs="?", const="slurp", help="take a screenshot of a region"
    )
    shot.add_argument(
        "--clipboard",
        action="store_true",
        help="copy the window to the clipboard instead of opening the editor",
    )
    shot.add_argument(
        "-f",
        "--freeze",
        action="store_true",
        help="freeze the screen while selecting a region",
    )

    rec = command.add_parser("record", help="start a screen recording")
    rec.set_defaults(cls=_command("aether_cli.subcommands.record"))
    rec.add_argument("-r", "--region", nargs="?", const="slurp", help="record a region")
    rec.add_argument("-s", "--sound", action="store_true", help="record audio")
    rec.add_argument(
        "-p", "--pause", action="store_true", help="pause/resume the recording"
    )
    rec.add_argument(
        "-c",
        "--clipboard",
        action="store_true",
        help="copy recording path to clipboard",
    )

    wall = command.add_parser("wallpaper", help="manage the wallpaper")
    wall.set_defaults(cls=_command("aether_cli.subcommands.wallpaper"))
    wall.add_argument(
        "-p",
        "--print",
        nargs="?",
        const=_current_wallpaper(),
        metavar="PATH",
        help="print the scheme for a wallpaper",
    )
    wall.add_argument(
        "-r",
        "--random",
        nargs="?",
        const=wallpapers_dir,
        metavar="DIR",
        help="switch to a random wallpaper",
    )
    wall.add_argument("-f", "--file", help="the path to the wallpaper to switch to")
    wall.add_argument(
        "-n", "--no-filter", action="store_true", help="do not filter by size"
    )
    wall.add_argument(
        "-t",
        "--threshold",
        default=0.8,
        help="minimum size ratio of the largest monitor",
    )
    wall.add_argument(
        "-N",
        "--no-smart",
        action="store_true",
        help="do not change the scheme mode from the wallpaper",
    )

    delete = command.add_parser("clipboard", help="delete a clipboard history entry")
    delete.set_defaults(cls=_command("aether_cli.subcommands.clipboard"))
    delete.add_argument(
        "-d", "--delete", action="store_true", help="delete from clipboard history"
    )

    hypr_parser = command.add_parser("hypr", help="manage Hyprland's side of the shell")
    hypr_command = hypr_parser.add_subparsers(title="subcommands")

    hypr_install = hypr_command.add_parser(
        "install",
        help="link Aether's Hyprland config into ~/.config/hypr, backing up what is there",
    )
    hypr_install.set_defaults(cls=_command("aether_cli.subcommands.hypr"))
    hypr_install.add_argument(
        "-y", "--yes", action="store_true", help="skip confirmation prompts"
    )

    hypr_restore = hypr_command.add_parser(
        "restore",
        help="restore ~/.config/hypr from a backup made by `aether hypr install`",
    )
    hypr_restore.set_defaults(cls=_command("aether_cli.subcommands.hypr", "Restore"))
    hypr_restore.add_argument(
        "backup",
        nargs="?",
        help="backup directory (default: newest hypr.aether-backup.*)",
    )
    hypr_restore.add_argument(
        "-y", "--yes", action="store_true", help="skip confirmation prompts"
    )

    sddm_parser = command.add_parser(
        "sddm", help="manually install or configure the Aether SDDM login theme"
    )
    sddm_command = sddm_parser.add_subparsers(title="subcommands")
    sddm_install = sddm_command.add_parser(
        "install",
        help="manually install aether-sddm from GitHub (prefer the aether-sddm-git package)",
    )
    sddm_install.set_defaults(cls=_command("aether_cli.subcommands.sddm", "Install"))
    sddm_install.add_argument(
        "--source", help="local aether-sddm checkout instead of downloading from GitHub"
    )
    sddm_install.add_argument(
        "-y", "--yes", action="store_true", help="skip confirmation prompts"
    )
    sddm_setup = sddm_command.add_parser(
        "setup",
        help="configure an installed Aether SDDM theme (prefer the aether-sddm-git package)",
    )
    sddm_setup.set_defaults(cls=_command("aether_cli.subcommands.sddm", "Setup"))
    sddm_setup.add_argument(
        "--no-sddm-config",
        action="store_true",
        help="do not write /etc/sddm.conf.d/zz-aether.conf (for KDE-selected theme)",
    )
    sddm_setup.add_argument(
        "--source",
        help="local aether-sddm checkout instead of the installed aether-sddm-setup",
    )
    sddm_setup.add_argument(
        "-y", "--yes", action="store_true", help="skip confirmation prompts"
    )

    doctor_parser = command.add_parser(
        "doctor", help="check system health and run safe fixes"
    )
    doctor_parser.set_defaults(cls=_command("aether_cli.subcommands.doctor"))
    doctor_parser.add_argument(
        "--json", action="store_true", help="print the raw JSON from scripts/doctor.py"
    )
    doctor_parser.add_argument(
        "action",
        nargs="?",
        choices=("check", "fix"),
        default="check",
        help="check (default) or fix <id> [arg]",
    )
    doctor_parser.add_argument("id", nargs="?", help="fix id")
    doctor_parser.add_argument("arg", nargs="?", help="optional fix argument")

    setup_parser = command.add_parser(
        "setup", help="guide through Hyprland config, aetherfox and SDDM setup"
    )
    setup_parser.set_defaults(cls=_command("aether_cli.subcommands.setup"))
    setup_parser.add_argument(
        "-y", "--yes", action="store_true", help="skip confirmation prompts"
    )

    browser_parser = command.add_parser(
        "browser", help="connect Firefox/Zen extensions to Aether"
    )
    browser_command = browser_parser.add_subparsers(title="subcommands")
    browser_install = browser_command.add_parser(
        "install",
        help="install the CaelestiaFox, Caelestia Startpage and caelestia-tab native hosts",
    )
    browser_install.set_defaults(cls=_command("aether_cli.subcommands.browser"))

    fox_parser = command.add_parser(
        "aetherfox", help="install or remove the aetherfox Firefox UI theme"
    )
    fox_command = fox_parser.add_subparsers(title="subcommands")
    fox_install = fox_command.add_parser(
        "install", help="install aetherfox into a Firefox profile"
    )
    fox_install.set_defaults(
        cls=_command("aether_cli.subcommands.aetherfox", "Install")
    )
    fox_install.add_argument("--profile", help="Firefox profile directory")
    fox_install.add_argument(
        "--source", help="local aetherfox checkout instead of downloading from GitHub"
    )
    fox_install.add_argument(
        "-y", "--yes", action="store_true", help="skip confirmation prompts"
    )
    fox_uninstall = fox_command.add_parser(
        "uninstall", help="remove aetherfox and restore overwritten files from backup"
    )
    fox_uninstall.set_defaults(
        cls=_command("aether_cli.subcommands.aetherfox", "Uninstall")
    )
    fox_uninstall.add_argument("--profile", help="Firefox profile directory")
    fox_uninstall.add_argument(
        "-y", "--yes", action="store_true", help="skip confirmation prompts"
    )

    ipc = command.add_parser("ipc", help="call a shell IPC target")
    ipc.set_defaults(cls=None)
    ipc.add_argument("target")
    ipc.add_argument("function")
    ipc.add_argument("args", nargs="*")

    completion_parser = command.add_parser(
        "completion", help="print shell completion (bash, zsh or fish)"
    )
    completion_parser.set_defaults(cls=_command("aether_cli.subcommands.completion"))
    completion_parser.add_argument("shell", choices=("bash", "zsh", "fish"))

    return parser


def parse_args() -> tuple[ArgumentParser, Namespace]:
    parser = build_parser()
    args = parser.parse_args()
    if args.version:
        return parser, args
    if not hasattr(args, "cls"):
        parser.print_help(sys.stderr)
        raise SystemExit(2)
    return parser, args
