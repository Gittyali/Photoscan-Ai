"""The scan pipeline: walk → analyse (in parallel) → group → summarise.

This is what keeps the UI responsive on huge libraries:

* files are walked once into a list so we know the real total up front;
* each file is analysed in a **worker process** (SHA-256 + perceptual hash +
  sharpness + dimensions), spreading CPU-bound decoding across all cores;
* results stream back as they complete, driving live progress (count, current
  file, ETA) without ever blocking the caller;
* grouping (duplicates, similar, blurry) happens once at the end on cheap
  metadata.

The worker function is deliberately top-level and side-effect-free so it pickles
cleanly for ``ProcessPoolExecutor`` on Windows (spawn start method).
"""

from __future__ import annotations

import multiprocessing
import os
import time
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass
from typing import Callable

from . import blur, hashing
from .imageio import ImageOpenError, open_image, to_grayscale_array
from .log import get_logger
from .models import DuplicateGroup, PhotoInfo, ScanResult
from .quality import pick_best
from .scanner import FileEntry, walk_images
from .settings import ProtectedStore, ScanOptions
from .similarity import group_similar

log = get_logger()

ProgressCallback = Callable[[dict], None]


@dataclass
class _RawResult:
    path: str
    name: str
    size_bytes: int
    modified: float
    width: int
    height: int
    sha256: str
    phash: int
    sharpness: float
    error: str | None


def _analyse_file(entry_tuple: tuple) -> dict:
    """Worker: fully analyse one file. Runs in a separate process.

    Returns a plain dict (always) so a single bad file can never crash a worker
    or the pool — every failure is captured in the ``error`` field.
    """

    path, name, size_bytes, modified = entry_tuple
    result = {
        "path": path,
        "name": name,
        "size_bytes": size_bytes,
        "modified": modified,
        "width": 0,
        "height": 0,
        "sha256": "",
        "phash": 0,
        "sharpness": 0.0,
        "error": None,
    }
    try:
        # Raw-byte hash first (cheap, needs no decode) so exact-duplicate
        # detection still works even for images we can't decode.
        result["sha256"] = hashing.sha256_file(path)
    except Exception as exc:  # noqa: BLE001
        result["error"] = f"Could not read file ({exc.__class__.__name__})"
        return result

    try:
        with open_image(path) as img:
            result["width"], result["height"] = img.size
            result["phash"] = hashing.dhash(img)
            gray = to_grayscale_array(img)
            result["sharpness"] = blur.sharpness_score(gray)
    except ImageOpenError as exc:
        # We still have a usable SHA-256, so exact-dup detection keeps working.
        result["error"] = str(exc)
    except Exception as exc:  # noqa: BLE001
        result["error"] = f"Unexpected error: {exc}"
    return result


def _collect_files(root: str) -> list[FileEntry]:
    return list(walk_images(root))


def run_scan(
    root: str,
    options: ScanOptions,
    protected: ProtectedStore,
    on_progress: ProgressCallback,
    is_cancelled: Callable[[], bool],
    max_workers: int | None = None,
) -> ScanResult | None:
    """Execute a full scan. Returns ``None`` if cancelled before completion."""

    start = time.time()
    on_progress({"phase": "indexing", "message": "Finding photos…"})
    files = _collect_files(root)
    total = len(files)
    total_bytes = sum(f.size_bytes for f in files)

    if total == 0:
        return ScanResult(
            root=root,
            total_photos=0,
            total_bytes=0,
            scanned_bytes=0,
            skipped_files=0,
            error_files=0,
        )

    protected_set = protected.snapshot()
    photos: list[PhotoInfo] = []
    error_files = 0
    processed = 0
    processed_bytes = 0

    # Running tallies so the UI can show live findings during the scan (the
    # full grouping still happens at the end). Exact duplicates and blurry
    # photos can be counted incrementally; similar clusters cannot.
    seen_hashes: dict[str, int] = {}
    running_duplicates = 0
    running_recoverable = 0
    running_blurry = 0

    # Reasonable default: leave one core for the UI/OS.
    if max_workers is None:
        max_workers = max(1, (os.cpu_count() or 2) - 1)

    args = [(f.path, f.name, f.size_bytes, f.modified) for f in files]

    on_progress({"phase": "scanning", "total": total, "processed": 0})

    # Use 'spawn' explicitly. It matches Windows (the ship target) and, unlike
    # 'fork', is safe to launch from inside the engine's scan worker thread —
    # forking a multi-threaded process can deadlock the child.
    mp_context = multiprocessing.get_context("spawn")

    try:
        with ProcessPoolExecutor(max_workers=max_workers, mp_context=mp_context) as pool:
            # chunksize amortises IPC overhead across many small files.
            chunksize = max(1, min(64, total // (max_workers * 8) or 1))
            for raw in pool.map(_analyse_file, args, chunksize=chunksize):
                if is_cancelled():
                    pool.shutdown(cancel_futures=True)
                    return None

                photo = PhotoInfo(
                    path=raw["path"],
                    name=raw["name"],
                    size_bytes=raw["size_bytes"],
                    width=raw["width"],
                    height=raw["height"],
                    modified=raw["modified"],
                    sha256=raw["sha256"],
                    phash=raw["phash"],
                    sharpness=raw["sharpness"],
                    is_blurry=False,
                    is_protected=raw["path"] in protected_set,
                    error=raw["error"],
                )
                if photo.error:
                    error_files += 1
                photos.append(photo)

                # Live tallies.
                if options.detect_duplicates and photo.sha256:
                    if photo.sha256 in seen_hashes:
                        seen_hashes[photo.sha256] += 1
                        running_duplicates += 1
                        running_recoverable += photo.size_bytes
                    else:
                        seen_hashes[photo.sha256] = 1
                if (
                    options.detect_blurry
                    and not photo.error
                    and blur.is_blurry(photo.sharpness, options.blur_threshold)
                ):
                    running_blurry += 1

                processed += 1
                processed_bytes += raw["size_bytes"]
                # Throttle progress emission: every file for small sets, less
                # often for large ones, to avoid flooding the protocol.
                if processed == total or processed % _progress_stride(total) == 0:
                    elapsed = time.time() - start
                    rate = processed / elapsed if elapsed > 0 else 0
                    remaining = (total - processed) / rate if rate > 0 else 0
                    on_progress(
                        {
                            "phase": "scanning",
                            "total": total,
                            "processed": processed,
                            "currentFile": raw["name"],
                            "elapsedSeconds": round(elapsed, 1),
                            "remainingSeconds": round(remaining, 1),
                            "duplicatesFound": running_duplicates,
                            "blurryFound": running_blurry,
                            "recoverableBytes": running_recoverable,
                        }
                    )
    except Exception as exc:  # noqa: BLE001 - pool-level failure
        log.error("Scan pool failed: %s", exc)
        raise

    on_progress({"phase": "grouping", "message": "Grouping results…"})
    result = _build_result(root, photos, options, total_bytes, error_files)
    log.info(
        "Scan complete: %d photos, %d dup-groups, %d similar-groups, %d blurry in %.1fs",
        total,
        len(result.duplicate_groups),
        len(result.similar_groups),
        len(result.blurry_photos),
        time.time() - start,
    )
    return result


def _progress_stride(total: int) -> int:
    if total <= 200:
        return 1
    if total <= 2000:
        return 10
    return 25


def _build_result(
    root: str,
    photos: list[PhotoInfo],
    options: ScanOptions,
    total_bytes: int,
    error_files: int,
) -> ScanResult:
    # ---- exact duplicates (SHA-256) ----
    dup_groups: list[DuplicateGroup] = []
    exact_dup_paths: set[str] = set()
    if options.detect_duplicates:
        by_hash: dict[str, list[PhotoInfo]] = {}
        for p in photos:
            if p.sha256:
                by_hash.setdefault(p.sha256, []).append(p)
        counter = 0
        for members in by_hash.values():
            if len(members) < 2:
                continue
            counter += 1
            keeper = pick_best(members)
            recoverable = sum(m.size_bytes for m in members if m.path != keeper.path)
            for m in members:
                exact_dup_paths.add(m.path)
            dup_groups.append(
                DuplicateGroup(
                    id=f"dup_{counter}",
                    photos=sorted(members, key=lambda p: p.path),
                    keep_path=keeper.path,
                    recoverable_bytes=recoverable,
                )
            )
        dup_groups.sort(key=lambda g: g.recoverable_bytes, reverse=True)

    # ---- blurry ----
    blurry: list[PhotoInfo] = []
    if options.detect_blurry:
        for p in photos:
            if p.error:
                continue
            if blur.is_blurry(p.sharpness, options.blur_threshold):
                p.is_blurry = True
                blurry.append(p)
        blurry.sort(key=lambda p: p.sharpness)

    # ---- similar (exclude exact duplicates to avoid double counting) ----
    similar_groups = []
    if options.detect_similar:
        similar_groups = group_similar(
            photos,
            exclude_paths=exact_dup_paths,
            threshold=options.similar_threshold,
        )

    return ScanResult(
        root=root,
        total_photos=len(photos),
        total_bytes=total_bytes,
        scanned_bytes=total_bytes,
        skipped_files=0,
        error_files=error_files,
        duplicate_groups=dup_groups,
        similar_groups=similar_groups,
        blurry_photos=blurry,
    )
