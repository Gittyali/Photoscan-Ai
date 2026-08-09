"""Engine-side persistent state: the protected-photo set and scan options.

Stored as plain JSON inside the app data directory supplied by the front-end at
init time. Kept tiny and human-readable on purpose — nothing here is secret, and
a user should be able to inspect it.
"""

from __future__ import annotations

import json
import threading
from dataclasses import dataclass
from pathlib import Path

from .blur import DEFAULT_THRESHOLD as BLUR_DEFAULT
from .similarity import DEFAULT_THRESHOLD as SIMILAR_DEFAULT

# Map the three user-facing sensitivity levels to concrete thresholds. The user
# only ever picks Low / Medium / High.
BLUR_SENSITIVITY = {"low": 60.0, "medium": BLUR_DEFAULT, "high": 160.0}
SIMILAR_SENSITIVITY = {"low": 6, "medium": SIMILAR_DEFAULT, "high": 14}


@dataclass
class ScanOptions:
    blur_sensitivity: str = "medium"
    similar_sensitivity: str = "medium"
    detect_duplicates: bool = True
    detect_blurry: bool = True
    detect_similar: bool = True

    @property
    def blur_threshold(self) -> float:
        return BLUR_SENSITIVITY.get(self.blur_sensitivity, BLUR_DEFAULT)

    @property
    def similar_threshold(self) -> int:
        return SIMILAR_SENSITIVITY.get(self.similar_sensitivity, SIMILAR_DEFAULT)

    @classmethod
    def from_dict(cls, data: dict | None) -> "ScanOptions":
        data = data or {}
        return cls(
            blur_sensitivity=data.get("blurSensitivity", "medium"),
            similar_sensitivity=data.get("similarSensitivity", "medium"),
            detect_duplicates=data.get("detectDuplicates", True),
            detect_blurry=data.get("detectBlurry", True),
            detect_similar=data.get("detectSimilar", True),
        )


# VideoScan sensitivity maps. Blur uses a multiplier on the default thresholds
# (higher = flags more videos as blurry); similarity uses an average-Hamming
# threshold (higher = groups more loosely).
VIDEO_BLUR_SENSITIVITY = {"low": 0.7, "medium": 1.0, "high": 1.4}
VIDEO_SIMILAR_SENSITIVITY = {"low": 8.0, "medium": 12.0, "high": 18.0}


@dataclass
class VideoScanOptions:
    """Options for a VideoScan, sent by the UI (camelCase on the wire)."""

    include_subfolders: bool = False
    blur_sensitivity: str = "medium"
    similar_sensitivity: str = "medium"
    detect_duplicates: bool = True
    detect_similar: bool = True
    detect_blurry: bool = True

    @property
    def blur_factor(self) -> float:
        return VIDEO_BLUR_SENSITIVITY.get(self.blur_sensitivity, 1.0)

    @property
    def similar_threshold(self) -> float:
        return VIDEO_SIMILAR_SENSITIVITY.get(self.similar_sensitivity, 12.0)

    @classmethod
    def from_dict(cls, data: dict | None) -> "VideoScanOptions":
        data = data or {}
        return cls(
            include_subfolders=bool(data.get("includeSubfolders", False)),
            blur_sensitivity=data.get("blurSensitivity", "medium"),
            similar_sensitivity=data.get("similarSensitivity", "medium"),
            detect_duplicates=data.get("detectDuplicates", True),
            detect_similar=data.get("detectSimilar", True),
            detect_blurry=data.get("detectBlurry", True),
        )


class ProtectedStore:
    """Thread-safe persistent set of protected file paths."""

    def __init__(self, data_dir: Path) -> None:
        self._path = Path(data_dir) / "protected.json"
        self._lock = threading.Lock()
        self._paths: set[str] = set()
        self._load()

    def _load(self) -> None:
        try:
            if self._path.exists():
                self._paths = set(json.loads(self._path.read_text(encoding="utf-8")))
        except Exception:  # noqa: BLE001 - corrupt file shouldn't block the app
            self._paths = set()

    def _save(self) -> None:
        try:
            self._path.parent.mkdir(parents=True, exist_ok=True)
            self._path.write_text(json.dumps(sorted(self._paths)), encoding="utf-8")
        except Exception:  # noqa: BLE001
            pass

    def is_protected(self, path: str) -> bool:
        with self._lock:
            return path in self._paths

    def all(self) -> list[str]:
        with self._lock:
            return sorted(self._paths)

    def set_protected(self, path: str, protected: bool) -> None:
        with self._lock:
            if protected:
                self._paths.add(path)
            else:
                self._paths.discard(path)
            self._save()

    def snapshot(self) -> set[str]:
        with self._lock:
            return set(self._paths)
