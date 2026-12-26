"""Shell completion scripts and dynamic candidates for the `aether` command."""

import json
import sys
from argparse import ArgumentParser, Namespace, _SubParsersAction
from pathlib import Path

from aether_cli.utils.io import fatal
from aether_cli.utils.paths import scheme_path, shell_root
from aether_cli.utils.scheme import (
    get_scheme_flavours,
    get_scheme_names,
    scheme_variants,
)

COMPLETION_FILES = {
    "bash": "aether.bash",
    "zsh": "_aether",
    "fish": "aether.fish",
}
DOCTOR_FIXES = {
    "rfkill": "unblock Wi-Fi and Bluetooth radios",
    "btagent": "start the Bluetooth pairing helper",
    "polkit": "start a polkit authentication agent",
    "portal": "restart screen-share portals",
    "audio": "restart PipeWire and WirePlumber",
    "crashes": "dismiss recent crashes",
    "forget": "forget a leftover Wi-Fi profile",
    "keep": "keep a leftover Wi-Fi profile",
}


def _subparser_action(parser: ArgumentParser):
    for action in parser._actions:
        if isinstance(action, _SubParsersAction):
            return action
    return None


def _option_map(parser: ArgumentParser) -> dict[str, object]:
    return {
        option: action for action in parser._actions for option in action.option_strings
    }


def _takes_value(action) -> bool:
    return getattr(action, "nargs", None) != 0


def _scheme_names() -> list[str]:
    try:
        names = get_scheme_names()
    except OSError:
        return []
    return sorted(name for name in names if name != "dynamic") + (
        ["dynamic"] if "dynamic" in names else []
    )


def _current_scheme_name() -> str:
    try:
        data = json.loads(scheme_path.read_text(encoding="utf-8"))
    except (OSError, ValueError, TypeError):
        return "catppuccin"
    name = data.get("name") if isinstance(data, dict) else None
    if isinstance(name, str) and name in _scheme_names():
        return name
    return "catppuccin"


def _is_scheme_setter(parser: ArgumentParser) -> bool:
    parts = parser.prog.split()
    return len(parts) >= 3 and parts[1] == "scheme" and parts[2] in ("preview", "set")


def _option_choices(
    parser: ArgumentParser, action, option_values: dict[str, str]
) -> list[tuple[str, str]]:
    dest = getattr(action, "dest", "")
    if _is_scheme_setter(parser):
        if dest == "name":
            return [
                (
                    name,
                    "derive colours from the current wallpaper"
                    if name == "dynamic"
                    else "colour scheme",
                )
                for name in _scheme_names()
            ]
        if dest == "flavour":
            names = _scheme_names()
            name = option_values.get("name") or _current_scheme_name()
            if name not in names:
                name = _current_scheme_name()
            try:
                flavours = sorted(get_scheme_flavours(name))
            except OSError:
                return []
            return [(flavour, f"flavour of {name}") for flavour in flavours]
        if dest == "variant":
            return [(variant, "Material colour variant") for variant in scheme_variants]
        if dest == "mode":
            return [("dark", "dark mode"), ("light", "light mode")]
    choices = getattr(action, "choices", None)
    if choices:
        description = getattr(action, "help", None) or ""
        return [(str(choice), description) for choice in choices]
    return []


def _positional_choices(
    parser: ArgumentParser, path: list[str], positional_values: list[str]
) -> list[tuple[str, str]]:
    actions = [
        action
        for action in parser._actions
        if not action.option_strings and not isinstance(action, _SubParsersAction)
    ]
    index = len(positional_values)
    if index >= len(actions):
        return []
    if path == ["doctor"] and index == 0:
        return [("check", "run health checks"), ("fix", "run a safe fix")]
    if path == ["doctor"] and index == 1 and positional_values[0] == "fix":
        return list(DOCTOR_FIXES.items())
    if path == ["completion"] and index == 0:
        return [
            (name, f"print {name} completion script")
            for name in ("bash", "zsh", "fish")
        ]
    action = actions[index]
    choices = getattr(action, "choices", None)
    description = getattr(action, "help", None) or ""
    return [(str(choice), description) for choice in choices] if choices else []


def _subcommand_choices(parser: ArgumentParser) -> list[tuple[str, str]]:
    sub = _subparser_action(parser)
    if sub is None:
        return []
    descriptions = {
        getattr(choice, "dest", ""): getattr(choice, "help", None) or ""
        for choice in getattr(sub, "_choices_actions", [])
    }
    return [
        (name, descriptions.get(name, ""))
        for name in sub.choices
        if name != "__complete"
    ]


def _filter(items: list[tuple[str, str]], prefix: str) -> list[tuple[str, str]]:
    seen: set[str] = set()
    result: list[tuple[str, str]] = []
    for value, description in items:
        if value.startswith(prefix) and value not in seen:
            seen.add(value)
            result.append((value, description))
    return result


def _render(items: list[tuple[str, str]], descriptions: bool) -> list[str]:
    if not descriptions:
        return [value for value, _ in items]
    rendered: list[str] = []
    for value, description in items:
        description = description.replace("\t", " ").replace("\n", " ")
        rendered.append(f"{value}\t{description}" if description else value)
    return rendered


def complete(words: list[str], descriptions: bool = False) -> list[str]:
    from aether_cli.parser import build_parser

    tokens = list(words) or [""]
    current = tokens[-1]
    parser = build_parser()
    path: list[str] = []
    option_values: dict[str, str] = {}
    positional_values: list[str] = []
    pending = None
    end_options = False

    for token in tokens[:-1]:
        if pending is not None:
            if pending.nargs == "?" and token.startswith("-") and token != "-":
                pending = None
            else:
                option_values[pending.dest] = token
                pending = None
                continue
        if not end_options and token == "--":
            end_options = True
            continue
        if not end_options and token.startswith("-") and token != "-":
            options = _option_map(parser)
            if token.startswith("--") and "=" in token:
                name, value = token.split("=", 1)
                action = options.get(name)
                if action is not None:
                    option_values[action.dest] = value
                continue
            action = options.get(token)
            if action is not None:
                if _takes_value(action):
                    pending = action
                else:
                    option_values[action.dest] = True
                continue
            continue
        sub = _subparser_action(parser)
        if not end_options and sub is not None and token in sub.choices:
            parser = sub.choices[token]
            path.append(token)
            positional_values = []
            continue
        positional_values.append(token)

    if pending is not None:
        if pending.nargs == "?" and current.startswith("-"):
            pending = None
        else:
            return _render(
                _filter(_option_choices(parser, pending, option_values), current),
                descriptions,
            )

    if current.startswith("-"):
        options = []
        for action in parser._actions:
            if isinstance(action, _SubParsersAction):
                continue
            description = getattr(action, "help", None) or ""
            options.extend((option, description) for option in action.option_strings)
        return _render(_filter(options, current), descriptions)

    if _subparser_action(parser) is not None:
        return _render(_filter(_subcommand_choices(parser), current), descriptions)
    return _render(
        _filter(_positional_choices(parser, path, positional_values), current),
        descriptions,
    )


class Command:
    args: Namespace

    def __init__(self, args: Namespace) -> None:
        self.args = args

    def run(self) -> None:
        name = COMPLETION_FILES[self.args.shell]
        path = shell_root / "cli" / "aether_cli" / "completions" / name
        try:
            sys.stdout.write(path.read_text(encoding="utf-8"))
        except OSError as error:
            fatal(f"could not read completion script {path}: {error}")
