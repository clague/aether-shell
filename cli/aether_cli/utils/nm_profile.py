#!/usr/bin/env python3
"""Create NetworkManager profiles and update their secrets without putting secrets in argv.

Usage:
  nm_profile.py add          # profile spec in $NM_PROFILE_SPEC (JSON)
  nm_profile.py secrets REF  # {"section.property": value, ...} in $NM_SECRETS (JSON)
  nm_profile.py --self-test
"""

import json
import os
import re
import subprocess
import sys

NM = "org.freedesktop.NetworkManager"
NM_SETTINGS = f"{NM}/Settings"
NM_SETTINGS_CONNECTION = f"{NM}/Settings.Connection"
UUID_RE = re.compile(
    r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
)


def clean_env() -> dict:
    env = os.environ.copy()
    env.pop("NM_PROFILE_SPEC", None)
    env.pop("NM_SECRETS", None)
    return env


def nmcli(*args: str):
    return subprocess.run(
        ["nmcli", *args],
        text=True,
        capture_output=True,
        env=clean_env(),
        check=False,
    )


def build_add_args(spec: dict) -> list[str]:
    name = (spec.get("name") or spec.get("ssid") or "").strip()
    ssid = (spec.get("ssid") or "").strip()
    if not name or not ssid:
        raise ValueError("SSID is required")

    security = spec.get("security") or "wpa-psk"
    hidden = bool(spec.get("hidden"))
    args = [
        "connection",
        "add",
        "type",
        "wifi",
        "con-name",
        name,
        "ifname",
        (spec.get("ifname") or "*").strip() or "*",
        "ssid",
        ssid,
        "--",
        "802-11-wireless.hidden",
        "yes" if hidden else "no",
    ]

    if security in ("wpa-psk", "sae"):
        args += [
            "802-11-wireless-security.key-mgmt",
            security,
        ]
    elif security == "wpa-eap":
        eap = (spec.get("eapMethod") or "peap").lower()
        args += [
            "802-11-wireless-security.key-mgmt",
            "wpa-eap",
            "802-1x.eap",
            eap,
        ]
        if spec.get("identity"):
            args += ["802-1x.identity", str(spec["identity"])]
        if spec.get("anonymousIdentity"):
            args += ["802-1x.anonymous-identity", str(spec["anonymousIdentity"])]
        if eap in ("peap", "ttls"):
            args += [
                "802-1x.phase2-auth",
                (spec.get("phase2Auth") or "mschapv2").lower(),
            ]
        if eap == "tls":
            if spec.get("clientCert"):
                args += ["802-1x.client-cert", str(spec["clientCert"])]
            if spec.get("privateKey"):
                args += ["802-1x.private-key", str(spec["privateKey"])]
        if spec.get("caCert"):
            args += ["802-1x.ca-cert", str(spec["caCert"])]
        else:
            args += [
                "802-1x.system-ca-certs",
                "yes" if spec.get("systemCaCerts", True) else "no",
            ]
        if spec.get("domainSuffixMatch"):
            args += ["802-1x.domain-suffix-match", str(spec["domainSuffixMatch"])]
    elif security != "none":
        raise ValueError(f"unsupported security mode: {security}")

    return args


def secrets_for_spec(spec: dict) -> dict[str, dict[str, str]]:
    security = spec.get("security") or "wpa-psk"
    out: dict[str, dict[str, str]] = {}
    if security in ("wpa-psk", "sae") and spec.get("password"):
        out["802-11-wireless-security"] = {"psk": str(spec["password"])}
    elif security == "wpa-eap":
        sec = {}
        if spec.get("password"):
            sec["password"] = str(spec["password"])
        if spec.get("privateKeyPassword"):
            sec["private-key-password"] = str(spec["privateKeyPassword"])
        if sec:
            out["802-1x"] = sec
    return out


def resolve_uuid(ref: str) -> str:
    ref = ref.strip()
    if UUID_RE.match(ref):
        return ref
    result = nmcli("-g", "connection.uuid", "connection", "show", ref)
    if result.returncode != 0 or not result.stdout.strip():
        raise RuntimeError(
            result.stderr.strip()
            or result.stdout.strip()
            or f"connection not found: {ref}"
        )
    return result.stdout.strip().splitlines()[0].strip()


def apply_secrets(ref: str, secrets: dict[str, dict[str, str]]) -> None:
    import dbus

    uuid = resolve_uuid(ref)
    bus = dbus.SystemBus()
    settings = dbus.Interface(
        bus.get_object(NM, NM_SETTINGS), "org.freedesktop.NetworkManager.Settings"
    )
    try:
        path = settings.GetConnectionByUuid(dbus.String(uuid))
    except dbus.DBusException as error:
        raise RuntimeError(f"connection not found: {error}") from error

    connection = dbus.Interface(
        bus.get_object(NM, path),
        "org.freedesktop.NetworkManager.Settings.Connection",
    )
    data = connection.GetSettings()
    for section, props in secrets.items():
        sec = dbus.Dictionary(data.get(section, {}), signature="sv")
        for key, value in props.items():
            if key.endswith("-flags"):
                sec[key] = dbus.UInt32(int(value))
            else:
                sec[key] = dbus.String(str(value))
        if section == "802-11-wireless-security" and "psk" in props:
            sec["psk-flags"] = dbus.UInt32(0)
        data[section] = sec
    try:
        connection.Update2(dbus.Dictionary(data, signature="sa{sv}"), dbus.UInt32(0))
    except dbus.DBusException as error:
        raise RuntimeError(f"could not update secrets: {error}") from error


def fail(message: str, exit_code: int = 1) -> int:
    print(message, file=sys.stderr)
    return exit_code


def cmd_add() -> int:
    try:
        spec = json.loads(os.environ["NM_PROFILE_SPEC"])
    except (KeyError, json.JSONDecodeError) as error:
        return fail(f"invalid profile spec: {error}", 2)

    name = (spec.get("name") or spec.get("ssid") or "").strip()
    try:
        args = build_add_args(spec)
    except ValueError as error:
        return fail(str(error), 2)

    existing = nmcli("-g", "connection.uuid", "connection", "show", name)
    if existing.returncode == 0 and existing.stdout.strip():
        deleted = nmcli("connection", "delete", name)
        if deleted.returncode != 0:
            return fail(deleted.stderr.strip() or deleted.stdout.strip())

    added = nmcli(*args)
    if added.returncode != 0:
        return fail(added.stderr.strip() or added.stdout.strip(), added.returncode)

    created_uuid = ""
    query = nmcli("-g", "connection.uuid", "connection", "show", name)
    if query.returncode == 0:
        created_uuid = (
            query.stdout.strip().splitlines()[0] if query.stdout.strip() else ""
        )

    secrets = secrets_for_spec(spec)
    if secrets:
        if not created_uuid:
            nmcli("connection", "delete", name)
            return fail("could not resolve the new connection UUID")
        try:
            apply_secrets(created_uuid, secrets)
        except RuntimeError as error:
            nmcli("connection", "delete", "uuid", created_uuid)
            return fail(str(error))

    target = created_uuid or name
    up = nmcli("connection", "up", "uuid" if created_uuid else "id", target)
    if up.returncode != 0:
        return fail(up.stderr.strip() or up.stdout.strip(), up.returncode)
    print(up.stdout.strip() or added.stdout.strip())
    return 0


def cmd_secrets(ref: str) -> int:
    try:
        flat = json.loads(os.environ["NM_SECRETS"])
    except (KeyError, json.JSONDecodeError) as error:
        return fail(f"invalid secrets payload: {error}", 2)

    grouped: dict[str, dict[str, str]] = {}
    for dotted, value in flat.items():
        section, _, key = dotted.partition(".")
        if not section or not key:
            return fail(f"invalid secret key: {dotted}", 2)
        grouped.setdefault(section, {})[key] = value
    try:
        apply_secrets(ref, grouped)
    except RuntimeError as error:
        return fail(str(error))
    return 0


def self_test() -> int:
    spec = {
        "ssid": "Campus",
        "security": "wpa-eap",
        "eapMethod": "peap",
        "identity": "alice",
        "password": "super-secret",
        "anonymousIdentity": "anon",
        "phase2Auth": "mschapv2",
        "systemCaCerts": False,
        "caCert": "/etc/ssl/campus.pem",
    }
    args = build_add_args(spec)
    assert "--" in args and "802-1x.eap" in args and "alice" in args
    assert "super-secret" not in args
    assert args[args.index("802-11-wireless.hidden") + 1] == "no"
    assert secrets_for_spec(spec) == {"802-1x": {"password": "super-secret"}}

    sae = {"ssid": "Home", "security": "sae", "password": "wpa3-secret"}
    assert secrets_for_spec(sae) == {"802-11-wireless-security": {"psk": "wpa3-secret"}}
    assert "wpa3-secret" not in build_add_args(sae)

    open_spec = {"ssid": "Cafe", "security": "none"}
    assert secrets_for_spec(open_spec) == {}
    print("PASS self-test: profile args stay secret-free and secret maps are scoped")
    return 0


def main() -> int:
    if "--self-test" in sys.argv:
        return self_test()
    if len(sys.argv) < 2:
        return fail(__doc__, 2)
    if sys.argv[1] == "add":
        return cmd_add()
    if sys.argv[1] == "secrets" and len(sys.argv) == 3:
        return cmd_secrets(sys.argv[2])
    return fail(__doc__, 2)


if __name__ == "__main__":
    sys.exit(main())
