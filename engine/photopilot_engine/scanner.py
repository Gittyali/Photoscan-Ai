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

# Video containers handled by VideoScan. FFmpeg can read far more than this, so
# the set is generous; anything FFmpeg can't decode is reported as an error item
# rather than crashing the scan.
VIDEO_EXTENSIONS = {
    ".mp4",
    ".mov",
    ".webm",
    ".avi",
    ".mkv",
    ".wmv",
    ".m4v",
    ".3gp",
    ".3g2",
    ".mpg",
    ".mpeg",
    ".m2ts",
    ".mts",
    ".ts",
    ".flv",
    ".ogv",
    ".vob",
    ".m2v",
    ".mxf",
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


def is_video(name: str) -> bool:
    return os.path.splitext(name)[1].lower() in VIDEO_EXTENSIONS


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


def _is_reparse_point(path: str) -> bool:
    """True for a Windows junction / symlink reparse point.

    ``os.walk`` can otherwise traverse directory junctions and loop forever
    (e.g. legacy ``Application Data`` junctions), making a scan appear frozen.
    """

    try:
        attrs = os.stat(path, follow_symlinks=False).st_file_attributes  # type: ignore[attr-defined]
        return bool(attrs & 0x400)  # FILE_ATTRIBUTE_REPARSE_POINT
    except (OSError, AttributeError):
        return False


def _entry_for(dirpath: str, filename: str) -> FileEntry | None:
    full = os.path.join(dirpath, filename)
    try:
        st = os.stat(full)
    except OSError:
        # File vanished, locked, or on an unplugged drive — skip it.
        return None
    return FileEntry(
        path=full,
        name=filename,
        size_bytes=st.st_size,
        modified=st.st_mtime,
        ext=os.path.splitext(filename)[1].lower(),
    )


def walk_videos(
    root: str | Path,
    include_subfolders: bool = False,
    on_scan=None,
) -> Iterator[FileEntry]:
    """Yield a :class:`FileEntry` for every supported video under ``root``.

    ``include_subfolders`` controls recursion: when ``False`` (the default) only
    the chosen folder itself is scanned — matching the UI's opt-in checkbox, so
    the app never silently sweeps an entire drive.

    ``on_scan(folders_scanned, videos_found)`` is called periodically **while
    walking** — even across long stretches of non-video files — so the UI shows
    live progress instead of a frozen "0". If it returns ``True`` the walk stops
    (used to make indexing cancellable before any video is found).
    """

    root = os.fspath(root)
    found = 0

    if not include_subfolders:
        seen = 0
        try:
            with os.scandir(root) as it:
                for entry in it:
                    seen += 1
                    try:
                        if not entry.is_file():
                            continue
                    except OSError:
                        continue
                    if is_video(entry.name):
                        fe = _entry_for(root, entry.name)
                        if fe is not None:
                            found += 1
                            yield fe
                    if on_scan and seen % 200 == 0 and on_scan(1, found):
                        return
        except OSError:
            return
        if on_scan:
            on_scan(1, found)
        return

    folders = 0
    for dirpath, dirnames, filenames in os.walk(root, onerror=lambda _e: None):
        folders += 1
        # Skip hidden/system folders quietly (e.g. $RECYCLE.BIN, .thumbnails) and
        # never descend into reparse points (junctions), which can loop forever.
        dirnames[:] = [
            d
            for d in dirnames
            if not d.startswith(".")
            and not d.startswith("$")
            and not _is_reparse_point(os.path.join(dirpath, d))
        ]
        for filename in filenames:
            if not is_video(filename):
                continue
            fe = _entry_for(dirpath, filename)
            if fe is not None:
                found += 1
                yield fe
        # Report progress once per directory and allow cancellation between them.
        if on_scan and on_scan(folders, found):
            return
