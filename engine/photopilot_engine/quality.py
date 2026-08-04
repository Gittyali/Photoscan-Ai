"""Pick the "best" photo out of a group.

Used both for exact duplicates (choose which copy to keep) and similar clusters
(recommend one to keep). The score favours, in order of weight:

* higher resolution (more pixels),
* sharper image (higher variance-of-Laplacian),
* larger file size (a proxy for less re-compression),
* and, as a gentle tie-breaker, an earlier modification time (originals tend to
  predate their forwarded copies).

Protected photos always win, so the engine never recommends deleting something
the user explicitly asked to keep.
"""

from __future__ import annotations

import math

from .models import PhotoInfo


def quality_score(p: PhotoInfo) -> float:
    megapixels = (p.width * p.height) / 1_000_000.0 if p.width and p.height else 0.0
    # Log-compress so a 48 MP phone shot doesn't utterly dominate sharpness.
    resolution_term = math.log1p(megapixels) * 10.0
    sharpness_term = math.log1p(max(p.sharpness, 0.0))
    size_term = math.log1p(p.size_bytes) * 0.5
    return resolution_term + sharpness_term + size_term


def pick_best(photos: list[PhotoInfo]) -> PhotoInfo:
    """Return the recommended keeper. Never returns a photo flagged with an
    error, unless every photo in the group has one."""

    protected = [p for p in photos if p.is_protected]
    candidates = protected or photos

    healthy = [p for p in candidates if not p.error]
    pool = healthy or candidates

    def sort_key(p: PhotoInfo) -> tuple:
        return (quality_score(p), -p.modified, p.path)

    return max(pool, key=sort_key)
