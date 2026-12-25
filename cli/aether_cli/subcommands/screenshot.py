import json
import shutil
import subprocess
import tempfile
import time
from argparse import Namespace
from datetime import datetime
from pathlib import Path

from aether_cli.utils import hypr
from aether_cli.utils.notify import notify
from aether_cli.utils.paths import (
    c_config_dir,
    screenshots_cache_dir,
    screenshots_dir,
    shell_root,
)
from aether_cli.utils.windowshot import render, style_from_config

CACHE_KEEP = 100
CACHE_MAX_AGE = 7 * 24 * 3600


def write_bytes_atomic(path: Path, data: bytes) -> None:
    path.parent.mkdir(exist_ok=True, parents=True)
    with tempfile.NamedTemporaryFile(
        dir=path.parent, prefix=f".{path.name}.", suffix=".tmp", delete=False
    ) as handle:
        handle.write(data)
        temp = Path(handle.name)
    try:
        temp.replace(path)
    except OSError:
        temp.unlink(missing_ok=True)
        raise


def prune_cache() -> None:
    if not screenshots_cache_dir.is_dir():
        return
    now = time.time()
    files = []
    for path in screenshots_cache_dir.glob("*.png"):
        try:
            files.append((path.stat().st_mtime, path))
        except OSError:
            continue
    files.sort(reverse=True)
    for index, (mtime, path) in enumerate(files):
        if index < CACHE_KEEP and now - mtime <= CACHE_MAX_AGE:
            continue
        try:
            path.unlink()
        except OSError:
            pass


class Command:
    args: Namespace

    def __init__(self, args: Namespace) -> None:
        self.args = args

    def run(self) -> None:
        if self.args.window is not None and self.args.region:
            raise ValueError("--window and --region cannot be used together")
        if self.args.clipboard and self.args.window is None:
            raise ValueError("--clipboard requires --window")
        if self.args.window is not None:
            self.window()
        elif self.args.region:
            self.region()
        else:
            self.fullscreen()

    def region(self) -> None:
        if self.args.region == "slurp":
            subprocess.run(
                [
                    "qs",
                    "-p",
                    str(shell_root),
                    "ipc",
                    "call",
                    "picker",
                    "openFreeze" if self.args.freeze else "open",
                ]
            )
        else:
            self._capture_editor(
                ["grim", "-l", "0", "-g", self.args.region.strip(), "-"]
            )

    def fullscreen(self) -> None:
        cmd = ["grim"]
        monitors = hypr.message("monitors")
        focused = (
            next((m for m in monitors if m.get("focused")), None)
            if isinstance(monitors, list)
            else None
        )
        screen = focused.get("name", "") if isinstance(focused, dict) else ""
        if screen:
            cmd += ["-o", screen]
        cmd += ["-"]
        self.capture(cmd, "Screenshot", screen)

    def window(self) -> None:
        stable = self.args.window
        if stable == "active":
            active = hypr.message("activewindow")
            stable = active.get("stableId", "") if isinstance(active, dict) else ""

        if not stable:
            raise ValueError("no focused window to capture")

        framed = render(
            self._output(["grim", "-T", str(stable), "-"]), self._window_style()
        )
        if self.args.clipboard:
            subprocess.run(
                ["wl-copy", "--type", "image/png"], input=framed, check=False
            )
        else:
            self._editor(framed, self._window_screen(str(stable)))

    @staticmethod
    def _window_style():
        try:
            data = json.loads((c_config_dir / "shell.json").read_text())
            frame = data.get("aether", {}).get("windowFrame", {})
            return style_from_config(frame if isinstance(frame, dict) else {})
        except (OSError, ValueError, TypeError):
            return style_from_config({})

    def _window_screen(self, stable: str) -> str:
        """The monitor the captured window is on, so the editor opens on that output."""
        try:
            clients = hypr.message("clients")
            monitors = hypr.message("monitors")
            if not isinstance(clients, list) or not isinstance(monitors, list):
                return ""
            client = next((c for c in clients if c.get("stableId") == stable), None)
            if not isinstance(client, dict):
                return ""
            monitor = next(
                (m for m in monitors if m.get("id") == client.get("monitor")), None
            )
            return monitor.get("name", "") if isinstance(monitor, dict) else ""
        except (OSError, ValueError, TypeError):
            return ""

    def _capture_editor(self, cmd: list[str]) -> None:
        self._editor(self._output(cmd), "")

    def _editor(self, data: bytes, screen: str = "") -> None:
        prune_cache()
        screenshots_cache_dir.mkdir(exist_ok=True, parents=True)
        dest = (
            screenshots_cache_dir
            / f"edit-{datetime.now().strftime('%Y%m%d%H%M%S%f')}.png"
        )
        write_bytes_atomic(dest, data)
        self._open_editor(dest, screen)

    def _open_editor(self, path: Path, screen: str = "") -> None:
        """Hand the capture to the running shell; fall back to swappy outside a session."""
        args = ["qs", "-p", str(shell_root), "ipc", "call", "screenshoteditor"]
        args += ["openOn", str(path), screen] if screen else ["open", str(path)]
        try:
            opened = (
                subprocess.run(
                    args,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    check=False,
                ).returncode
                == 0
            )
        except OSError:
            opened = False

        if opened:
            return

        swappy = shutil.which("swappy")
        if swappy:
            subprocess.Popen([swappy, "-f", str(path)], start_new_session=True)
        else:
            notify("Screenshot editor unavailable", f"The capture is stored in {path}")

    def capture(self, cmd: list[str], label: str, screen: str = "") -> None:
        sc_data = self._output(cmd)
        prune_cache()

        subprocess.run(["wl-copy"], input=sc_data, check=False)

        # Microseconds: two captures in the same second used to share a name, and the second
        # one silently replaced the first on save.
        dest = (
            screenshots_cache_dir / f"{datetime.now().strftime('%Y%m%d%H%M%S%f')}.png"
        )
        write_bytes_atomic(dest, sc_data)

        action = notify(
            "-i",
            "image-x-generic-symbolic",
            "-h",
            f"STRING:image-path:{dest}",
            "--action=open=Open",
            "--action=save=Save",
            f"{label} taken",
            f"{label} stored in {dest} and copied to clipboard",
        )

        if action == "open":
            self._open_editor(dest, screen)
        elif action == "save":
            new_dest = screenshots_dir / dest.name
            new_dest.parent.mkdir(exist_ok=True, parents=True)
            dest.rename(new_dest)
            notify(f"{label} saved", f"Saved to {new_dest}")

    @staticmethod
    def _output(cmd: list[str]) -> bytes:
        try:
            return subprocess.check_output(cmd)
        except subprocess.CalledProcessError as e:
            raise ValueError(f"{cmd[0]} failed with exit code {e.returncode}") from e
