import json
import os
import random
import subprocess
import tempfile
from argparse import Namespace
from pathlib import Path
from typing import cast

from materialyoucolor.hct import Hct
from materialyoucolor.utils.color_utils import argb_from_rgb
from PIL import Image

from aether_cli.utils.colourfulness import get_variant
from aether_cli.utils.hypr import message
from aether_cli.utils.material import get_colours_for_image
from aether_cli.utils.paths import (
    atomic_write,
    compute_hash,
    get_config,
    wallpaper_link_path,
    wallpaper_path_path,
    wallpaper_thumbnail_path,
    wallpapers_cache_dir,
)
from aether_cli.utils.scheme import Scheme, get_scheme
from aether_cli.utils.theme import apply_colours

IMAGE_EXTENSIONS = [".jpg", ".jpeg", ".png", ".webp", ".tif", ".tiff", ".gif"]
VIDEO_EXTENSIONS = [".mp4", ".mkv", ".webm", ".mov", ".avi"]


def is_video(path: Path) -> bool:
    return path.suffix.lower() in VIDEO_EXTENSIONS


def is_animated(path: Path) -> bool:
    return path.suffix.lower() == ".gif" or is_video(path)


def is_valid_wallpaper(path: Path) -> bool:
    return path.is_file() and path.suffix.lower() in IMAGE_EXTENSIONS + VIDEO_EXTENSIONS


def replace_symlink(link: Path, target: Path) -> None:
    link.parent.mkdir(parents=True, exist_ok=True)
    temp = link.with_name(f".{link.name}.{os.getpid()}.tmp")
    temp.unlink(missing_ok=True)
    temp.symlink_to(target)
    temp.replace(link)


def get_size(wall: Path) -> tuple[int, int]:
    if is_video(wall):
        out = subprocess.check_output(
            [
                "ffprobe",
                "-v",
                "error",
                "-select_streams",
                "v:0",
                "-show_entries",
                "stream=width,height:stream_side_data=rotation",
                "-of",
                "default=nw=1:nk=1",
                wall,
            ],
            text=True,
            stderr=subprocess.DEVNULL,
        )
        width, height, *rotation = map(int, out.split())
        if rotation and rotation[0] % 180 != 0:
            return height, width
        return width, height

    with Image.open(wall) as img:
        return img.size


def check_wall(wall: Path, filter_size: tuple[int, int], threshold: float) -> bool:
    try:
        width, height = get_size(wall)
    except (OSError, ValueError, subprocess.CalledProcessError):
        return False
    return width >= filter_size[0] * threshold and height >= filter_size[1] * threshold


def get_wallpaper() -> str | None:
    try:
        return wallpaper_path_path.read_text()
    except IOError:
        return None


def get_thumb(wall: Path, cache: Path) -> Path:
    thumb = cache / "thumbnail.jpg"

    if not thumb.exists():
        with Image.open(wall) as img:
            img = img.convert("RGB")
            img.thumbnail((128, 128), Image.Resampling.NEAREST)
            thumb.parent.mkdir(parents=True, exist_ok=True)
            fd, tmp = tempfile.mkstemp(
                dir=thumb.parent, prefix=f".{thumb.name}.", suffix=".tmp"
            )
            os.close(fd)
            try:
                img.save(tmp, "JPEG")
                os.replace(tmp, thumb)
            except OSError:
                Path(tmp).unlink(missing_ok=True)
                raise

    return thumb


def get_smart_opts(wall: Path, cache: Path) -> dict:
    opts_cache = cache / "smart.json"

    try:
        return json.loads(opts_cache.read_text())
    except (IOError, json.JSONDecodeError):
        pass

    opts = {}

    with Image.open(get_thumb(wall, cache)) as img:
        opts["variant"] = get_variant(img)
        img.thumbnail((1, 1), Image.Resampling.LANCZOS)

        # Cast the pixel to a tuple of 3 integers to safely unpack it
        pixel = cast(tuple[int, int, int], img.getpixel((0, 0)))
        hct = Hct.from_int(argb_from_rgb(*pixel))

        opts["mode"] = "light" if hct.tone > 60 else "dark"

    atomic_write(opts_cache, json.dumps(opts))

    return opts


def get_colours_for_wall(wall: Path | str, no_smart: bool) -> None:
    wall = Path(wall)
    scheme = get_scheme()
    cache = wallpapers_cache_dir / compute_hash(wall)

    if is_animated(wall):
        wall = extract_first_frame(wall)

    name = "dynamic"

    if not no_smart:
        smart_opts = get_smart_opts(wall, cache)
        scheme = Scheme(
            {
                "name": name,
                "flavour": scheme.flavour,
                "mode": smart_opts["mode"],
                "variant": smart_opts["variant"],
                "colours": scheme.colours,
            }
        )

    return {
        "name": name,
        "flavour": scheme.flavour,
        "mode": scheme.mode,
        "variant": scheme.variant,
        "colours": get_colours_for_image(get_thumb(wall, cache), scheme),
    }


def extract_first_frame(wall: Path) -> Path:
    cache = wallpapers_cache_dir / compute_hash(wall)
    output_path = cache / "first_frame.png"

    if output_path.exists():
        return output_path

    output_path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(
        dir=output_path.parent, prefix=f".{output_path.name}.", suffix=".tmp"
    )
    os.close(fd)
    temp_path = Path(tmp)
    try:
        if is_video(wall):
            subprocess.run(
                [
                    "ffmpeg",
                    "-y",
                    "-loglevel",
                    "error",
                    "-i",
                    wall,
                    "-frames:v",
                    "1",
                    temp_path,
                ],
                check=True,
                stdin=subprocess.DEVNULL,
            )
        else:
            with Image.open(wall) as img:
                try:
                    img.seek(0)
                except EOFError:
                    pass

                img = img.convert("RGB")
                img.save(temp_path, "PNG")
        temp_path.replace(output_path)
    except (OSError, subprocess.CalledProcessError):
        temp_path.unlink(missing_ok=True)
        raise

    return output_path


def set_wallpaper(wall: Path, no_smart: bool) -> None:
    # Make path absolute
    wall = Path(wall).resolve()

    if not is_valid_wallpaper(wall):
        raise ValueError(f'"{wall}" is not a valid image or video')

    # Use 1st frame of animated wallpapers for thumb only
    wall_cache = extract_first_frame(wall) if is_animated(wall) else wall

    # Update files
    wallpaper_path_path.parent.mkdir(parents=True, exist_ok=True)
    atomic_write(wallpaper_path_path, str(wall))
    replace_symlink(wallpaper_link_path, wall)

    cache = wallpapers_cache_dir / compute_hash(wall_cache)

    # Generate thumbnail or get from cache
    thumb = get_thumb(wall_cache, cache)
    replace_symlink(wallpaper_thumbnail_path, thumb)

    scheme = get_scheme()

    # Change mode and variant based on wallpaper colour
    if scheme.name == "dynamic" and not no_smart:
        smart_opts = get_smart_opts(wall_cache, cache)
        scheme.mode = smart_opts["mode"]
        scheme.variant = smart_opts["variant"]

    # Update colours
    scheme.update_colours()
    if not apply_colours(scheme.colours, scheme.mode):
        raise SystemExit(1)

    # Run custom post-hook if configured
    cfg = get_config().get("wallpaper", {})
    if post_hook := cfg.get("postHook"):
        subprocess.run(
            post_hook,
            shell=True,
            env={
                **os.environ,
                "WALLPAPER_PATH": str(wall),
                "SCHEME_NAME": scheme.name,
                "SCHEME_FLAVOUR": scheme.flavour,
                "SCHEME_MODE": scheme.mode,
                "SCHEME_VARIANT": scheme.variant,
                "SCHEME_COLOURS": json.dumps(scheme.colours),
                "THUMBNAIL_PATH": str(thumb),
            },
            stderr=subprocess.DEVNULL,
        )


def set_random(args: Namespace) -> None:
    directory = Path(args.random)
    if not directory.is_dir():
        fatal(f'"{directory}" is not a directory')

    walls = [f for f in directory.rglob("*") if is_valid_wallpaper(f)]
    if not walls:
        fatal("No valid wallpapers found")

    try:
        current = Path(wallpaper_path_path.read_text())
    except (FileNotFoundError, OSError):
        current = None

    random.shuffle(walls)

    if args.no_filter:
        candidates = [w for w in walls if w != current]
        if not candidates:
            fatal("Only valid wallpaper is current")
        set_wallpaper(random.choice(candidates), args.no_smart)
        return

    # Check lazily: filtering the whole directory opened every image, which is slow on a
    # folder of 4K wallpapers. The first acceptable one wins.
    try:
        monitors = cast(list[dict[str, int]], message("monitors"))
        filter_size = (
            min(m["width"] for m in monitors),
            min(m["height"] for m in monitors),
        )
    except Exception:
        # No compositor socket (TTY, CI): size cannot be compared, so accept any candidate.
        monitor_filter = None
    else:
        monitor_filter = filter_size

    for wall in walls:
        if wall == current:
            continue
        if monitor_filter is None or check_wall(wall, monitor_filter, args.threshold):
            set_wallpaper(wall, args.no_smart)
            return

    fatal("No valid wallpapers found")
