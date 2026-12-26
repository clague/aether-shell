#!/usr/bin/env python3
"""Clipboard history helper for the native clipboard manager.

list <limit> <cache-dir>       JSON array of history items
thumbs <cache-dir> <id>...     one JSON line per generated thumbnail
copy <id>                      decode an item into wl-copy
delete <id> <cache-dir>        remove an item and its cached thumbnail
"""

import io
import json
import os
import re
import subprocess
import sys
from pathlib import Path

RE_BINARY = re.compile(r"\[\[\s*binary\s+data\s+([^\]]+)\]\]")
RE_DIMS = re.compile(r"(\d+x\d+)")
RE_SIZE = re.compile(r"([\d\.]+\s*[KMGT]?i?B)", re.IGNORECASE)
RE_FMT = re.compile(r"\b(png|jpe?g|webp|gif)\b", re.IGNORECASE)


def item_description(preview: str) -> dict:
    if preview.startswith("[[ binary data"):
        match = RE_BINARY.search(preview)
        raw = match.group(1).strip() if match else preview
        dims_match = RE_DIMS.search(raw)
        size_match = RE_SIZE.search(raw)
        fmt_match = RE_FMT.search(raw)
        dims = dims_match.group(1).replace("x", " × ") if dims_match else ""
        size = size_match.group(1) if size_match else ""
        fmt = fmt_match.group(1).upper() if fmt_match else "IMAGE"
        tags = [part for part in (dims, size, fmt) if part]
        return {
            "type": "image",
            "title": f"Image ({dims or size})",
            "details": " • ".join(tags) if tags else raw,
        }

    text = preview.strip()
    if text.startswith(("http://", "https://")):
        kind = "url"
    elif "\n" in text or len(text) > 40:
        kind = "code"
    else:
        kind = "text"
    title = " ".join(text.split())
    return {
        "type": kind,
        "title": title,
        "details": f"{len(text)} chars",
    }


def get_list(limit: int, cache_dir: Path) -> list:
    try:
        raw = subprocess.check_output(["cliphist", "list"], stderr=subprocess.DEVNULL)
    except Exception:
        return []

    cache_dir.mkdir(parents=True, exist_ok=True)
    cached = {entry.name for entry in cache_dir.iterdir() if entry.is_file()}
    items = []
    target = raw.decode("utf-8", errors="replace").splitlines()
    if limit > 0:
        target = target[:limit]

    for line in target:
        parts = line.split("\t", 1)
        if len(parts) < 2:
            continue
        item_id, preview = parts[0].strip(), parts[1]
        if not item_id.isdigit():
            continue
        meta = item_description(preview)
        thumb = ""
        if meta["type"] == "image" and f"{item_id}.png" in cached:
            thumb = str(cache_dir / f"{item_id}.png")
        items.append(
            {
                "id": item_id,
                "preview": preview,
                "isImage": meta["type"] == "image",
                "type": meta["type"],
                "title": meta["title"],
                "details": meta["details"],
                "thumb": thumb,
            }
        )
    return items


def generate_thumbs(cache_dir: Path, item_ids: list[str]) -> None:
    cache_dir.mkdir(parents=True, exist_ok=True)
    from PIL import Image

    for item_id in dict.fromkeys(item_ids):
        if not item_id.isdigit():
            continue
        target = cache_dir / f"{item_id}.png"
        if target.exists():
            print(json.dumps({"id": item_id, "thumb": str(target)}), flush=True)
            continue
        try:
            raw = subprocess.check_output(
                ["cliphist", "decode", item_id], stderr=subprocess.DEVNULL
            )
            with Image.open(io.BytesIO(raw)) as img:
                img = img.convert("RGBA")
                img.thumbnail((360, 240), Image.Resampling.LANCZOS)
                tmp = cache_dir / f".{item_id}.{os.getpid()}.tmp.png"
                img.save(tmp, "PNG")
                os.replace(tmp, target)
            print(json.dumps({"id": item_id, "thumb": str(target)}), flush=True)
        except Exception:
            continue


def copy_item(item_id: str) -> None:
    if not item_id.isdigit():
        return
    try:
        decoded = subprocess.check_output(
            ["cliphist", "decode", item_id], stderr=subprocess.DEVNULL
        )
        subprocess.run(["wl-copy"], input=decoded, check=True)
    except Exception:
        return


def delete_item(item_id: str, cache_dir: Path) -> None:
    if not item_id.isdigit():
        return
    try:
        subprocess.run(
            ["cliphist", "delete"], input=f"{item_id}\t\n".encode(), check=True
        )
    except Exception:
        pass
    (cache_dir / f"{item_id}.png").unlink(missing_ok=True)


def self_test() -> int:
    image = item_description("[[ binary data 120 KiB png 1920x1080 ]]")
    if image["type"] != "image" or "1920 × 1080" not in image["title"] or "PNG" not in image["details"]:
        print("clipboard-helper self-test: image metadata failed", file=sys.stderr)
        return 1
    url = item_description("https://example.com/a")
    if url["type"] != "url":
        print("clipboard-helper self-test: URL classification failed", file=sys.stderr)
        return 1
    code = item_description("const value = 1;\nconsole.log(value)")
    if code["type"] != "code":
        print("clipboard-helper self-test: code classification failed", file=sys.stderr)
        return 1
    text = item_description("plain clipboard text")
    if text["type"] != "text" or text["title"] != "plain clipboard text":
        print("clipboard-helper self-test: text classification failed", file=sys.stderr)
        return 1
    print("clipboard-helper self-test: PASS")
    return 0


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--self-test":
        sys.exit(self_test())
    command = sys.argv[1] if len(sys.argv) > 1 else "list"
    if command == "list":
        limit = (
            int(sys.argv[2]) if len(sys.argv) > 2 and sys.argv[2].isdigit() else 1000
        )
        cache = (
            Path(sys.argv[3])
            if len(sys.argv) > 3
            else Path.home() / ".cache" / "aether" / "clipboard" / "thumbs"
        )
        print(json.dumps(get_list(limit, cache)))
    elif command == "thumbs" and len(sys.argv) > 3:
        generate_thumbs(Path(sys.argv[2]), sys.argv[3:])
    elif command == "copy" and len(sys.argv) > 2:
        copy_item(sys.argv[2])
    elif command == "delete" and len(sys.argv) > 3:
        delete_item(sys.argv[2], Path(sys.argv[3]))
