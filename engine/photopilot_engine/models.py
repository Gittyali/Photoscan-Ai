"""Serializable data structures shared across the engine.

These map 1:1 to the models on the Flutter side (see lib/data/models). Every
class exposes ``to_dict`` so results can be emitted over the JSON protocol.
"""

from __future__ import annotations

from dataclasses import dataclass, field, asdict
from enum import Enum
from typing import Any


class DeleteMode(str, Enum):
    """Where deleted files go. Never permanent unless explicitly requested."""

    RECYCLE_BIN = "recycle_bin"
    RECOVERY_BIN = "recovery_bin"
    PERMANENT = "permanent"


@dataclass
class PhotoInfo:
    """Everything the UI needs to display and reason about a single photo.

    Deliberately free of technical jargon in its *labels* — the UI turns these
    numbers into plain language ("Looks blurry", "Recommended to keep").
    """

    path: str
    name: str
    size_bytes: int
    width: int = 0
    height: int = 0
    modified: float = 0.0
    # Internal signals (never surfaced raw to the user):
    sha256: str = ""
    phash: int = 0
    sharpness: float = 0.0  # variance-of-Laplacian; higher = sharper
    is_blurry: bool = False
    is_protected: bool = False
    error: str | None = None

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


@dataclass
class DuplicateGroup:
    """A set of byte-for-byte identical files. ``keep_path`` is the copy the
    engine recommends keeping; everything else is safe to remove."""

    id: str
    photos: list[PhotoInfo]
    keep_path: str
    recoverable_bytes: int

    def to_dict(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "photos": [p.to_dict() for p in self.photos],
            "keepPath": self.keep_path,
            "recoverableBytes": self.recoverable_bytes,
        }


@dataclass
class SimilarGroup:
    """A cluster of visually similar (but not identical) photos: burst shots,
    re-compressed messenger copies, slight edits. Never auto-deleted."""

    id: str
    photos: list[PhotoInfo]
    best_path: str
    recoverable_bytes: int

    def to_dict(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "photos": [p.to_dict() for p in self.photos],
            "bestPath": self.best_path,
            "recoverableBytes": self.recoverable_bytes,
        }


@dataclass
class ScanResult:
    """The complete outcome of a scan, ready for the dashboard."""

    root: str
    total_photos: int
    total_bytes: int
    scanned_bytes: int
    skipped_files: int
    error_files: int
    duplicate_groups: list[DuplicateGroup] = field(default_factory=list)
    similar_groups: list[SimilarGroup] = field(default_factory=list)
    blurry_photos: list[PhotoInfo] = field(default_factory=list)

    @property
    def duplicate_recoverable_bytes(self) -> int:
        return sum(g.recoverable_bytes for g in self.duplicate_groups)

    @property
    def similar_recoverable_bytes(self) -> int:
        return sum(g.recoverable_bytes for g in self.similar_groups)

    def to_dict(self) -> dict[str, Any]:
        return {
            "root": self.root,
            "totalPhotos": self.total_photos,
            "totalBytes": self.total_bytes,
            "duplicateGroups": [g.to_dict() for g in self.duplicate_groups],
            "similarGroups": [g.to_dict() for g in self.similar_groups],
            "blurryPhotos": [p.to_dict() for p in self.blurry_photos],
            "skippedFiles": self.skipped_files,
            "errorFiles": self.error_files,
            # Convenience roll-ups for the dashboard:
            "duplicateCount": sum(len(g.photos) - 1 for g in self.duplicate_groups),
            "similarGroupCount": len(self.similar_groups),
            "blurryCount": len(self.blurry_photos),
            "recoverableBytes": self.duplicate_recoverable_bytes,
        }


@dataclass
class RecoveryItem:
    """One deleted file that can be restored."""

    id: str
    original_path: str
    stored_path: str | None  # None when it went to the OS Recycle Bin
    mode: str
    size_bytes: int
    deleted_at: float
    batch_id: str

    def to_dict(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "originalPath": self.original_path,
            "storedPath": self.stored_path,
            "mode": self.mode,
            "sizeBytes": self.size_bytes,
            "deletedAt": self.deleted_at,
            "batchId": self.batch_id,
        }
