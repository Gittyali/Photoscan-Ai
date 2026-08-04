"""Lightweight logging that never writes to stdout.

stdout is reserved for the JSON protocol, so all diagnostics go to stderr (and
optionally to a rotating file inside the app data directory). Nothing here ever
raises: logging must never take down an image-processing job.
"""

from __future__ import annotations

import logging
import sys
from pathlib import Path

_LOGGER_NAME = "photopilot"
_configured = False


def configure(data_dir: Path | None = None, level: int = logging.INFO) -> None:
    global _configured
    logger = logging.getLogger(_LOGGER_NAME)
    logger.setLevel(level)
    logger.handlers.clear()

    fmt = logging.Formatter("%(asctime)s [%(levelname)s] %(name)s: %(message)s")

    stderr = logging.StreamHandler(stream=sys.stderr)
    stderr.setFormatter(fmt)
    logger.addHandler(stderr)

    if data_dir is not None:
        try:
            log_dir = Path(data_dir) / "logs"
            log_dir.mkdir(parents=True, exist_ok=True)
            file_handler = logging.FileHandler(log_dir / "engine.log", encoding="utf-8")
            file_handler.setFormatter(fmt)
            logger.addHandler(file_handler)
        except Exception:  # noqa: BLE001 - logging must never crash the engine
            pass

    _configured = True


def get_logger() -> logging.Logger:
    if not _configured:
        configure()
    return logging.getLogger(_LOGGER_NAME)
