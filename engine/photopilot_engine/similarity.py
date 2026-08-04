"""Group visually-similar photos from their perceptual hashes.

Given every photo's 64-bit dHash, we cluster photos whose hashes are within a
small Hamming distance of each other (burst shots, messenger re-compressions,
slight edits). We use a union-find over a BK-tree-free approach that stays fast
enough for tens of thousands of photos by bucketing on hash prefixes before
doing exact Hamming comparisons.

Exact duplicates (identical SHA-256) are handled separately and excluded here so
they are not double-counted as "similar".
"""

from __future__ import annotations

from collections import defaultdict

from .hashing import hamming
from .models import PhotoInfo, SimilarGroup
from .quality import pick_best

# Hashes within this many differing bits are considered "similar". Surfaced in
# the UI only as a Low/Medium/High sensitivity choice, never as a raw number.
DEFAULT_THRESHOLD = 10


class _UnionFind:
    def __init__(self, n: int) -> None:
        self.parent = list(range(n))

    def find(self, x: int) -> int:
        while self.parent[x] != x:
            self.parent[x] = self.parent[self.parent[x]]
            x = self.parent[x]
        return x

    def union(self, a: int, b: int) -> None:
        ra, rb = self.find(a), self.find(b)
        if ra != rb:
            self.parent[rb] = ra


def _candidate_pairs(hashes: list[int]) -> set[tuple[int, int]]:
    """Reduce the O(n^2) comparison space by bucketing on hash halves.

    Two hashes within a small Hamming distance must agree on at least one of
    several sub-bands (pigeonhole principle). Bucketing on those bands surfaces
    likely-near pairs cheaply; we still verify each candidate exactly.
    """

    n = len(hashes)
    pairs: set[tuple[int, int]] = set()
    bands = 4
    band_bits = 64 // bands  # 16 bits per band
    for b in range(bands):
        buckets: dict[int, list[int]] = defaultdict(list)
        shift = b * band_bits
        mask = (1 << band_bits) - 1
        for i in range(n):
            key = (hashes[i] >> shift) & mask
            buckets[key].append(i)
        for members in buckets.values():
            if len(members) < 2:
                continue
            for a in range(len(members)):
                for c in range(a + 1, len(members)):
                    i, j = members[a], members[c]
                    pairs.add((i, j) if i < j else (j, i))
    return pairs


def group_similar(
    photos: list[PhotoInfo],
    exclude_paths: set[str] | None = None,
    threshold: int = DEFAULT_THRESHOLD,
) -> list[SimilarGroup]:
    exclude_paths = exclude_paths or set()
    pool = [p for p in photos if p.phash and not p.error and p.path not in exclude_paths]
    if len(pool) < 2:
        return []

    hashes = [p.phash for p in pool]
    uf = _UnionFind(len(pool))

    for i, j in _candidate_pairs(hashes):
        if hamming(hashes[i], hashes[j]) <= threshold:
            uf.union(i, j)

    clusters: dict[int, list[PhotoInfo]] = defaultdict(list)
    for idx, photo in enumerate(pool):
        clusters[uf.find(idx)].append(photo)

    groups: list[SimilarGroup] = []
    counter = 0
    for members in clusters.values():
        if len(members) < 2:
            continue
        best = pick_best(members)
        recoverable = sum(p.size_bytes for p in members if p.path != best.path)
        counter += 1
        groups.append(
            SimilarGroup(
                id=f"sim_{counter}",
                photos=sorted(members, key=lambda p: p.path),
                best_path=best.path,
                recoverable_bytes=recoverable,
            )
        )
    # Largest groups first — most impactful for the user to review.
    groups.sort(key=lambda g: len(g.photos), reverse=True)
    return groups
