"""The VideoScan pipeline: walk → analyse (parallel, cached) → group.

Structurally identical to the photo pipeline (``../pipeline.py``): index once so
the total is known, analyse each file on a worker thread, stream progress back,
then group on cheap metadata at the end. The per-file work here is heavier
(decode a few frames via FFmpeg), so results are cached by ``(path, size,
mtime)`` and reused on rescans.

One bad file never stops the scan — every failure is captured on the
:class:`VideoInfo` as an ``error`` and surfaced to the UI as a separate state.
"""

from __future__ import annotations

import os
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from typing import Callable

from ..log import get_logger
from ..scanner import walk_videos
from ..settings import ProtectedStore, VideoScanOptions
from . import analysis, duplicates, frames, metadata, similarity
from .cache import VideoCache
from .models import VideoInfo, VideoScanResult

log = get_logger()

ProgressCallback = Callable[[dict], None]

# Fields persisted in the cache (everything expensive; excludes the dynamic
# ``is_protected`` flag, which is applied fresh from the protected store).
_CACHE_FIELDS = (
    "name", "size_bytes", "modified", "duration", "width", "height",
    "container", "video_codec", "audio_codec", "bitrate", "fps", "has_audio",
    "poster_path", "filmstrip_path", "frame_count", "blur_score", "blur_class",
    "content_hash", "signature",
)


def _to_cache(v: VideoInfo) -> dict:
    return {k: getattr(v, k) for k in _CACHE_FIELDS}


def _from_cache(path: str, data: dict) -> VideoInfo:
    return VideoInfo(path=path, **{k: data.get(k, getattr(VideoInfo, k, None)) for k in _CACHE_FIELDS})


def _analyse_video(
    entry_tuple: tuple,
    options: VideoScanOptions,
    cache: VideoCache,
    protected_set: set[str],
) -> VideoInfo:
    """Fully analyse one video. Always returns a VideoInfo (never raises)."""

    path, name, size_bytes, modified = entry_tuple

    # Cache hit → reuse everything, only refresh the dynamic protected flag.
    cached = cache.get(path, size_bytes, modified)
    if cached is not None:
        v = _from_cache(path, cached)
        v.is_protected = path in protected_set
        return v

    v = VideoInfo(path=path, name=name, size_bytes=size_bytes, modified=modified)
    v.is_protected = path in protected_set

    try:
        meta = metadata.probe(path)
    except Exception as exc:  # noqa: BLE001 - unreadable/corrupt/unsupported
        v.error = f"Could not read video ({exc.__class__.__name__})"
        return v

    v.duration = meta.duration
    v.width, v.height = meta.width, meta.height
    v.container = meta.container
    v.video_codec, v.audio_codec = meta.video_codec, meta.audio_codec
    v.bitrate, v.fps, v.has_audio = meta.bitrate, meta.fps, meta.has_audio

    # Frames → poster + filmstrip + blur/signature (one decode pass of samples).
    try:
        count = frames.frame_count_for(v.duration)
        timestamps = frames.sample_timestamps(v.duration, count)
        imgs = frames.extract_frames(path, timestamps)
        if imgs:
            poster_out, strip_out = cache.frame_paths(path, size_bytes, modified)
            # Poster = the sharpest sampled frame.
            thresholds = analysis.DEFAULT_THRESHOLDS.scaled(options.blur_factor)
            blur_result, signature = analysis.analyze_frames(imgs, thresholds)
            v.blur_score = blur_result.score
            v.blur_class = blur_result.cls
            v.signature = signature
            # Choose poster frame by sharpness (fallback: middle frame).
            best_idx = _sharpest_index(imgs)
            frames.save_poster(imgs[best_idx], poster_out)
            strip = frames.build_filmstrip(imgs, strip_out)
            v.poster_path = poster_out if os.path.exists(poster_out) else None
            if strip is not None:
                v.filmstrip_path, v.frame_count = strip
    except Exception as exc:  # noqa: BLE001 - preview/analysis failure isn't fatal
        log.debug("Frame analysis failed for %s: %s", path, exc)

    # Persist to cache (only successful analyses).
    try:
        cache.put(path, size_bytes, modified, _to_cache(v))
    except Exception as exc:  # noqa: BLE001
        log.debug("Cache write failed for %s: %s", path, exc)
    return v


def _sharpest_index(imgs) -> int:
    from ..blur import sharpness_score
    from ..imageio import to_grayscale_array

    best_i, best_v = 0, -1.0
    for i, img in enumerate(imgs):
        try:
            s = sharpness_score(to_grayscale_array(img))
        except Exception:  # noqa: BLE001
            s = 0.0
        if s > best_v:
            best_i, best_v = i, s
    return best_i


def run_video_scan(
    root: str,
    options: VideoScanOptions,
    protected: ProtectedStore,
    cache: VideoCache,
    on_progress: ProgressCallback,
    is_cancelled: Callable[[], bool],
    max_workers: int | None = None,
) -> VideoScanResult | None:
    """Execute a full video scan. Returns ``None`` if cancelled before finishing."""

    start = time.time()
    log.info(
        "Video indexing started: root=%r include_subfolders=%s",
        root, options.include_subfolders,
    )
    on_progress({"phase": "indexing", "message": "Finding videos…",
                 "found": 0, "scanned": 0, "items": 0})

    # Stream the walk so indexing never looks frozen — even when a huge folder
    # tree (e.g. a whole data drive) has long stretches of non-video files before
    # any video is found. Progress is reported frequently (item level), throttled
    # in time, stays cancellable throughout, and is logged for diagnosis.
    last_emit = [0.0]
    last_log = [0.0]

    def on_scan(folders: int, found: int, items: int) -> bool:
        if is_cancelled():
            return True
        now = time.time()
        if now - last_emit[0] >= 0.25:
            last_emit[0] = now
            on_progress({
                "phase": "indexing",
                "found": found,
                "scanned": folders,
                "items": items,
                "message": f"Scanning… {items} items checked • {found} videos found",
            })
        if now - last_log[0] >= 2.0:
            last_log[0] = now
            log.info("Video indexing progress: %d folders, %d items, %d videos",
                     folders, items, found)
        return False

    files = list(
        walk_videos(
            root,
            include_subfolders=options.include_subfolders,
            on_scan=on_scan,
        )
    )
    if is_cancelled():
        return None
    total = len(files)
    total_bytes = sum(f.size_bytes for f in files)
    log.info("Video indexing done: %d videos found in %.1fs", total, time.time() - start)

    if total == 0:
        return VideoScanResult(root=root, total_videos=0, total_bytes=0)

    protected_set = protected.snapshot()
    videos: list[VideoInfo] = []
    error_files = 0
    processed = 0
    running_blurry = 0

    if max_workers is None:
        # FFmpeg decode is CPU-bound; keep workers modest so we don't oversubscribe.
        max_workers = min(8, max(2, (os.cpu_count() or 2)))

    args = [(f.path, f.name, f.size_bytes, f.modified) for f in files]

    def worker(a):
        return _analyse_video(a, options, cache, protected_set)

    on_progress({"phase": "analyzing", "total": total, "processed": 0,
                 "message": "Analyzing metadata & previews…"})

    try:
        with ThreadPoolExecutor(max_workers=max_workers) as pool:
            # as_completed (not ordered map): progress reflects real completions,
            # so a single slow/huge/problematic video can't stall the counter.
            futures = [pool.submit(worker, a) for a in args]
            for fut in as_completed(futures):
                if is_cancelled():
                    pool.shutdown(cancel_futures=True)
                    return None
                v = fut.result()
                if v.error:
                    error_files += 1
                elif options.detect_blurry and v.blur_class in ("blurry", "very_blurry"):
                    running_blurry += 1
                videos.append(v)
                processed += 1
                if processed == total or processed % _progress_stride(total) == 0:
                    elapsed = time.time() - start
                    rate = processed / elapsed if elapsed > 0 else 0
                    remaining = (total - processed) / rate if rate > 0 else 0
                    on_progress({
                        "phase": "analyzing",
                        "total": total,
                        "processed": processed,
                        "currentFile": v.name,
                        "elapsedSeconds": round(elapsed, 1),
                        "remainingSeconds": round(remaining, 1),
                        "blurryFound": running_blurry,
                        "message": "Analyzing metadata & previews…",
                    })
    except Exception as exc:  # noqa: BLE001
        log.error("Video scan pool failed: %s", exc)
        raise

    if is_cancelled():
        return None

    # ---- grouping (cheap metadata passes) ----
    dup_groups = []
    exclude: set[str] = set()
    if options.detect_duplicates:
        on_progress({"phase": "checking_duplicates", "message": "Checking duplicates…"})
        dup_groups = duplicates.find_duplicate_groups(videos)
        exclude = duplicates.exact_duplicate_paths(dup_groups)
        # Persist any content hashes computed during duplicate detection.
        for v in videos:
            if v.content_hash and not v.error:
                try:
                    cache.put(v.path, v.size_bytes, v.modified, _to_cache(v))
                except Exception:  # noqa: BLE001
                    pass

    sim_groups = []
    if options.detect_similar:
        on_progress({"phase": "analyzing_similarity", "message": "Analyzing similarity…"})
        sim_groups = similarity.group_similar(
            videos, exclude_paths=exclude, threshold=options.similar_threshold
        )

    blurry = []
    if options.detect_blurry:
        blurry = [v for v in videos if not v.error and v.blur_class in ("blurry", "very_blurry", "possibly_blurry")]
        # Most blurry first (lowest score).
        blurry.sort(key=lambda v: v.blur_score)

    log.info(
        "Video scan complete: %d videos, %d dup-groups, %d similar-groups, %d blurry in %.1fs",
        total, len(dup_groups), len(sim_groups), len(blurry), time.time() - start,
    )
    return VideoScanResult(
        root=root,
        total_videos=total,
        total_bytes=total_bytes,
        videos=videos,
        duplicate_groups=dup_groups,
        similar_groups=sim_groups,
        blurry_videos=blurry,
        error_files=error_files,
    )


def _progress_stride(total: int) -> int:
    if total <= 100:
        return 1
    if total <= 1000:
        return 5
    return 15
