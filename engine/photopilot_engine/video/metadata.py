"""Read video metadata via FFprobe, with an FFmpeg fallback.

The heavy lifting is split into **pure parsers** (``parse_ffprobe_json`` and
``parse_ffmpeg_stderr``) that turn tool output into a :class:`VideoMeta`. Those
are unit-tested without any binary. :func:`probe` is the thin I/O wrapper that
picks the best available tool at runtime:

* **FFprobe** (preferred) — clean JSON, exact fields.
* **FFmpeg ``-i``** (fallback) — parse the info it prints to stderr, so the app
  still gets duration/resolution/codecs when only FFmpeg is bundled.
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass

from . import ffmpeg


@dataclass
class VideoMeta:
    duration: float = 0.0
    width: int = 0
    height: int = 0
    container: str = ""
    video_codec: str = ""
    audio_codec: str = ""
    bitrate: int = 0
    fps: float = 0.0
    has_audio: bool = False

    @property
    def ok(self) -> bool:
        # A video we could actually make sense of has real dimensions or duration.
        return (self.width > 0 and self.height > 0) or self.duration > 0


def _to_float(value, default: float = 0.0) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def _to_int(value, default: int = 0) -> int:
    try:
        return int(float(value))
    except (TypeError, ValueError):
        return default


def _parse_fraction(value) -> float:
    """FFprobe frame rates look like ``"30000/1001"``. Return frames per second."""

    if not value or value in ("0/0", "N/A"):
        return 0.0
    if isinstance(value, (int, float)):
        return float(value)
    if "/" in str(value):
        num, _, den = str(value).partition("/")
        n, d = _to_float(num), _to_float(den)
        return round(n / d, 3) if d else 0.0
    return _to_float(value)


def parse_ffprobe_json(data: dict) -> VideoMeta:
    """Turn ``ffprobe -show_format -show_streams -of json`` output into VideoMeta."""

    fmt = data.get("format", {}) or {}
    streams = data.get("streams", []) or []

    meta = VideoMeta()
    meta.container = (fmt.get("format_name") or "").split(",")[0] if fmt.get("format_name") else ""
    meta.container = fmt.get("format_name", "") or meta.container
    meta.duration = _to_float(fmt.get("duration"))
    meta.bitrate = _to_int(fmt.get("bit_rate"))

    video_stream = next((s for s in streams if s.get("codec_type") == "video"), None)
    audio_stream = next((s for s in streams if s.get("codec_type") == "audio"), None)

    if video_stream is not None:
        meta.width = _to_int(video_stream.get("width"))
        meta.height = _to_int(video_stream.get("height"))
        meta.video_codec = video_stream.get("codec_name", "") or ""
        # Prefer avg_frame_rate; fall back to r_frame_rate.
        meta.fps = _parse_fraction(video_stream.get("avg_frame_rate")) or _parse_fraction(
            video_stream.get("r_frame_rate")
        )
        if not meta.duration:
            meta.duration = _to_float(video_stream.get("duration"))
    if audio_stream is not None:
        meta.has_audio = True
        meta.audio_codec = audio_stream.get("codec_name", "") or ""

    return meta


_DUR_RE = re.compile(r"Duration:\s*(\d+):(\d\d):(\d\d(?:\.\d+)?)")
_BITRATE_RE = re.compile(r"bitrate:\s*(\d+)\s*kb/s")
_CONTAINER_RE = re.compile(r"Input #\d+,\s*([a-zA-Z0-9_]+)")
_CODEC_RE = re.compile(r"Video:\s*([a-zA-Z0-9_]+)")
# Resolution token like "640x480". Require ≥2 digits on each side so the codec
# tag "0x31637661" (a fourcc printed as hex) can never be mistaken for a size.
_RES_RE = re.compile(r"(?<![\dxX])(\d{2,5})x(\d{2,5})(?![\dxX])")
_FPS_RE = re.compile(r"(\d+(?:\.\d+)?)\s*fps")
_AUDIO_RE = re.compile(r"Audio:\s*([a-zA-Z0-9_]+)")


def parse_ffmpeg_stderr(text: str) -> VideoMeta:
    """Best-effort parse of the human-readable info FFmpeg prints to stderr."""

    meta = VideoMeta()
    m = _DUR_RE.search(text)
    if m:
        h, mm, ss = int(m.group(1)), int(m.group(2)), float(m.group(3))
        meta.duration = h * 3600 + mm * 60 + ss
    m = _BITRATE_RE.search(text)
    if m:
        meta.bitrate = int(m.group(1)) * 1000
    m = _CONTAINER_RE.search(text)
    if m:
        meta.container = m.group(1)
    # Take the first Video: line (there can be attached-pic streams too).
    for line in text.splitlines():
        if "Video:" in line and meta.width == 0:
            cm = _CODEC_RE.search(line)
            if cm:
                meta.video_codec = cm.group(1)
            rm = _RES_RE.search(line)
            if rm:
                meta.width = int(rm.group(1))
                meta.height = int(rm.group(2))
            fm = _FPS_RE.search(line)
            if fm:
                meta.fps = float(fm.group(1))
        elif "Audio:" in line and not meta.has_audio:
            am = _AUDIO_RE.search(line)
            if am:
                meta.has_audio = True
                meta.audio_codec = am.group(1)
    return meta


def probe(path: str) -> VideoMeta:
    """Read metadata for one file. Raises :class:`ffmpeg.FFmpegError` if neither
    tool can read it at all; returns a best-effort VideoMeta otherwise."""

    if ffmpeg.has_ffprobe():
        proc = ffmpeg.run_ffprobe(
            [
                "-v", "error",
                "-show_format",
                "-show_streams",
                "-of", "json",
                path,
            ]
        )
        if proc.returncode == 0 and proc.stdout:
            try:
                data = json.loads(proc.stdout.decode("utf-8", "replace"))
                meta = parse_ffprobe_json(data)
                if meta.ok:
                    return meta
            except (json.JSONDecodeError, ValueError):
                pass
        # fall through to ffmpeg fallback

    # FFmpeg fallback: it exits non-zero for ``-i`` with no output, that's fine —
    # we only want what it printed to stderr.
    proc = ffmpeg.run_ffmpeg(["-hide_banner", "-i", path])
    text = proc.stderr.decode("utf-8", "replace")
    meta = parse_ffmpeg_stderr(text)
    if not meta.ok:
        raise ffmpeg.FFmpegError("Could not read video metadata")
    return meta
