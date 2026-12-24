#!/usr/bin/env python3
"""Native messaging hosts for the Firefox/Zen extensions that expect Caelestia's theme.

Two protocols share Aether's own state:

    caelestiafox   CaelestiaFox and the Caelestia Startpage. Sends scheme.json as a bare
                   scheme object, like the caelestia-dots host does.
    caelestia_tab  caelestia-tab. Sends {topic, value} messages for the scheme, the
                   wallpaper as a bounded JPEG data URL, and saved settings.

The hosts are launched by the browser with the extension id as an extra argument; the
protocol is the first argument the wrapper gives us. stdout carries framed JSON only.
"""

from __future__ import annotations

import base64
import json
import os
import struct
import subprocess
import sys
import threading
import time
from pathlib import Path
from typing import Any

# The wrapper runs this file directly, so make `aether_cli` importable without bin/aether.
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from aether_cli.utils.paths import (
    atomic_write,
    c_cache_dir,
    c_state_dir,
    scheme_path,
    wallpaper_link_path,
    wallpaper_path_path,
)

PROTOCOLS = ("caelestiafox", "caelestia_tab")
POLL_SECONDS = 0.4
CHUNK_SIZE = 512 * 1024
JPEG_SIZE = (1920, 1200)
VIDEO_EXTENSIONS = {".mp4", ".mkv", ".webm", ".mov", ".avi"}

SETTINGS_PATH = c_state_dir / "caelestia-tab.json"
WALLPAPER_CACHE = c_cache_dir / "browser" / "wallpaper.jpg"
WALLPAPER_SIGNATURE = c_cache_dir / "browser" / "wallpaper.sig"

_write_lock = threading.Lock()
_stop = threading.Event()
_wallpaper_memory: tuple[str, str | None] = ("", None)


def _write_exact(data: bytes) -> bool:
    with _write_lock:
        try:
            sys.stdout.buffer.write(data)
            sys.stdout.buffer.flush()
            return True
        except (BrokenPipeError, OSError):
            _stop.set()
            return False


def _write_message(message: Any) -> bool:
    payload = json.dumps(message, ensure_ascii=False, separators=(",", ":")).encode(
        "utf-8"
    )
    return _write_exact(struct.pack("<I", len(payload)) + payload)


def _read_exact(size: int) -> bytes | None:
    chunks: list[bytes] = []
    remaining = size
    while remaining > 0:
        chunk = sys.stdin.buffer.read(remaining)
        if not chunk:
            return None
        chunks.append(chunk)
        remaining -= len(chunk)
    return b"".join(chunks)


def _read_message() -> Any:
    header = _read_exact(4)
    if header is None:
        return None
    (size,) = struct.unpack("<I", header)
    body = _read_exact(size)
    if body is None:
        return None
    try:
        return json.loads(body.decode("utf-8"))
    except (UnicodeDecodeError, ValueError):
        return {}


def _read_scheme() -> dict[str, Any] | None:
    try:
        data = json.loads(scheme_path.read_text())
    except (OSError, ValueError):
        return None
    if isinstance(data, dict) and isinstance(data.get("colours"), dict):
        return data
    return None


def _wallpaper_source() -> Path | None:
    try:
        link = wallpaper_link_path
        if link.exists():
            resolved = link.resolve(strict=True)
            if resolved.is_file():
                return resolved
    except OSError:
        pass

    try:
        path = Path(wallpaper_path_path.read_text().strip())
        if path.is_file():
            return path
    except OSError:
        pass
    return None


def _signature(path: Path) -> str:
    try:
        stat = path.stat()
    except OSError:
        return ""
    return f"{path}:{stat.st_mtime_ns}:{stat.st_size}"


def _make_wallpaper(path: Path, target: Path) -> bool:
    target.parent.mkdir(parents=True, exist_ok=True)
    temp = target.with_name(f".{target.stem}.{os.getpid()}.jpg")
    try:
        if path.suffix.lower() in VIDEO_EXTENSIONS:
            subprocess.run(
                [
                    "ffmpeg",
                    "-y",
                    "-loglevel",
                    "error",
                    "-ss",
                    "0",
                    "-i",
                    str(path),
                    "-frames:v",
                    "1",
                    "-vf",
                    f"scale={JPEG_SIZE[0]}:{JPEG_SIZE[1]}:force_original_aspect_ratio=decrease",
                    "-q:v",
                    "3",
                    str(temp),
                ],
                timeout=20,
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        else:
            from PIL import Image

            with Image.open(path) as image:
                if getattr(image, "is_animated", False):
                    image.seek(0)
                image = image.convert("RGB")
                image.thumbnail(JPEG_SIZE, Image.Resampling.LANCZOS)
                image.save(temp, "JPEG", quality=85, optimize=True)

        os.replace(temp, target)
        return True
    except Exception:
        try:
            temp.unlink(missing_ok=True)
        except OSError:
            pass
        return False


def _wallpaper_payload() -> tuple[str, str | None]:
    """(signature, data URL). The URL is cached in memory and on disk by signature."""
    global _wallpaper_memory

    path = _wallpaper_source()
    if path is None:
        return ("none", None)

    signature = _signature(path)
    if signature == _wallpaper_memory[0]:
        return _wallpaper_memory

    try:
        if (
            WALLPAPER_CACHE.exists()
            and WALLPAPER_SIGNATURE.exists()
            and WALLPAPER_SIGNATURE.read_text().strip() == signature
        ):
            data = WALLPAPER_CACHE.read_bytes()
        else:
            raise FileNotFoundError
    except OSError:
        if not _make_wallpaper(path, WALLPAPER_CACHE):
            _wallpaper_memory = (signature, None)
            return _wallpaper_memory
        try:
            atomic_write(WALLPAPER_SIGNATURE, signature)
        except OSError:
            pass
        try:
            data = WALLPAPER_CACHE.read_bytes()
        except OSError:
            _wallpaper_memory = (signature, None)
            return _wallpaper_memory

    _wallpaper_memory = (
        signature,
        "data:image/jpeg;base64," + base64.b64encode(data).decode("ascii"),
    )
    return _wallpaper_memory


def _read_settings() -> dict[str, Any] | None:
    try:
        data = json.loads(SETTINGS_PATH.read_text())
    except (OSError, ValueError):
        return None
    if isinstance(data, dict) and isinstance(data.get("settings"), dict):
        return data
    return None


def _save_settings(settings: dict[str, Any]) -> None:
    SETTINGS_PATH.parent.mkdir(parents=True, exist_ok=True)
    atomic_write(
        SETTINGS_PATH,
        json.dumps(
            {"settings": settings, "mtime": int(time.time() * 1000)},
            ensure_ascii=False,
            separators=(",", ":"),
        ),
    )


def _send_tab(topic: str, value: Any) -> bool:
    message = {"topic": topic, "value": value}
    text = json.dumps(message, ensure_ascii=False, separators=(",", ":"))
    if len(text) <= CHUNK_SIZE:
        return _write_message(message)

    parts = [text[i : i + CHUNK_SIZE] for i in range(0, len(text), CHUNK_SIZE)]
    for index, part in enumerate(parts):
        if not _write_message({"part": index, "parts": len(parts), "data": part}):
            return False
    return True


def _handle_incoming(protocol: str, message: Any) -> None:
    if protocol != "caelestia_tab" or not isinstance(message, dict):
        return
    if message.get("topic") == "savedSettings" and message.get("command") == "save":
        settings = message.get("settings")
        if isinstance(settings, dict):
            try:
                _save_settings(settings)
            except OSError:
                pass


def _reader(protocol: str) -> None:
    while not _stop.is_set():
        message = _read_message()
        if message is None:
            _stop.set()
            return
        try:
            _handle_incoming(protocol, message)
        except Exception:
            pass


def _run(protocol: str) -> None:
    threading.Thread(target=_reader, args=(protocol,), daemon=True).start()

    scheme_sent: Any = object()
    wallpaper_sent: Any = object()
    settings_sent: Any = object()

    while not _stop.is_set():
        scheme = _read_scheme()
        scheme_key = (
            json.dumps(scheme, sort_keys=True, ensure_ascii=False) if scheme else None
        )
        if scheme_key != scheme_sent:
            if scheme is not None:
                if protocol == "caelestiafox":
                    _write_message(scheme)
                else:
                    _send_tab("scheme", scheme)
            scheme_sent = scheme_key

        if protocol == "caelestia_tab":
            signature, url = _wallpaper_payload()
            if (signature, url is not None) != wallpaper_sent:
                _send_tab("wallpaper", {"url": url} if url else None)
                wallpaper_sent = (signature, url is not None)

            settings = _read_settings()
            settings_key = (
                json.dumps(settings, sort_keys=True, ensure_ascii=False)
                if settings
                else None
            )
            if settings_key != settings_sent:
                if settings is not None:
                    _send_tab("savedSettings", settings)
                settings_sent = settings_key

        _stop.wait(POLL_SECONDS)


def main() -> None:
    protocol = sys.argv[1] if len(sys.argv) > 1 else "caelestiafox"
    if protocol not in PROTOCOLS:
        protocol = "caelestiafox"
    try:
        _run(protocol)
    except KeyboardInterrupt:
        pass
    finally:
        _stop.set()
        try:
            sys.stdout.buffer.close()
        except OSError:
            pass


if __name__ == "__main__":
    main()
