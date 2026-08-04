"""Safe, forgiving image loading.

A single corrupt, locked, or unreadable file must never take down a scan of
10,000 photos. Every function here catches its own errors and reports them
through return values instead of exceptions where practical.

HEIC/HEIF support is provided by ``pillow-heif`` when installed; if it is
missing, HEIC files are simply skipped (reported, never crashing).
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image, ImageOps, UnidentifiedImageError

from .log import get_logger

log = get_logger()

# Enable HEIC/HEIF transparently if the optional plugin is present.
try:  # pragma: no cover - depends on optional dependency
    import pillow_heif  # type: ignore

    pillow_heif.register_heif_opener()
    HEIC_SUPPORTED = True
except Exception:  # noqa: BLE001
    HEIC_SUPPORTED = False

# Do not choke on very large images or truncated files mid-write.
Image.MAX_IMAGE_PIXELS = None  # we guard memory ourselves via downscaling


class ImageOpenError(Exception):
    """Raised only where callers explicitly want to handle load failures."""


def open_image(path: str | Path) -> Image.Image:
    """Open an image, applying EXIF orientation. Raises :class:`ImageOpenError`
    with a friendly message on any failure."""

    try:
        img = Image.open(path)
        img.load()  # force decode now so we catch truncation here, not later
        img = ImageOps.exif_transpose(img)
        return img
    except FileNotFoundError as exc:
        raise ImageOpenError("File no longer exists") from exc
    except PermissionError as exc:
        raise ImageOpenError("Permission denied") from exc
    except UnidentifiedImageError as exc:
        raise ImageOpenError("Not a readable image") from exc
    except OSError as exc:  # truncated files, unplugged USB, locked files
        raise ImageOpenError(f"Could not read image ({exc.__class__.__name__})") from exc
    except Exception as exc:  # noqa: BLE001 - last-resort guard
        raise ImageOpenError(f"Unexpected error: {exc}") from exc


def to_grayscale_array(img: Image.Image, max_side: int = 1024) -> np.ndarray:
    """Return a downscaled grayscale float32 array suitable for CV work.

    Downscaling keeps memory bounded regardless of the source resolution, which
    is what lets the engine sweep huge libraries without exhausting RAM.
    """

    gray = img.convert("L")
    w, h = gray.size
    longest = max(w, h)
    if longest > max_side:
        scale = max_side / float(longest)
        gray = gray.resize((max(1, int(w * scale)), max(1, int(h * scale))), Image.BILINEAR)
    return np.asarray(gray, dtype=np.float32)


def make_thumbnail(img: Image.Image, size: int = 320) -> Image.Image:
    """Return a square-bounded RGB thumbnail, never upscaling."""

    thumb = img.convert("RGB")
    thumb.thumbnail((size, size), Image.LANCZOS)
    return thumb
