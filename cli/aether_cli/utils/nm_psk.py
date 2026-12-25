#!/usr/bin/env python3
"""Update a saved NetworkManager Wi-Fi profile's PSK without putting it in argv.

Usage: nm_psk.py UUID PASSWD_FILE

PASSWD_FILE uses nmcli's passwd-file format:
    802-11-wireless-security.psk:<password>
"""

import sys
from pathlib import Path

import dbus

PREFIX = "802-11-wireless-security.psk:"


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit(__doc__)

    line = Path(sys.argv[2]).read_text().rstrip("\n")
    if not line.startswith(PREFIX):
        sys.exit("invalid password file")
    password = line[len(PREFIX) :]

    bus = dbus.SystemBus()
    settings = dbus.Interface(
        bus.get_object(
            "org.freedesktop.NetworkManager",
            "/org/freedesktop/NetworkManager/Settings",
        ),
        "org.freedesktop.NetworkManager.Settings",
    )
    try:
        path = settings.GetConnectionByUuid(dbus.String(sys.argv[1]))
    except dbus.DBusException as error:
        sys.exit(f"connection not found: {error}")

    connection = dbus.Interface(
        bus.get_object("org.freedesktop.NetworkManager", path),
        "org.freedesktop.NetworkManager.Settings.Connection",
    )
    data = connection.GetSettings()
    security = dbus.Dictionary(data.get("802-11-wireless-security", {}), signature="sv")
    if "key-mgmt" not in security:
        security["key-mgmt"] = dbus.String("wpa-psk")
    security["psk"] = dbus.String(password)
    security["psk-flags"] = dbus.UInt32(0)
    data["802-11-wireless-security"] = security

    try:
        connection.Update2(dbus.Dictionary(data, signature="sa{sv}"), dbus.UInt32(0))
    except dbus.DBusException as error:
        sys.exit(f"could not update password: {error}")


if __name__ == "__main__":
    main()
