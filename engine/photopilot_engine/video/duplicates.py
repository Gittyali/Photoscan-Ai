"""Exact-duplicate detection for videos, staged for performance.

Hashing every byte of every video would be far too slow on a large library, and
most files are trivially distinguishable by size. So we work in cheap-to-costly
stages and only ever fully hash files that survive the previous stage:

1. **Size** — group by exact byte size; unique sizes can't be duplicates.
2. **Partial hash** — hash only the head + tail of each same-size file (cheap,
   catches the vast majority of non-matches).
3. **Full SHA-256** — only within groups that still collide, confirm a true
   byte-for-byte match (reusing :func:`hashing.sha256_file`).

The grouping logic is separated from the hashing I/O so it can be unit-tested
with plain fixtures.
"""

from __future__ import annotations

import os

from ..hashing import sha256_file
from ..log import get_logger
from .models import VideoGroup, VideoInfo

log = get_logger()

_EDGE = 256 * 1024  # bytes hashed from head and tail for the partial signature


def partial_signature(path: str, size: int) -> str:
    """Cheap fingerprint: size + first and last chunk of the file."""

    import hashlib

    h = hashlib.sha1()
    h.update(str(size).encode())
    try:
        with open(path, "rb") as fh:
            head = fh.read(_EDGE)
            h.update(head)
            if size > _EDGE:
                fh.seek(max(0, size - _EDGE))
                h.update(fh.read(_EDGE))
    except OSError as exc:
        # Unreadable → make it unique so it never groups with anything.
        return f"err:{path}:{exc}"
    return h.hexdigest()


def _looks_like_copy(name: str) -> bool:
    low = name.lower()
    return any(tok in low for tok in ("copy", " (1)", "(1)", "-copy", "_copy", "duplicate"))


def _pick_keeper(videos: list[VideoInfo]) -> VideoInfo:
    """Among byte-identical files, prefer a protected one, then the most
    'original'-looking name, then the shortest path (stable)."""

    return sorted(
        videos,
        key=lambda v: (not v.is_protected, _looks_like_copy(v.name), len(v.name), v.path),
    )[0]


def _bucket(videos: list[VideoInfo], key) -> dict:
    out: dict = {}
    for v in videos:
        out.setdefault(key(v), []).append(v)
    return out


def find_duplicate_groups(videos: list[VideoInfo]) -> list[VideoGroup]:
    """Return duplicate groups and set ``content_hash`` on grouped videos."""

    groups: list[VideoGroup] = []
    counter = 0

    # Stage 1: by size (ignore zero-byte / errored files).
    by_size = _bucket(
        [v for v in videos if v.size_bytes > 0 and not v.error], lambda v: v.size_bytes
    )
    for size, same_size in by_size.items():
        if len(same_size) < 2:
            continue

        # Stage 2: partial signature.
        by_partial = _bucket(same_size, lambda v: partial_signature(v.path, size))
        for partial_key, candidates in by_partial.items():
            if len(candidates) < 2 or partial_key.startswith("err:"):
                continue

            # Stage 3: full content hash (reuse cached hash when present).
            for v in candidates:
                if not v.content_hash:
                    try:
                        v.content_hash = sha256_file(v.path)
                    except OSError as exc:
                        log.debug("Full hash failed for %s: %s", v.path, exc)
                        v.content_hash = f"err:{v.path}"
            by_full = _bucket(candidates, lambda v: v.content_hash)
            for full_key, members in by_full.items():
                if len(members) < 2 or full_key.startswith("err:"):
                    continue
                counter += 1
                keeper = _pick_keeper(members)
                recoverable = sum(m.size_bytes for m in members if m.path != keeper.path)
                groups.append(
                    VideoGroup(
                        id=f"vdup_{counter}",
                        kind="duplicate",
                        videos=sorted(members, key=lambda v: v.path),
                        keep_path=keeper.path,
                        recoverable_bytes=recoverable,
                    )
                )

    groups.sort(key=lambda g: g.recoverable_bytes, reverse=True)
    return groups


def exact_duplicate_paths(groups: list[VideoGroup]) -> set[str]:
    """Every path that belongs to some exact-duplicate group."""

    out: set[str] = set()
    for g in groups:
        for v in g.videos:
            out.add(v.path)
    return out
