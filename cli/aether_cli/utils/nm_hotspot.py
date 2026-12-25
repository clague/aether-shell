#!/usr/bin/env python3
"""Create and start the Hotspot profile without putting its password in argv.

Usage: nm_hotspot.py IFACE SSID BAND
The WPA password is read from stdin, one line.
"""

import subprocess
import sys

import dbus

CONNECTION_NAME = "Hotspot"


def run(*args: str) -> str:
    result = subprocess.run(
        ["nmcli", *args], capture_output=True, text=True, check=False
    )
    if result.returncode != 0:
        raise RuntimeError(
            (result.stderr or result.stdout).strip() or f"nmcli {' '.join(args)} failed"
        )
    return result.stdout


def main() -> None:
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    iface, ssid, band = sys.argv[1:4]
    password = sys.stdin.readline().rstrip("\n")
    if len(password) < 8:
        sys.exit("hotspot password is too short")
    if band not in ("bg", "a"):
        band = "bg"

    try:
        # Hotspot is our profile; recreate it so stale settings do not survive.
        subprocess.run(
            ["nmcli", "connection", "delete", CONNECTION_NAME],
            capture_output=True,
            text=True,
            check=False,
        )
        args = ["connection", "add", "type", "wifi", "con-name", CONNECTION_NAME]
        if iface:
            args += ["ifname", iface]
        args += [
            "ssid",
            ssid,
            "802-11-wireless.mode",
            "ap",
            "802-11-wireless.band",
            band,
            "802-11-wireless-security.key-mgmt",
            "wpa-psk",
            "ipv4.method",
            "shared",
            "ipv6.method",
            "ignore",
            "connection.autoconnect",
            "no",
        ]
        run(*args)
        uuid = run(
            "-g", "connection.uuid", "connection", "show", "id", CONNECTION_NAME
        ).strip()
        if not uuid:
            raise RuntimeError("could not find the new Hotspot profile")

        bus = dbus.SystemBus()
        settings = dbus.Interface(
            bus.get_object(
                "org.freedesktop.NetworkManager",
                "/org/freedesktop/NetworkManager/Settings",
            ),
            "org.freedesktop.NetworkManager.Settings",
        )
        path = settings.GetConnectionByUuid(dbus.String(uuid))
        connection = dbus.Interface(
            bus.get_object("org.freedesktop.NetworkManager", path),
            "org.freedesktop.NetworkManager.Settings.Connection",
        )
        data = connection.GetSettings()
        security = dbus.Dictionary(
            data.get("802-11-wireless-security", {}), signature="sv"
        )
        security["key-mgmt"] = dbus.String("wpa-psk")
        security["psk"] = dbus.String(password)
        security["psk-flags"] = dbus.UInt32(0)
        data["802-11-wireless-security"] = security
        connection.Update2(dbus.Dictionary(data, signature="sa{sv}"), dbus.UInt32(0))
        run("connection", "up", "uuid", uuid)
    except (RuntimeError, dbus.DBusException) as error:
        sys.exit(f"could not start hotspot: {error}")


if __name__ == "__main__":
    main()
