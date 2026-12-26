#!/usr/bin/env python3
"""Tests the Bluetooth agent's response matching without touching BlueZ or D-Bus."""

import importlib.util
import socket
import sys
import types
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def stub_modules() -> None:
    # bt-agent.py declares dbus.service decorators and a dbus.service.Object base at import
    # time. The matching logic under test never calls D-Bus, so tiny stubs keep this test
    # runnable without python-dbus or PyGObject.
    dbus = types.ModuleType("dbus")

    class DBusException(Exception):
        pass

    dbus.DBusException = DBusException
    dbus.SystemBus = lambda: None
    dbus.Interface = lambda *args, **kwargs: None
    dbus.String = str
    dbus.UInt32 = int

    dbus_mainloop = types.ModuleType("dbus.mainloop")
    dbus_glib = types.ModuleType("dbus.mainloop.glib")
    dbus_glib.DBusGMainLoop = lambda *args, **kwargs: None
    dbus_mainloop.glib = dbus_glib
    dbus.mainloop = dbus_mainloop

    dbus_service = types.ModuleType("dbus.service")

    class ServiceObject:
        def __init__(self, *args, **kwargs):
            pass

    def method(*args, **kwargs):
        def decorate(function):
            return function

        return decorate

    dbus_service.Object = ServiceObject
    dbus_service.method = method
    dbus.service = dbus_service

    gi = types.ModuleType("gi")
    repository = types.ModuleType("gi.repository")
    repository.GLib = type("GLib", (), {})
    gi.repository = repository

    sys.modules.update(
        {
            "dbus": dbus,
            "dbus.mainloop": dbus_mainloop,
            "dbus.mainloop.glib": dbus_glib,
            "dbus.service": dbus_service,
            "gi": gi,
            "gi.repository": repository,
        }
    )


def load_agent():
    stub_modules()
    spec = importlib.util.spec_from_file_location(
        "aether_bt_agent", ROOT / "scripts" / "bt-agent.py"
    )
    agent = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(agent)
    return agent


def main() -> int:
    agent = load_agent()
    checks = 0
    failures = 0

    def check(name: str, ok: bool) -> None:
        nonlocal checks, failures
        checks += 1
        if not ok:
            failures += 1
            print(f"  FAIL: {name}", file=sys.stderr)

    sent, peer = socket.socketpair()
    peer.settimeout(1.0)
    bridge = agent.SocketBridge()
    bridge._client = sent

    try:
        # A reply to the previous request must not satisfy the next one.
        peer.sendall(b'{"type":"confirm","id":"old"}\n')
        response = bridge.wait_for_response("new", timeout=0.15)
        check("stale confirmation is ignored", response is None)
        check("timeout sends cancel", b'"cancel"' in peer.recv(4096))

        # Old and malformed lines before the matching reply are skipped.
        peer.sendall(
            b'{"type":"confirm","id":"old"}\n'
            b"not json\n"
            b'{"type":"passkey","id":"new2","value":"123456"}\n'
        )
        response = bridge.wait_for_response("new2", timeout=0.5)
        check("matching id is accepted", isinstance(response, dict))
        check(
            "matching response keeps its value",
            isinstance(response, dict)
            and response.get("type") == "passkey"
            and response.get("value") == "123456",
        )

        # A reply with no id is not accepted as the answer.
        peer.sendall(b'{"type":"confirm"}\n')
        check(
            "id-less reply is ignored",
            bridge.wait_for_response("new3", timeout=0.15) is None,
        )
    finally:
        sent.close()
        peer.close()

    print(f"{'FAIL' if failures else 'PASS'}: {checks} check(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
