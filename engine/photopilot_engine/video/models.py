"""Serializable video data structures.

These mirror the Dart DTOs in ``app/lib/engine/video_models.dart``. Every class
exposes ``to_dict`` (camelCase keys) so results travel over the same JSON-lines
protocol the photo pipeline already uses.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any


@dataclass
class VideoInfo:
    """Everything the UI needs to show and reason about a single video.

    Technical signals (``blur_score``, ``content_hash``, ``signature``) are kept
    for grouping/sorting but surfaced to the user only as plain language.
    """

    path: str
    name: str
    size_bytes: int
    modified: float = 0.0
    # Container / stream metadata (from ffprobe).
    duration: float = 0.0            # seconds
    width: int = 0
    height: int = 0
    container: str = ""              # e.g. "mp4", "matroska,webm"
    video_codec: str = ""
    audio_codec: str = ""
    bitrate: int = 0                 # bits/sec, 0 = unknown
    fps: float = 0.0
    has_audio: bool = False
    # Generated previews (cached file paths).
    poster_path: str | None = None
    filmstrip_path: str | None = None
    frame_count: int = 0             # frames in the filmstrip sprite (for scrubbing)
    # Analysis outputs.
    blur_score: float = 0.0          # higher = sharper (variance-of-Laplacian, aggregated)
    blur_class: str = "ok"           # ok | possibly_blurry | blurry | very_blurry
    content_hash: str = ""           # full SHA-256 of file bytes (exact duplicates)
    signature: list[int] = field(default_factory=list)  # per-frame dHash (similarity)
    is_protected: bool = False
    error: str | None = None

    def to_dict(self) -> dict[str, Any]:
        return {
            "path": self.path,
            "name": self.name,
            "sizeBytes": self.size_bytes,
            "modified": self.modified,
            "duration": self.duration,
            "width": self.width,
            "height": self.height,
            "container": self.container,
            "videoCodec": self.video_codec,
            "audioCodec": self.audio_codec,
            "bitrate": self.bitrate,
            "fps": self.fps,
            "hasAudio": self.has_audio,
            "posterPath": self.poster_path,
            "filmstripPath": self.filmstrip_path,
            "frameCount": self.frame_count,
            "blurScore": self.blur_score,
            "blurClass": self.blur_class,
            "isProtected": self.is_protected,
            "error": self.error,
        }


@dataclass
class VideoGroup:
    """A duplicate or similar cluster. ``keep_path`` is the recommended keeper;
    ``reasons`` explains *why* in plain language (similar groups only)."""

    id: str
    kind: str  # "duplicate" | "similar"
    videos: list[VideoInfo]
    keep_path: str
    recoverable_bytes: int
    reasons: list[str] = field(default_factory=list)

    def to_dict(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "kind": self.kind,
            "videos": [v.to_dict() for v in self.videos],
            "keepPath": self.keep_path,
            "recoverableBytes": self.recoverable_bytes,
            "reasons": self.reasons,
        }


@dataclass
class VideoScanResult:
    """The complete outcome of a video scan, ready for the dashboard.

    The flat ``videos`` list lets the UI build the All / Short / Duration / Large
    views by cheap client-side filtering (no re-scan); the groups drive the
    Duplicates / Similar / Blurry tabs.
    """

    root: str
    total_videos: int
    total_bytes: int
    videos: list[VideoInfo] = field(default_factory=list)
    duplicate_groups: list[VideoGroup] = field(default_factory=list)
    similar_groups: list[VideoGroup] = field(default_factory=list)
    blurry_videos: list[VideoInfo] = field(default_factory=list)
    error_files: int = 0

    @property
    def duplicate_recoverable_bytes(self) -> int:
        return sum(g.recoverable_bytes for g in self.duplicate_groups)

    def to_dict(self) -> dict[str, Any]:
        return {
            "root": self.root,
            "totalVideos": self.total_videos,
            "totalBytes": self.total_bytes,
            "videos": [v.to_dict() for v in self.videos],
            "duplicateGroups": [g.to_dict() for g in self.duplicate_groups],
            "similarGroups": [g.to_dict() for g in self.similar_groups],
            "blurryVideos": [v.to_dict() for v in self.blurry_videos],
            "errorFiles": self.error_files,
            # Convenience roll-ups for the dashboard.
            "duplicateCount": sum(max(0, len(g.videos) - 1) for g in self.duplicate_groups),
            "similarGroupCount": len(self.similar_groups),
            "blurryCount": len(self.blurry_videos),
            "recoverableBytes": self.duplicate_recoverable_bytes,
        }
