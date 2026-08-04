"""Entry point: ``python -m photopilot_engine`` (and the PyInstaller binary).

Wires up multiprocessing for frozen/spawn environments, then hands control to
the JSON-lines protocol server. Keeping this tiny makes the PyInstaller build
predictable.
"""

from __future__ import annotations

import multiprocessing
import sys

from .log import configure
from .protocol import EngineServer


def main() -> int:
    # Required so ProcessPoolExecutor works inside a PyInstaller one-file build
    # and under the Windows 'spawn' start method.
    multiprocessing.freeze_support()
    configure()
    try:
        EngineServer().run()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
