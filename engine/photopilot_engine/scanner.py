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
    folders = 0
    items = 0
    since_emit = 0

    def tick() -> bool:
        """Report progress and check for cancellation."""
        return bool(on_scan and on_scan(folders, found, items))

    # Iterative DFS over os.scandir. Crucially we read each file's size/mtime from
    # the DirEntry returned by the directory scan (``entry.stat()``), which on
    # Windows reuses the metadata already delivered by the enumeration — no extra
    # per-file syscall. The old per-file ``os.stat`` is what made a big or
    # cloud-synced folder crawl (or stall on a single "online-only" file).
    stack = [root]
    while stack:
        current = stack.pop()
        folders += 1
        # Emit as soon as we open each folder, so the UI shows movement even
        # while a single huge directory is still being enumerated.
        if tick():
            return
        try:
            it = os.scandir(current)
        except OSError:
            continue
        with it:
            for entry in it:
                items += 1
                since_emit += 1
                # Directory? Recurse only when asked, skipping hidden/system and
                # reparse points (junctions) so we never loop or descend surprises.
                try:
                    is_dir = entry.is_dir(follow_symlinks=False)
                except OSError:
                    is_dir = False
                if is_dir:
                    if include_subfolders and not (
                        entry.name.startswith(".") or entry.name.startswith("$")
                    ):
                        try:
                            attrs = entry.stat(follow_symlinks=False).st_file_attributes  # type: ignore[attr-defined]
                            is_reparse = bool(attrs & 0x400)
                        except (OSError, AttributeError):
                            is_reparse = False
                        if not is_reparse:
                            stack.append(entry.path)
                elif is_video(entry.name):
                    try:
                        st = entry.stat(follow_symlinks=False)
                        found += 1
                        yield FileEntry(
                            path=entry.path,
                            name=entry.name,
                            size_bytes=st.st_size,
                            modified=st.st_mtime,
                            ext=os.path.splitext(entry.name)[1].lower(),
                        )
                    except OSError:
                        pass
                # Frequent, item-level progress so a slow/huge folder never looks
                # frozen (and stays cancellable throughout).
                if since_emit >= 25:
                    since_emit = 0
                    if tick():
                        return
        if tick():
            return
