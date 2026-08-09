"""Frame sampling and preview generation.

We decode a *bounded* number of frames per video using FFmpeg **fast seek**
(``-ss`` before ``-i``), so cost stays roughly constant no matter how long the
video is — a 3-hour film samples as cheaply as a 10-second clip. Those same
frames feed three things at once, so we only decode once per video:

* a **poster** (the sharpest sampled frame) for the grid card,
* a **filmstrip sprite** (frames tiled left→right) for cursor scrubbing,
* the grayscale arrays used by blur/similarity analysis.

Timestamps avoid the very start/end (intros, fade-to-black) so previews and blur
scores reflect the real content.
"""

from __future__ import annotations

import os
import tempfile

from PIL import Image

from ..imageio import make_thumbnail
from ..log import get_logger
from . import ffmpeg

log = get_logger()

TILE_WIDTH = 300  # px per filmstrip frame / poster width


def frame_count_for(duration: float, max_frames: int = 12) -> int:
    """How many frames to sample for a clip of the given length.

    Each frame is one FFmpeg fast-seek invocation, and process spawns are the
    dominant cost on Windows (antivirus scans every launch), so we keep the
    count modest — enough for a useful scrub filmstrip and a robust blur score.
    """

    if duration <= 0:
        return 1
    if duration < 2:
        return 4
    if duration < 10:
        return 6
    if duration < 60:
        return 9
    return max_frames


def sample_timestamps(duration: float, count: int) -> list[float]:
    """Evenly spaced sample points within the middle 90% of the video."""

    if count <= 0:
        return []
    if duration <= 0:
        return [0.0] * count
    lo, hi = 0.05 * duration, 0.95 * duration
    if count == 1:
        return [duration * 0.5]
    step = (hi - lo) / (count - 1)
    return [round(lo + i * step, 3) for i in range(count)]


def extract_frame(path: str, timestamp: float, width: int = TILE_WIDTH) -> Image.Image | None:
    """Decode a single frame near ``timestamp``. Returns an RGB image or None.

    Uses fast input seek and scales to ``width`` (even height) so downstream work
    is cheap and resolution-independent. A failure here is never fatal — the
    caller just gets one fewer frame.
    """

    tmp_fd, tmp_path = tempfile.mkstemp(suffix=".jpg")
    os.close(tmp_fd)
    try:
        args = [
            "-hide_banner",
            "-loglevel", "error",
            "-ss", f"{max(0.0, timestamp):.3f}",
            "-i", path,
            "-frames:v", "1",
            "-vf", f"scale={width}:-2:flags=bilinear",
            "-q:v", "4",
            "-y", tmp_path,
        ]
        proc = ffmpeg.run_ffmpeg(args, timeout=30.0)
        if proc.returncode != 0 or not os.path.exists(tmp_path) or os.path.getsize(tmp_path) == 0:
            return None
        with Image.open(tmp_path) as img:
            img.load()
            return img.convert("RGB")
    except ffmpeg.FFmpegError:
        return None
    except Exception as exc:  # noqa: BLE001 - one bad frame must not stop a scan
        log.debug("Frame extract failed for %s @ %.2fs: %s", path, timestamp, exc)
        return None
    finally:
        try:
            os.remove(tmp_path)
        except OSError:
            pass


def extract_frames(path: str, timestamps: list[float], width: int = TILE_WIDTH) -> list[Image.Image]:
    """Decode all requested frames, silently dropping any that fail."""

    out: list[Image.Image] = []
    for t in timestamps:
        frame = extract_frame(path, t, width=width)
        if frame is not None:
            out.append(frame)
    return out


def build_filmstrip(frames: list[Image.Image], out_path: str, tile_width: int = TILE_WIDTH) -> tuple[str, int] | None:
    """Tile frames horizontally into one sprite for cursor-scrub previews.

    Every tile is normalised to the same size so the UI can map a cursor X
    fraction straight to a tile index. Returns ``(path, frame_count)`` or None.
    """

    if not frames:
        return None
    # Normalise tile height to the first frame's aspect at tile_width.
    first = frames[0]
    ratio = first.height / first.width if first.width else 9 / 16
    tile_h = max(1, int(round(tile_width * ratio)))
    tiles = []
    for f in frames:
        tile = f.resize((tile_width, tile_h), Image.BILINEAR)
        tiles.append(tile)
    sprite = Image.new("RGB", (tile_width * len(tiles), tile_h), (0, 0, 0))
    for i, tile in enumerate(tiles):
        sprite.paste(tile, (i * tile_width, 0))
    try:
        sprite.save(out_path, format="JPEG", quality=78, optimize=True)
    except Exception as exc:  # noqa: BLE001
        log.debug("Filmstrip save failed for %s: %s", out_path, exc)
        return None
    return out_path, len(tiles)


def save_poster(frame: Image.Image, out_path: str, size: int = 480) -> str | None:
    """Save one frame as the grid poster (square-bounded, like photo thumbnails)."""

    try:
        thumb = make_thumbnail(frame, size)
        thumb.save(out_path, format="JPEG", quality=82, optimize=True)
        return out_path
    except Exception as exc:  # noqa: BLE001
        log.debug("Poster save failed for %s: %s", out_path, exc)
        return None
