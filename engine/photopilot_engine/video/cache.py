"""Persistent analysis cache for VideoScan.

Metadata, hashes, blur scores, signatures and generated preview paths are
expensive to compute, so we store them keyed by ``(path, size, mtime)``. If a
file is unchanged since we last saw it, a rescan reuses everything instead of
re-decoding — the difference between a slow first scan and an instant second
one. If the file changed (size or mtime differs) the cache misses and it is
re-analysed automatically.

Backed by SQLite (standard library, no extra dependency). Generated frames live
as JPEGs alongside the DB under ``video_cache/frames``.
"""

from __future__ import annotations

import hashlib
import json
import sqlite3
import threading
from pathlib import Path

from ..log import get_logger

log = get_logger()


class VideoCache:
    def __init__(self, data_dir: Path) -> None:
        self._root = Path(data_dir) / "video_cache"
        self._frames_dir = self._root / "frames"
        self._frames_dir.mkdir(parents=True, exist_ok=True)
        self._db_path = self._root / "cache.db"
        self._lock = threading.Lock()
        self._conn = sqlite3.connect(str(self._db_path), check_same_thread=False)
        self._conn.execute(
            """
            CREATE TABLE IF NOT EXISTS analysis (
                path  TEXT PRIMARY KEY,
                size  INTEGER NOT NULL,
                mtime REAL NOT NULL,
                data  TEXT NOT NULL
            )
            """
        )
        self._conn.commit()

    @property
    def frames_dir(self) -> Path:
        return self._frames_dir

    def _key(self, path: str, size: int, mtime: float) -> str:
        raw = f"{path}|{size}|{mtime:.0f}".encode("utf-8")
        return hashlib.sha1(raw).hexdigest()

    def frame_paths(self, path: str, size: int, mtime: float) -> tuple[str, str]:
        """Deterministic (poster, filmstrip) output paths for a given file."""

        key = self._key(path, size, mtime)
        return (
            str(self._frames_dir / f"{key}_poster.jpg"),
            str(self._frames_dir / f"{key}_strip.jpg"),
        )

    def get(self, path: str, size: int, mtime: float) -> dict | None:
        """Return cached analysis dict if the file is unchanged, else None.

        Also verifies the cached preview files still exist — if the cache dir was
        cleared out from under us, we treat it as a miss and regenerate.
        """

        with self._lock:
            row = self._conn.execute(
                "SELECT size, mtime, data FROM analysis WHERE path = ?", (path,)
            ).fetchone()
        if row is None:
            return None
        size_c, mtime_c, data = row
        if int(size_c) != int(size) or abs(float(mtime_c) - float(mtime)) > 1.0:
            return None
        try:
            payload = json.loads(data)
        except json.JSONDecodeError:
            return None
        for key in ("posterPath", "filmstripPath"):
            p = payload.get(key)
            if p and not Path(p).exists():
                return None
        return payload

    def put(self, path: str, size: int, mtime: float, data: dict) -> None:
        with self._lock:
            self._conn.execute(
                "INSERT OR REPLACE INTO analysis (path, size, mtime, data) VALUES (?, ?, ?, ?)",
                (path, int(size), float(mtime), json.dumps(data)),
            )
            self._conn.commit()

    def clear(self) -> int:
        """Wipe all cached rows and generated frames. Returns rows removed."""

        with self._lock:
            count = self._conn.execute("SELECT COUNT(*) FROM analysis").fetchone()[0]
            self._conn.execute("DELETE FROM analysis")
            self._conn.commit()
        for f in self._frames_dir.glob("*.jpg"):
            try:
                f.unlink()
            except OSError:
                pass
        return int(count)

    def close(self) -> None:
        with self._lock:
            try:
                self._conn.close()
            except Exception:  # noqa: BLE001
                pass
