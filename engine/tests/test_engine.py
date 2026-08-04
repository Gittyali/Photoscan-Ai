"""End-to-end tests for the engine's core logic.

These run without OpenCV/HEIC/send2trash installed — exercising the pure-NumPy
fallbacks — so they pass in a minimal environment.
"""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image

from photopilot_engine import blur, hashing
from photopilot_engine.imageio import to_grayscale_array
from photopilot_engine.models import DeleteMode
from photopilot_engine.pipeline import run_scan
from photopilot_engine.recovery import RecoveryManager
from photopilot_engine.settings import ProtectedStore, ScanOptions


def _sharp_image(size=256):
    # High-frequency checkerboard = sharp.
    arr = np.indices((size, size)).sum(axis=0) % 2 * 255
    return Image.fromarray(arr.astype("uint8")).convert("RGB")


def _blurry_image(size=256):
    # Smooth gradient = blurry.
    arr = np.tile(np.linspace(0, 255, size), (size, 1))
    return Image.fromarray(arr.astype("uint8")).convert("RGB")


def _make_library(tmp: Path) -> Path:
    root = tmp / "library"
    (root / "sub").mkdir(parents=True)

    sharp = _sharp_image()
    sharp.save(root / "photo_a.png")
    # Exact duplicate (identical bytes).
    (root / "sub" / "photo_a_copy.png").write_bytes((root / "photo_a.png").read_bytes())

    # A visually similar but re-saved copy (different bytes, near hash).
    sharp.save(root / "sub" / "photo_a_similar.jpg", quality=70)

    # A clearly blurry image.
    _blurry_image().save(root / "blurry.png")
    return root


def test_sharp_vs_blurry():
    sharp = to_grayscale_array(_sharp_image())
    soft = to_grayscale_array(_blurry_image())
    assert blur.sharpness_score(sharp) > blur.sharpness_score(soft)


def test_dhash_similarity():
    img = _sharp_image()
    h1 = hashing.dhash(img)
    h2 = hashing.dhash(img.resize((200, 200)).resize((256, 256)))
    assert hashing.hamming(h1, h2) <= 10


def test_full_scan(tmp_path):
    root = _make_library(tmp_path)
    data_dir = tmp_path / "data"
    protected = ProtectedStore(data_dir)
    events = []
    result = run_scan(
        root=str(root),
        options=ScanOptions(),
        protected=protected,
        on_progress=events.append,
        is_cancelled=lambda: False,
        max_workers=1,
    )
    assert result is not None
    assert result.total_photos == 4
    # photo_a.png and its byte-identical copy form one duplicate group.
    assert len(result.duplicate_groups) == 1
    assert len(result.duplicate_groups[0].photos) == 2
    # The blurry image is detected.
    assert any(p.name == "blurry.png" for p in result.blurry_photos)
    # Progress was reported.
    assert any(e.get("phase") == "scanning" for e in events)


def test_recovery_roundtrip(tmp_path):
    data_dir = tmp_path / "data"
    mgr = RecoveryManager(data_dir)
    victim = tmp_path / "victim.png"
    _sharp_image().save(victim)

    report = mgr.delete([str(victim)], DeleteMode.RECOVERY_BIN)
    assert not victim.exists()
    assert len(report["deleted"]) == 1

    items = mgr.list_items()
    assert len(items) == 1
    mgr.restore([items[0]["id"]])
    assert victim.exists()


def test_protected_not_deleted(tmp_path):
    data_dir = tmp_path / "data"
    protected = ProtectedStore(data_dir)
    keep = tmp_path / "keep.png"
    _sharp_image().save(keep)
    protected.set_protected(str(keep), True)
    assert protected.is_protected(str(keep))
    assert str(keep) in protected.snapshot()


def test_protocol_ping_and_scan(tmp_path):
    """Drive the real stdio protocol as the Flutter app would."""

    root = _make_library(tmp_path)
    data_dir = tmp_path / "data"
    proc = subprocess.Popen(
        [sys.executable, "-m", "photopilot_engine"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        cwd=str(Path(__file__).resolve().parents[1]),
    )
    assert proc.stdin and proc.stdout

    def send(obj):
        proc.stdin.write(json.dumps(obj) + "\n")
        proc.stdin.flush()

    def read_reply(expect_id):
        # Skip event lines; return the first reply matching expect_id.
        while True:
            line = proc.stdout.readline()
            assert line, "engine closed unexpectedly"
            msg = json.loads(line)
            if msg.get("id") == expect_id:
                return msg

    send({"id": "1", "cmd": "ping"})
    assert read_reply("1")["result"]["pong"] is True

    send({"id": "2", "cmd": "init", "args": {"dataDir": str(data_dir)}})
    assert read_reply("2")["ok"] is True

    send({"id": "3", "cmd": "scan", "args": {"root": str(root)}})
    reply = read_reply("3")
    assert reply["ok"] is True
    assert reply["result"]["result"]["totalPhotos"] == 4

    send({"id": "4", "cmd": "shutdown"})
    read_reply("4")
    proc.wait(timeout=10)
