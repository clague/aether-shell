"""Run the Doctor checks and safe fixes from scripts/doctor.py."""

import json
import subprocess
import sys
from argparse import Namespace

from aether_cli.utils.i18n import current_language, tr
from aether_cli.utils.io import error, fatal, info
from aether_cli.utils.paths import shell_root

SCRIPT = shell_root / "scripts" / "doctor.py"


def run_script(*args: str) -> subprocess.CompletedProcess[str]:
    try:
        result = subprocess.run(
            [sys.executable, str(SCRIPT), *args],
            capture_output=True,
            check=False,
            text=True,
        )
    except OSError as problem:
        fatal(f"could not run {SCRIPT}: {problem}")
    if result.returncode != 0:
        message = (result.stderr or result.stdout).strip()
        fatal(message or f"{SCRIPT.name} exited with status {result.returncode}")
    return result


def print_human(checks: list[dict], language: str) -> None:
    labels = {
        "ok": tr("ok", "正常", language),
        "warn": tr("warn", "警告", language),
        "bad": tr("bad", "问题", language),
        "info": tr("info", "信息", language),
    }
    hint_label = tr("hint", "提示", language)
    fix_label = tr("fix", "修复", language)
    for item in checks:
        status = item.get("status", "info")
        label = labels.get(status, status)
        title = item.get("title") or item.get("id") or "?"
        detail = item.get("detail") or ""
        print(f"[{label}] {title}: {detail}")
        if item.get("hint"):
            print(f"  {hint_label}: {item['hint']}")
        if item.get("fix"):
            print(
                f"  {fix_label}: aether doctor fix {item.get('id')}"
                + (f" {item['fix']}" if item["fix"] != item.get("id") else "")
            )
        for row in item.get("items") or []:
            sub = f": {row['sub']}" if row.get("sub") else ""
            print(f"  - {row.get('label', '?')}{sub}")
            if row.get("fix"):
                arg = row.get("arg")
                print(
                    f"    {fix_label}: aether doctor fix {row['fix']}"
                    + (f" {arg}" if arg else "")
                )
            if row.get("keepArg"):
                print(f"    {fix_label}: aether doctor fix keep {row['keepArg']}")

    bad = sum(1 for item in checks if item.get("status") == "bad")
    warn = sum(1 for item in checks if item.get("status") == "warn")
    if bad or warn:
        print(
            tr(
                f"{bad} problem(s), {warn} warning(s)",
                f"{bad} 个问题，{warn} 个警告",
                language,
            )
        )
    else:
        print(tr("No problems found", "未发现问题", language))


class Command:
    args: Namespace

    def __init__(self, args: Namespace) -> None:
        self.args = args

    def run(self) -> None:
        language = current_language()
        action = getattr(self.args, "action", "check") or "check"
        if action == "fix":
            self.run_fix(language)
        else:
            self.run_check(language)

    def run_check(self, language: str) -> None:
        result = run_script("check")
        try:
            checks = json.loads(result.stdout)
        except ValueError as problem:
            fatal(f"could not parse doctor output: {problem}")
        if not isinstance(checks, list):
            fatal("doctor output was not a list of checks")
        if getattr(self.args, "json", False):
            sys.stdout.write(result.stdout)
            if not result.stdout.endswith("\n"):
                print()
        else:
            print_human(checks, language)
        if any(item.get("status") == "bad" for item in checks):
            raise SystemExit(1)

    def run_fix(self, language: str) -> None:
        fix_id = getattr(self.args, "id", None)
        if not fix_id:
            fatal(
                tr(
                    "usage: aether doctor fix <id> [arg]",
                    "用法：aether doctor fix <id> [arg]",
                    language,
                )
            )
        arg = getattr(self.args, "arg", None)
        result = run_script("fix", fix_id, *([arg] if arg else []))
        try:
            payload = json.loads(result.stdout)
        except ValueError as problem:
            fatal(f"could not parse doctor fix output: {problem}")
        if not isinstance(payload, dict):
            fatal("doctor fix output was not an object")
        if getattr(self.args, "json", False):
            sys.stdout.write(result.stdout)
            if not result.stdout.endswith("\n"):
                print()
        else:
            message = payload.get("message") or ""
            if payload.get("ok"):
                info(message)
            else:
                error(message)
        if not payload.get("ok"):
            raise SystemExit(1)
