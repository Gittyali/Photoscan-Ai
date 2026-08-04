"""Recursive folder walking with format filtering.

Walks a root folder and all subfolders, yielding only supported image files and
silently ignoring everything else (documents, videos, system files). Unreadable
directories (permission denied, USB removed mid-walk) are skipped, never fatal.
"""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path
from typing import Iterator

# Extensions we handle. HEIC/HEIF is included but only decodes when pillow-heif
# is installed; otherwise those files are reported as skipped, not crashed.
SUPPORTED_EXTENSIONS = {
    ".jpg",
    ".jpeg",
    ".png",
    ".webp",
    ".bmp",
    ".heic",
    ".heif",
}


@dataclass
class FileEntry:
    path: str
    name: str
    size_bytes: int
    modified: float
    ext: str


def is_supported(name: str) -> bool:
    return os.path.splitext(name)[1].lower() in SUPPORTED_EXTENSIONS


def walk_images(root: str | Path) -> Iterator[FileEntry]:
    """Yield a :class:`FileEntry` for every supported image under ``root``."""

    root = os.fspath(root)
    for dirpath, dirnames, filenames in os.walk(root, onerror=lambda _e: None):
        # Skip hidden/system folders quietly (e.g. $RECYCLE.BIN, .thumbnails).
        dirnames[:] = [d for d in dirnames if not d.startswith(".") and not d.startswith("$")]
        for filename in filenames:
            if not is_supported(filename):
                continue
            full = os.path.join(dirpath, filename)
            try:
                st = os.stat(full)
            except OSError:
                # File vanished, locked, or on an unplugged drive — skip it.
                continue
            yield FileEntry(
                path=full,
                name=filename,
                size_bytes=st.st_size,
                modified=st.st_mtime,
                ext=os.path.splitext(filename)[1].lower(),
            )


def count_images(root: str | Path) -> int:
    """Fast pre-pass so the UI can show a real total before processing starts."""

    total = 0
    for _ in walk_images(root):
        total += 1
    return total
