"""Similar-video grouping via perceptual frame signatures.

Two clips of "the same moment" — a re-encode, a trimmed copy, a second take,
a messenger re-compression — won't be byte-identical, but their frames *look*
alike and appear in a similar order. We compare each video's ordered dHash
signature and cluster the close ones.

Efficiency: comparing every pair is O(n²), so we (a) sort by duration and only
compare videos of comparable length — genuinely similar recordings have similar
durations — which prunes the vast majority of pairs, and (b) cluster with
union-find. The per-pair distance is symmetric average nearest-frame Hamming
distance, which tolerates small offsets in start/end time and dropped frames.
"""

from __future__ import annotations

from ..hashing import hamming
from .models import VideoGroup, VideoInfo

# Average per-frame Hamming distance (0..64) below which two videos are "similar".
DEFAULT_THRESHOLD = 12.0


def _resolution_label(height: int) -> str:
    if height <= 0:
        return ""
    for h, label in ((2160, "4K"), (1440, "1440p"), (1080, "1080p"), (720, "720p"), (480, "480p"), (360, "360p")):
        if height >= h:
            return label
    return f"{height}p"


def _avg_min_distance(a: list[int], b: list[int]) -> float:
    total = 0
    for h in a:
        total += min(hamming(h, k) for k in b)
    return total / len(a)


def signature_distance(a: list[int], b: list[int]) -> float:
    """Symmetric average nearest-frame distance. 64.0 (max) if either is empty."""

    if not a or not b:
        return 64.0
    return (_avg_min_distance(a, b) + _avg_min_distance(b, a)) / 2.0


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


def _score_tuple(v: VideoInfo) -> tuple:
    """Higher is better. Used to recommend which copy to keep."""

    return (
        1 if v.is_protected else 0,
        v.width * v.height,
        v.blur_score,
        v.bitrate,
        v.duration,
        1 if v.has_audio else 0,
    )


def recommend_keeper(videos: list[VideoInfo]) -> tuple[VideoInfo, list[str]]:
    """Pick the best video to keep and explain why, comparing it to the group."""

    keeper = max(videos, key=_score_tuple)
    others = [v for v in videos if v.path != keeper.path]
    reasons: list[str] = []
    if not others:
        return keeper, reasons

    if keeper.height > 0 and keeper.height >= max(o.height for o in others) and any(
        o.height < keeper.height for o in others
    ):
        label = _resolution_label(keeper.height)
        reasons.append(f"Higher resolution{f' ({label})' if label else ''}")
    if keeper.blur_score > 0 and keeper.blur_score >= max(o.blur_score for o in others) and any(
        o.blur_score < keeper.blur_score for o in others
    ):
        reasons.append("Sharper image")
    if keeper.bitrate > 0 and keeper.bitrate >= max(o.bitrate for o in others) and any(
        o.bitrate < keeper.bitrate for o in others
    ):
        reasons.append("Higher bitrate")
    if keeper.duration > 0 and keeper.duration >= max(o.duration for o in others) and any(
        o.duration < keeper.duration for o in others
    ):
        reasons.append("Longer / more complete")
    if keeper.has_audio and any(not o.has_audio for o in others):
        reasons.append("Has audio")
    if keeper.is_protected:
        reasons.insert(0, "You marked it protected")
    return keeper, reasons


def group_similar(
    videos: list[VideoInfo],
    exclude_paths: set[str],
    threshold: float = DEFAULT_THRESHOLD,
    duration_tol: float = 0.2,
) -> list[VideoGroup]:
    """Cluster similar videos (excluding exact duplicates). Returns groups of ≥2."""

    items = [
        v
        for v in videos
        if v.path not in exclude_paths and v.signature and not v.error and v.duration > 0
    ]
    items.sort(key=lambda v: v.duration)
    n = len(items)
    if n < 2:
        return []

    uf = _UnionFind(n)
    for i in range(n):
        di = items[i].duration
        tol = max(2.0, duration_tol * di)
        for j in range(i + 1, n):
            dj = items[j].duration
            if dj - di > tol:
                break  # sorted by duration → no further candidate can match
            if signature_distance(items[i].signature, items[j].signature) <= threshold:
                uf.union(i, j)

    clusters: dict[int, list[VideoInfo]] = {}
    for idx in range(n):
        clusters.setdefault(uf.find(idx), []).append(items[idx])

    groups: list[VideoGroup] = []
    counter = 0
    for members in clusters.values():
        if len(members) < 2:
            continue
        counter += 1
        keeper, reasons = recommend_keeper(members)
        recoverable = sum(m.size_bytes for m in members if m.path != keeper.path)
        groups.append(
            VideoGroup(
                id=f"vsim_{counter}",
                kind="similar",
                videos=sorted(members, key=lambda v: v.path),
                keep_path=keeper.path,
                recoverable_bytes=recoverable,
                reasons=reasons,
            )
        )
    groups.sort(key=lambda g: len(g.videos), reverse=True)
    return groups
