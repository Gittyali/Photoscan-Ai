"""VideoScan: the local video-analysis half of the engine.

Mirrors the photo pipeline's philosophy — everything runs on the user's machine,
one bad file never crashes a scan, and results map 1:1 to DTOs on the Flutter
side. All heavy decoding is delegated to a bundled FFmpeg/FFprobe (located by
:mod:`video.ffmpeg`); when those binaries are missing the feature degrades
gracefully instead of taking the rest of the app down with it.
"""

from __future__ import annotations

__all__ = [
    "ffmpeg",
    "metadata",
    "frames",
    "analysis",
    "duplicates",
    "similarity",
    "cache",
    "models",
    "pipeline",
]
