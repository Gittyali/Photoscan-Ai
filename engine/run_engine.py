"""Frozen-build entry point for the PhotoPilot AI engine.

PyInstaller runs the entry script as the top-level ``__main__`` module, with no
package context — so *relative* imports (``from .protocol import ...``) fail with
"attempted relative import with no known parent package". This launcher uses
**absolute** imports instead, which work both when frozen and when run directly.

(The package's ``__main__.py`` is kept for ``python -m photopilot_engine`` during
development, where relative imports are valid.)
"""

from __future__ import annotations

import multiprocessing

from photopilot_engine.log import configure
from photopilot_engine.protocol import EngineServer


def main() -> int:
    # Must be first: lets multiprocessing 'spawn' workers bootstrap correctly
    # inside a frozen (PyInstaller) executable on Windows.
    multiprocessing.freeze_support()
    configure()
    try:
        EngineServer().run()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
