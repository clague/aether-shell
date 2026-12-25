import json
from pathlib import Path

from aether_cli.utils.paths import (
    atomic_write,
    compute_hash,
    scheme_cache_dir,
    wallpaper_thumbnail_path,
)


def get_score_for_image(image: Path | str, cache_base: Path):
    from materialyoucolor.hct import Hct

    cache = cache_base / "score.json"

    try:
        return Hct.from_int(int(cache.read_text()))
    except (OSError, TypeError, ValueError):
        pass

    from aether_cli.utils.material.score import score

    s = score(str(image))

    atomic_write(cache, str(s.to_int()))

    return s


def get_colours_for_image(
    image: Path | str = wallpaper_thumbnail_path, scheme=None
) -> dict[str, str]:
    if scheme is None:
        from aether_cli.utils.scheme import get_scheme

        scheme = get_scheme()

    cache_base = scheme_cache_dir / compute_hash(image)
    cache = (cache_base / scheme.variant / scheme.flavour / scheme.mode).with_suffix(
        ".json"
    )

    try:
        with cache.open("r") as f:
            return json.load(f)
    except (IOError, json.JSONDecodeError):
        pass

    from aether_cli.utils.material.generator import gen_scheme

    primary = get_score_for_image(image, cache_base)
    scheme = gen_scheme(scheme, primary)

    atomic_write(cache, json.dumps(scheme))

    return scheme
