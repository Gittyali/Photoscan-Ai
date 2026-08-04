"""Build the distributable engine binary with PyInstaller.

Run on Windows (matching the target the Flutter app ships for):

    pip install -r requirements.txt pyinstaller
    python build_engine.py

Produces ``dist/photopilot_engine.exe`` — a single self-contained binary the
Flutter app bundles and spawns. No Python installation is required on the end
user's machine.
"""

from __future__ import annotations

import subprocess
import sys

APP_NAME = "photopilot_engine"


def main() -> int:
    cmd = [
        sys.executable,
        "-m",
        "PyInstaller",
        # One-DIR (not one-file): far more reliable with multiprocessing 'spawn'
        # (workers reuse the extracted folder instead of re-unpacking a one-file
        # bundle on every launch). Produces dist/photopilot_engine/ with the exe
        # plus its _internal folder.
        "--onedir",
        "--noconfirm",
        "--name",
        APP_NAME,
        "--console",  # engine talks over stdio; keep the console pipe available
        # Ensure optional CV/codec plugins are collected when present.
        "--collect-all",
        "PIL",
        "--collect-submodules",
        "photopilot_engine",
        # Absolute-import launcher — safe as a frozen top-level script.
        "run_engine.py",
    ]
    # These are optional; only add hooks if installed.
    for pkg in ("cv2", "pillow_heif", "send2trash", "numpy"):
        try:
            __import__(pkg)
            cmd.extend(["--collect-all", pkg])
        except Exception:  # noqa: BLE001
            pass

    print("Running:", " ".join(cmd))
    return subprocess.call(cmd)


if __name__ == "__main__":
    raise SystemExit(main())
