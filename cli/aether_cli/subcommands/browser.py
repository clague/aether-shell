"""Install the native-messaging hosts for the Firefox extensions that expect Caelestia.

CaelestiaFox and Caelestia Startpage connect to the `caelestiafox` host; caelestia-tab
connects to `caelestia_tab`. Both point at wrappers that run Aether's host script, which
reads Aether's own state, so the extensions work without a caelestia install.

The manifests are written where Firefox (and Zen) look for them. Existing manifests are
backed up once as `<name>.json.aether.bak`.
"""

import json
import shlex
import sys
from argparse import Namespace
from pathlib import Path

from aether_cli.utils.io import fatal, info
from aether_cli.utils.paths import (
    atomic_write,
    atomic_write_user,
    c_data_dir,
    config_dir,
    shell_root,
)

HOSTS = {
    "caelestiafox": {
        "description": "Aether theme host for CaelestiaFox and Caelestia Startpage",
        "extensions": ["caelestiafox@caelestia.org", "start-page@caelestia.org"],
    },
    "caelestia_tab": {
        "description": "Aether theme and wallpaper host for caelestia-tab",
        "extensions": ["caelestia-tab@hu-tao.dev"],
    },
}


def manifest_dirs() -> list[Path]:
    dirs = [
        Path.home() / ".mozilla" / "native-messaging-hosts",
        config_dir / "mozilla" / "native-messaging-hosts",
    ]
    if (Path.home() / ".zen").is_dir():
        dirs.append(Path.home() / ".zen" / "native-messaging-hosts")
    return dirs


class Command:
    args: Namespace

    def __init__(self, args: Namespace) -> None:
        self.args = args

    def run(self) -> None:
        host_script = shell_root / "cli" / "aether_cli" / "native_host.py"
        if not host_script.is_file():
            fatal(f"native host script missing: {host_script}")

        wrappers = c_data_dir / "native-hosts"
        wrappers.mkdir(parents=True, exist_ok=True)

        for protocol, spec in HOSTS.items():
            wrapper = wrappers / protocol
            content = (
                "#!/bin/sh\n"
                f"exec {shlex.quote(sys.executable)} "
                f'{shlex.quote(str(host_script))} {protocol} "$@"\n'
            )
            atomic_write(wrapper, content)
            wrapper.chmod(0o755)

            manifest = {
                "name": protocol,
                "description": spec["description"],
                "path": str(wrapper),
                "type": "stdio",
                "allowed_extensions": spec["extensions"],
            }
            manifest_text = json.dumps(manifest, indent=2) + "\n"

            for directory in manifest_dirs():
                directory.mkdir(parents=True, exist_ok=True)
                target = directory / f"{protocol}.json"
                atomic_write_user(target, manifest_text)
                info(f"installed {protocol} for {target}")

        info("restart Firefox or Zen to connect the extensions")
