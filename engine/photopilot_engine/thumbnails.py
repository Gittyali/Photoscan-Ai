"""On-demand thumbnail generation with a persistent disk cache.

The UI never loads full-resolution photos into memory. Instead it asks the
engine for a thumbnail path; the engine returns a cached small JPEG, generating
it once and reusing it thereafter. The cache key includes the file's size and
modification time so an edited file regenerates automatically.
"""

from __future__ import annotations

import hashlib
from pathlib import Path

from .imageio import ImageOpenError, make_thumbnail, open_image
from .log import get_logger

log = get_logger()


class ThumbnailCache:
    def __init__(self, cache_dir: Path) -> None:
        self._dir = Path(cache_dir) / "thumbnails"
        self._dir.mkdir(parents=True, exist_ok=True)

    def _key(self, path: str, size_bytes: int, modified: float, size: int) -> str:
        raw = f"{path}|{size_bytes}|{modified:.0f}|{size}".encode("utf-8")
        return hashlib.sha1(raw).hexdigest()

    def get(
        self,
        path: str,
        size_bytes: int,
        modified: float,
        size: int = 320,
    ) -> str | None:
        """Return a filesystem path to a cached thumbnail, generating it if
        needed. Returns ``None`` if the source image can't be read."""

        key = self._key(path, size_bytes, modified, size)
        out = self._dir / f"{key}.jpg"
        if out.exists():
            return str(out)
        try:
            with open_image(path) as img:
                thumb = make_thumbnail(img, size)
                thumb.save(out, format="JPEG", quality=82, optimize=True)
            return str(out)
        except ImageOpenError as exc:
            log.debug("Thumbnail skipped for %s: %s", path, exc)
            return None
        except Exception as exc:  # noqa: BLE001
            log.debug("Thumbnail failed for %s: %s", path, exc)
            return None

    def clear(self) -> None:
        for f in self._dir.glob("*.jpg"):
            try:
                f.unlink()
            except OSError:
                pass
