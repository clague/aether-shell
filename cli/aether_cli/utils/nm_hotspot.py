#!/usr/bin/env python3
"""Create and start the Hotspot profile without putting its password in argv.

Usage:
  nm_hotspot.py [--keep-wifi] IFACE SSID BAND
  nm_hotspot.py --stop

The WPA password is read from stdin, one line. An empty line generates a new one.
With --keep-wifi, a virtual AP interface is created on the active Wi-Fi PHY so
an existing station connection stays up when the hardware supports AP+STA.
"""

import os
import re
import secrets
import subprocess
import sys
import time

import dbus

CONNECTION_NAME = "Hotspot"
AP_IFACE = "aether-ap0"
PASSWORD_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789"
HOTSPOT_TIMEOUT = 30


def run(*args: str) -> str:
    result = subprocess.run(
        ["nmcli", *args],
        capture_output=True,
        text=True,
        check=False,
        timeout=HOTSPOT_TIMEOUT,
    )
    if result.returncode != 0:
        raise RuntimeError(
            (result.stderr or result.stdout).strip() or f"nmcli {' '.join(args)} failed"
        )
    return result.stdout


def run_allow(*args: str) -> subprocess.CompletedProcess[str]:
    try:
        return subprocess.run(
            list(args),
            capture_output=True,
            text=True,
            check=False,
            timeout=HOTSPOT_TIMEOUT,
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        return subprocess.CompletedProcess(list(args), 1, "", str(error))


def generate_password() -> str:
    return "".join(secrets.choice(PASSWORD_ALPHABET) for _ in range(12))


def active_station(iface: str) -> dict[str, int] | None:
    """Return channel/frequency when iface is associated as a station."""
    if not iface:
        return None
    link = run_allow("iw", "dev", iface, "link")
    if link.returncode != 0 or "Connected to" not in link.stdout:
        return None
    info = run_allow("iw", "dev", iface, "info")
    if info.returncode != 0:
        return None
    match = re.search(r"channel\s+(\d+)\s+\((\d+)\s+MHz\)", info.stdout)
    if not match:
        return None
    return {
        "channel": int(match.group(1)),
        "freq": int(match.group(2)),
    }


def supports_ap_sta() -> bool:
    """Best-effort check that the radio advertises a managed+AP combination."""
    result = run_allow("iw", "list")
    if result.returncode != 0:
        return False
    for section in result.stdout.split("Wiphy ")[1:]:
        if "Supported interface modes:" not in section or "* AP" not in section:
            continue
        combo = re.search(
            r"valid interface combinations:(.*?)(?:\n\s*\n|\Z)", section, re.S
        )
        if not combo:
            continue
        if re.search(r"managed.*AP|AP.*managed", combo.group(1)):
            return True
    return False


def cleanup_virtual_ap() -> None:
    if run_allow("iw", "dev", AP_IFACE, "info").returncode != 0:
        return
    run_allow("pkexec", "iw", "dev", AP_IFACE, "del")


def create_virtual_ap(sta_iface: str) -> str:
    cleanup_virtual_ap()
    result = run_allow(
        "pkexec",
        "iw",
        "dev",
        sta_iface,
        "interface",
        "add",
        AP_IFACE,
        "type",
        "__ap",
    )
    if result.returncode != 0:
        cleanup_virtual_ap()
        raise RuntimeError(
            (result.stderr or result.stdout).strip()
            or "could not create virtual AP interface"
        )

    for _ in range(50):
        if os.path.exists(f"/sys/class/net/{AP_IFACE}"):
            break
        time.sleep(0.1)
    else:
        cleanup_virtual_ap()
        raise RuntimeError("virtual AP interface did not appear")

    info = run_allow("iw", "dev", AP_IFACE, "info")
    if "type AP" not in info.stdout:
        fix = run_allow("pkexec", "iw", "dev", AP_IFACE, "set", "type", "__ap")
        if fix.returncode != 0:
            cleanup_virtual_ap()
            raise RuntimeError(
                (fix.stderr or fix.stdout).strip() or "could not set AP interface type"
            )

    run_allow("nmcli", "device", "set", AP_IFACE, "managed", "yes")
    for _ in range(50):
        status = run_allow("nmcli", "-t", "-f", "DEVICE", "device", "status")
        if AP_IFACE in status.stdout.splitlines():
            break
        time.sleep(0.1)
    return AP_IFACE


def create_profile(
    iface: str,
    ssid: str,
    band: str,
    password: str,
    channel: int | None = None,
) -> None:
    run_allow("nmcli", "connection", "delete", CONNECTION_NAME)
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
    ]
    if channel is not None:
        args += ["802-11-wireless.channel", str(channel)]
    args += [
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
    security = dbus.Dictionary(data.get("802-11-wireless-security", {}), signature="sv")
    security["key-mgmt"] = dbus.String("wpa-psk")
    security["psk"] = dbus.String(password)
    security["psk-flags"] = dbus.UInt32(0)
    data["802-11-wireless-security"] = security
    connection.Update2(dbus.Dictionary(data, signature="sa{sv}"), dbus.UInt32(0))
    run("connection", "up", "uuid", uuid)


def start(iface: str, ssid: str, band: str, keep_wifi: bool) -> None:
    password = sys.stdin.readline().rstrip("\n")
    if not password:
        password = generate_password()
    if len(password) < 8:
        sys.exit("hotspot password is too short")
    if band not in ("bg", "a"):
        band = "bg"

    target_iface = iface
    target_band = band
    channel: int | None = None
    using_virtual_ap = False
    try:
        if keep_wifi and iface:
            station = active_station(iface)
            if station and supports_ap_sta():
                target_iface = create_virtual_ap(iface)
                using_virtual_ap = True
                target_band = "bg" if station["freq"] < 3000 else "a"
                channel = station["channel"]
        create_profile(target_iface, ssid, target_band, password, channel)
    except (RuntimeError, dbus.DBusException) as error:
        if using_virtual_ap:
            cleanup_virtual_ap()
        sys.exit(f"could not start hotspot: {error}")


def stop() -> None:
    subprocess.run(
        ["nmcli", "connection", "down", CONNECTION_NAME],
        capture_output=True,
        text=True,
        check=False,
        timeout=HOTSPOT_TIMEOUT,
    )
    cleanup_virtual_ap()


def main() -> None:
    args = sys.argv[1:]
    if args == ["--stop"]:
        stop()
        return
    keep_wifi = False
    if args and args[0] == "--keep-wifi":
        keep_wifi = True
        args = args[1:]
    if len(args) != 3:
        sys.exit(__doc__)
    iface, ssid, band = args
    start(iface, ssid, band, keep_wifi)


if __name__ == "__main__":
    main()
