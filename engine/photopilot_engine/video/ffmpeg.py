"""Locate and drive the bundled FFmpeg / FFprobe binaries.

VideoScan shells out to FFmpeg (frame extraction) and FFprobe (metadata). Both
ship *with the app* so nothing is downloaded at runtime and everything stays
offline. This module answers two questions for the rest of the package:

* **Where are the binaries?** — search, in order: an explicit env override
  (handy for tests/dev), next to the frozen engine executable (production),
  the ``imageio-ffmpeg`` package if importable (dev convenience), then ``PATH``.
* **Are they usable?** — :data:`AVAILABLE` is ``True`` only when a working
  FFmpeg is found. When it is ``False`` the engine still starts and PhotoScan
  works normally; VideoScan simply reports that its backend is unavailable.

Running an external executable via :mod:`subprocess` is unrelated to the
multiprocessing "spawn" that a frozen PyInstaller app can't do — that limitation
is about Python re-launching *itself*, not about launching another program.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Sequence

from ..log import get_logger

log = get_logger()

# On Windows we must never pop up a console window for each ffmpeg call.
_NO_WINDOW = 0
if os.name == "nt":  # pragma: no cover - Windows only
    _NO_WINDOW = getattr(subprocess, "CREATE_NO_WINDOW", 0x08000000)


def _candidate_dirs() -> list[Path]:
    """Directories that may hold bundled ffmpeg/ffprobe, most specific first."""

    dirs: list[Path] = []
    # Production: PyInstaller onedir puts the engine exe in a folder; the CI copies
    # the ffmpeg binaries next to it (and, defensively, into an ``ffmpeg`` subdir).
    try:
        exe_dir = Path(sys.executable).resolve().parent
        dirs.append(exe_dir)
        dirs.append(exe_dir / "ffmpeg")
    except Exception:  # noqa: BLE001
        pass
    # Frozen bundle temp dir (onefile) / module-relative (dev source tree).
    meipass = getattr(sys, "_MEIPASS", None)
    if meipass:
        dirs.append(Path(meipass))
        dirs.append(Path(meipass) / "ffmpeg")
    here = Path(__file__).resolve().parent
    dirs.append(here / "bin")
    dirs.append(here.parent.parent / "ffmpeg")  # engine/ffmpeg during dev
    return dirs


def _find(tool: str, env_var: str) -> str | None:
    """Locate one tool (``ffmpeg`` or ``ffprobe``). Returns a path or ``None``."""

    # 1. Explicit override (tests / power users).
    override = os.environ.get(env_var)
    if override and Path(override).exists():
        return override

    exe = f"{tool}.exe" if os.name == "nt" else tool

    # 2. Next to the engine / in known bundle dirs.
    for d in _candidate_dirs():
        cand = d / exe
        if cand.exists():
            return str(cand)

    # 3. imageio-ffmpeg (provides ffmpeg only) — great for dev/CI on non-Windows.
    if tool == "ffmpeg":
        try:  # pragma: no cover - depends on optional dep
            import imageio_ffmpeg  # type: ignore

            p = imageio_ffmpeg.get_ffmpeg_exe()
            if p and Path(p).exists():
                return p
        except Exception:  # noqa: BLE001
            pass

    # 4. Anything on PATH.
    found = shutil.which(tool)
    if found:
        return found
    return None


FFMPEG: str | None = _find("ffmpeg", "PHOTOPILOT_FFMPEG")
FFPROBE: str | None = _find("ffprobe", "PHOTOPILOT_FFPROBE")
AVAILABLE: bool = FFMPEG is not None


def refresh() -> None:
    """Re-run discovery (used by tests that install binaries mid-process)."""

    global FFMPEG, FFPROBE, AVAILABLE
    FFMPEG = _find("ffmpeg", "PHOTOPILOT_FFMPEG")
    FFPROBE = _find("ffprobe", "PHOTOPILOT_FFPROBE")
    AVAILABLE = FFMPEG is not None


class FFmpegError(RuntimeError):
    """Raised when an ffmpeg/ffprobe invocation fails or is unavailable."""


def run(tool_path: str, args: Sequence[str], *, timeout: float = 60.0) -> subprocess.CompletedProcess:
    """Run a binary with the given args, capturing output. Never raises for a
    non-zero exit — callers inspect ``returncode``/``stderr`` and decide."""

    cmd = [tool_path, *args]
    try:
        return subprocess.run(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=timeout,
            creationflags=_NO_WINDOW,
            check=False,
        )
    except subprocess.TimeoutExpired as exc:
        raise FFmpegError(f"{Path(tool_path).name} timed out after {timeout:.0f}s") from exc
    except FileNotFoundError as exc:
        raise FFmpegError(f"{Path(tool_path).name} could not be launched") from exc


def run_ffmpeg(args: Sequence[str], *, timeout: float = 60.0) -> subprocess.CompletedProcess:
    if FFMPEG is None:
        raise FFmpegError("FFmpeg is not available")
    return run(FFMPEG, args, timeout=timeout)


def run_ffprobe(args: Sequence[str], *, timeout: float = 30.0) -> subprocess.CompletedProcess:
    if FFPROBE is None:
        raise FFmpegError("FFprobe is not available")
    return run(FFPROBE, args, timeout=timeout)


def has_ffprobe() -> bool:
    return FFPROBE is not None
