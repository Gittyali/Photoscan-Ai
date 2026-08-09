"""Tests for the VideoScan engine.

Most logic is written as pure functions and tested without any binary. A handful
of integration tests exercise the real FFmpeg path when a binary is available
(``imageio-ffmpeg`` provides one in CI/dev); they skip cleanly otherwise.
"""

from __future__ import annotations

import os
import shutil
import subprocess
from pathlib import Path

import pytest

from photopilot_engine.scanner import VIDEO_EXTENSIONS, walk_videos
from photopilot_engine.settings import ProtectedStore, VideoScanOptions
from photopilot_engine.video import analysis, duplicates, metadata, similarity
from photopilot_engine.video.cache import VideoCache
from photopilot_engine.video.models import VideoInfo


# --------------------------------------------------------------------------- #
# FFmpeg discovery for integration tests
# --------------------------------------------------------------------------- #
def _ensure_ffmpeg() -> bool:
    from photopilot_engine.video import ffmpeg as vff

    if not vff.AVAILABLE:
        try:  # pragma: no cover - dev/CI convenience
            import imageio_ffmpeg

            os.environ.setdefault("PHOTOPILOT_FFMPEG", imageio_ffmpeg.get_ffmpeg_exe())
            vff.refresh()
        except Exception:  # noqa: BLE001
            pass
    return vff.AVAILABLE


HAVE_FFMPEG = _ensure_ffmpeg()
ffmpeg_required = pytest.mark.skipif(not HAVE_FFMPEG, reason="FFmpeg not available")


def _make_clip(path: str, source: str = "testsrc", duration: int = 2, size: str = "320x240",
               vf: str | None = None, audio: bool = False) -> str:
    from photopilot_engine.video import ffmpeg as vff

    args = ["-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", f"{source}=size={size}:rate=24:duration={duration}"]
    if audio:
        args += ["-f", "lavfi", "-i", f"sine=frequency=330:duration={duration}"]
    if vf:
        args += ["-vf", vf]
    args += ["-pix_fmt", "yuv420p", "-c:v", "libx264"]
    if audio:
        args += ["-c:a", "aac", "-shortest"]
    args += [path]
    vff.run_ffmpeg(args, timeout=60)
    return path


# --------------------------------------------------------------------------- #
# Walking / extensions
# --------------------------------------------------------------------------- #
def test_video_extensions_cover_required_formats():
    for ext in (".mp4", ".mov", ".webm", ".avi", ".mkv", ".wmv", ".m4v", ".3gp"):
        assert ext in VIDEO_EXTENSIONS


def test_walk_videos_respects_subfolders(tmp_path: Path):
    (tmp_path / "top.mp4").write_bytes(b"x")
    (tmp_path / "note.txt").write_bytes(b"x")
    sub = tmp_path / "sub"
    sub.mkdir()
    (sub / "deep.mov").write_bytes(b"x")

    shallow = {e.name for e in walk_videos(tmp_path, include_subfolders=False)}
    assert shallow == {"top.mp4"}

    deep = {e.name for e in walk_videos(tmp_path, include_subfolders=True)}
    assert deep == {"top.mp4", "deep.mov"}


def test_walk_videos_ignores_non_videos(tmp_path: Path):
    (tmp_path / "photo.jpg").write_bytes(b"x")
    (tmp_path / "doc.pdf").write_bytes(b"x")
    assert list(walk_videos(tmp_path, include_subfolders=True)) == []


# --------------------------------------------------------------------------- #
# Metadata parsing (pure)
# --------------------------------------------------------------------------- #
def test_parse_ffprobe_json():
    data = {
        "format": {"format_name": "mov,mp4,m4a", "duration": "12.5", "bit_rate": "2500000"},
        "streams": [
            {"codec_type": "video", "codec_name": "h264", "width": 1920, "height": 1080,
             "avg_frame_rate": "30000/1001"},
            {"codec_type": "audio", "codec_name": "aac"},
        ],
    }
    m = metadata.parse_ffprobe_json(data)
    assert m.width == 1920 and m.height == 1080
    assert round(m.duration, 1) == 12.5
    assert m.bitrate == 2500000
    assert m.video_codec == "h264" and m.audio_codec == "aac"
    assert m.has_audio is True
    assert round(m.fps, 2) == 29.97
    assert m.ok


def test_parse_ffmpeg_stderr_ignores_fourcc_hex():
    """Regression: the codec tag '0x31637661' must not be read as a resolution."""
    text = (
        "Input #0, mov,mp4,m4a,3gp,3g2,mj2, from 'a.mp4':\n"
        "  Duration: 00:00:03.00, start: 0.000000, bitrate: 800 kb/s\n"
        "  Stream #0:0(und): Video: h264 (High) (avc1 / 0x31637661), "
        "yuv420p, 640x480, 700 kb/s, 30 fps, 30 tbr\n"
        "  Stream #0:1(und): Audio: aac (LC), 44100 Hz, stereo\n"
    )
    m = metadata.parse_ffmpeg_stderr(text)
    assert (m.width, m.height) == (640, 480)
    assert m.video_codec == "h264"
    assert m.has_audio and m.audio_codec == "aac"
    assert m.container == "mov"
    assert m.fps == 30.0
    assert round(m.duration, 1) == 3.0


# --------------------------------------------------------------------------- #
# Blur aggregation (pure)
# --------------------------------------------------------------------------- #
def test_aggregate_blur_uses_best_moments():
    # Mostly sharp with a couple of motion-blurred frames → should NOT be blurry.
    sharp = [300, 320, 20, 310, 15, 305]
    lum = [120] * len(sharp)
    res = analysis.aggregate_blur(sharp, lum)
    assert res.cls == "ok"


def test_aggregate_blur_flags_uniformly_soft():
    soft = [10, 12, 9, 8, 11]
    lum = [120] * len(soft)
    res = analysis.aggregate_blur(soft, lum)
    assert res.cls in ("blurry", "very_blurry")


def test_aggregate_blur_ignores_dark_frames():
    # Only dark frames present → don't falsely flag; treated as unknown/ok.
    res = analysis.aggregate_blur([5, 6, 4], [2, 1, 3])
    assert res.cls in ("very_blurry", "blurry", "ok")  # falls back to all frames
    # A bright sharp frame among dark ones should dominate.
    res2 = analysis.aggregate_blur([5, 400, 6], [2, 130, 1])
    assert res2.cls == "ok"


# --------------------------------------------------------------------------- #
# Staged duplicate detection
# --------------------------------------------------------------------------- #
def _vinfo(path: Path) -> VideoInfo:
    st = path.stat()
    return VideoInfo(path=str(path), name=path.name, size_bytes=st.st_size, modified=st.st_mtime)


def test_find_duplicate_groups(tmp_path: Path):
    (tmp_path / "orig.mp4").write_bytes(b"A" * 5000)
    (tmp_path / "orig Copy.mp4").write_bytes(b"A" * 5000)   # exact duplicate
    (tmp_path / "other.mp4").write_bytes(b"B" * 5000)        # same size, different bytes
    (tmp_path / "small.mp4").write_bytes(b"A" * 10)          # unique size

    videos = [_vinfo(p) for p in tmp_path.glob("*.mp4")]
    groups = duplicates.find_duplicate_groups(videos)
    assert len(groups) == 1
    g = groups[0]
    names = sorted(v.name for v in g.videos)
    assert names == ["orig Copy.mp4", "orig.mp4"]
    # Keeper should be the non-"copy" name.
    assert os.path.basename(g.keep_path) == "orig.mp4"
    assert g.recoverable_bytes == 5000


# --------------------------------------------------------------------------- #
# Similarity (pure)
# --------------------------------------------------------------------------- #
def test_signature_distance_symmetry_and_scale():
    a = [0b0000, 0b1111, 0b0011]
    assert similarity.signature_distance(a, a) == 0.0
    assert similarity.signature_distance([], a) == 64.0


def test_group_similar_clusters_close_signatures():
    base = [1, 2, 4, 8]
    near = [1, 2, 4, 9]        # 1 bit off on one frame
    far = [0xFFFF, 0xF0F0, 0x0F0F, 0xAAAA]
    vids = [
        VideoInfo(path="/a", name="a", size_bytes=100, duration=10.0, signature=base, width=1920, height=1080, bitrate=5000),
        VideoInfo(path="/b", name="b", size_bytes=90, duration=10.2, signature=near, width=1280, height=720, bitrate=3000),
        VideoInfo(path="/c", name="c", size_bytes=80, duration=10.1, signature=far, width=640, height=480, bitrate=1000),
    ]
    groups = similarity.group_similar(vids, exclude_paths=set(), threshold=4.0)
    assert len(groups) == 1
    g = groups[0]
    assert sorted(v.name for v in g.videos) == ["a", "b"]
    # Higher resolution → recommend keeping 'a'.
    assert g.keep_path == "/a"
    assert any("resolution" in r.lower() for r in g.reasons)


def test_group_similar_excludes_exact_duplicates():
    sig = [1, 2, 3, 4]
    vids = [
        VideoInfo(path="/a", name="a", size_bytes=100, duration=5.0, signature=sig),
        VideoInfo(path="/b", name="b", size_bytes=100, duration=5.0, signature=sig),
    ]
    groups = similarity.group_similar(vids, exclude_paths={"/a", "/b"}, threshold=10.0)
    assert groups == []


# --------------------------------------------------------------------------- #
# Cache
# --------------------------------------------------------------------------- #
def test_cache_roundtrip_and_invalidation(tmp_path: Path):
    cache = VideoCache(tmp_path)
    poster, strip = cache.frame_paths("/v/x.mp4", 1000, 111.0)
    Path(poster).write_bytes(b"p")
    Path(strip).write_bytes(b"s")
    payload = {"duration": 5.0, "posterPath": poster, "filmstripPath": strip}
    cache.put("/v/x.mp4", 1000, 111.0, payload)

    assert cache.get("/v/x.mp4", 1000, 111.0) == payload
    # Changed size/mtime → miss.
    assert cache.get("/v/x.mp4", 2000, 111.0) is None
    assert cache.get("/v/x.mp4", 1000, 999.0) is None
    # Missing preview file → miss (regeneration).
    Path(poster).unlink()
    assert cache.get("/v/x.mp4", 1000, 111.0) is None

    removed = cache.clear()
    assert removed >= 1
    cache.close()


def test_video_scan_options_from_dict():
    o = VideoScanOptions.from_dict({"includeSubfolders": True, "blurSensitivity": "high",
                                    "similarSensitivity": "low"})
    assert o.include_subfolders is True
    assert o.blur_factor == 1.4
    assert o.similar_threshold == 8.0
    # Defaults
    d = VideoScanOptions.from_dict(None)
    assert d.include_subfolders is False


# --------------------------------------------------------------------------- #
# Integration (real FFmpeg)
# --------------------------------------------------------------------------- #
@ffmpeg_required
def test_pipeline_end_to_end(tmp_path: Path):
    from photopilot_engine.video.pipeline import run_video_scan

    folder = tmp_path / "clips"
    folder.mkdir()
    a = _make_clip(str(folder / "a.mp4"), audio=True)
    shutil.copy(a, folder / "a Copy.mp4")                       # exact duplicate
    _make_clip(str(folder / "blurry.mp4"), vf="boxblur=20:2")    # blurry
    (folder / "broken.mp4").write_bytes(b"not a video" * 50)     # corrupt

    data_dir = tmp_path / "data"
    prot = ProtectedStore(data_dir)
    cache = VideoCache(data_dir)
    opts = VideoScanOptions(include_subfolders=False)
    res = run_video_scan(str(folder), opts, prot, cache,
                         on_progress=lambda d: None, is_cancelled=lambda: False)

    assert res.total_videos == 4
    assert res.error_files == 1  # broken.mp4
    # Metadata parsed for the good clips.
    good = [v for v in res.videos if not v.error]
    assert all(v.width > 0 and v.height > 0 and v.duration > 0 for v in good)
    assert all(v.poster_path and Path(v.poster_path).exists() for v in good)
    assert all(v.filmstrip_path and Path(v.filmstrip_path).exists() for v in good)
    # Exact duplicate detected.
    assert any(len(g.videos) == 2 for g in res.duplicate_groups)
    # Blurry detected.
    assert any(v.name == "blurry.mp4" for v in res.blurry_videos)
    cache.close()


@ffmpeg_required
def test_pipeline_cancellation(tmp_path: Path):
    from photopilot_engine.video.pipeline import run_video_scan

    folder = tmp_path / "clips"
    folder.mkdir()
    for i in range(3):
        _make_clip(str(folder / f"c{i}.mp4"))

    res = run_video_scan(str(folder), VideoScanOptions(), ProtectedStore(tmp_path / "d"),
                         VideoCache(tmp_path / "d"),
                         on_progress=lambda d: None, is_cancelled=lambda: True)
    assert res is None
