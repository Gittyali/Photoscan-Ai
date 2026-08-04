"""PhotoPilot AI — local, offline photo-library organizing engine.

This package performs all filesystem, computer-vision, deletion, recovery and
thumbnail work for the PhotoPilot AI desktop application. It never touches the
network: every operation runs on the local machine.

The engine is normally driven by the Flutter front-end over a newline-delimited
JSON protocol (see :mod:`photopilot_engine.protocol`), but every module is also
usable directly from Python for testing and scripting.
"""

__version__ = "1.0.0"
