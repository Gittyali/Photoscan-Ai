"""The JSON-lines protocol server.

The front-end and engine speak newline-delimited JSON over stdin/stdout:

    Front-end → engine (one JSON object per line):
        {"id": "42", "cmd": "scan", "args": {"root": "C:/Photos"}}

    Engine → front-end (one JSON object per line):
        {"id": "42", "ok": true, "result": {...}}          # command reply
        {"event": "scan_progress", "data": {...}}          # unsolicited event

stdout carries *only* protocol messages; all logging goes to stderr. A long scan
runs on a worker thread so the engine can still receive a ``cancel_scan`` while
it is busy.
"""

from __future__ import annotations

import json
import sys
import threading
from pathlib import Path
from typing import Any

from . import __version__
from .log import configure, get_logger
from .models import DeleteMode
from .pipeline import run_scan
from .recovery import RecoveryManager
from .settings import ProtectedStore, ScanOptions
from .thumbnails import ThumbnailCache

log = get_logger()


class EngineServer:
    def __init__(self) -> None:
        self._out_lock = threading.Lock()
        self._data_dir: Path | None = None
        self._protected: ProtectedStore | None = None
        self._recovery: RecoveryManager | None = None
        self._thumbs: ThumbnailCache | None = None
        self._video_cache = None  # lazily created VideoCache
        self._cancel_event = threading.Event()
        self._scan_thread: threading.Thread | None = None
        self._running = True

    # ---- wire I/O ----------------------------------------------------------
    def _write(self, obj: dict[str, Any]) -> None:
        line = json.dumps(obj, ensure_ascii=False)
        with self._out_lock:
            sys.stdout.write(line + "\n")
            sys.stdout.flush()

    def _reply(self, req_id: Any, result: Any = None) -> None:
        self._write({"id": req_id, "ok": True, "result": result})

    def _error(self, req_id: Any, message: str) -> None:
        self._write({"id": req_id, "ok": False, "error": message})

    def _emit(self, event: str, data: dict[str, Any]) -> None:
        self._write({"event": event, "data": data})

    # ---- lifecycle ---------------------------------------------------------
    def run(self) -> None:
        """Block reading commands until stdin closes or a shutdown is requested.

        Uses ``readline`` rather than ``for line in sys.stdin`` on purpose: the
        iterator form reads ahead and buffers, which deadlocks an interactive
        request/response stream where the next command depends on our reply.
        """

        while self._running:
            line = sys.stdin.readline()
            if line == "":  # EOF — the front-end closed the pipe
                break
            line = line.strip()
            if not line:
                continue
            try:
                message = json.loads(line)
            except json.JSONDecodeError:
                self._write({"ok": False, "error": "Invalid JSON"})
                continue
            self._dispatch(message)
            if not self._running:
                break

    def _dispatch(self, message: dict[str, Any]) -> None:
        req_id = message.get("id")
        cmd = message.get("cmd")
        args = message.get("args") or {}
        try:
            handler = getattr(self, f"_cmd_{cmd}", None)
            if handler is None:
                self._error(req_id, f"Unknown command: {cmd}")
                return
            handler(req_id, args)
        except Exception as exc:  # noqa: BLE001 - never let one command kill the loop
            log.exception("Command %s failed", cmd)
            self._error(req_id, f"{exc}")

    def _require_init(self, req_id: Any) -> bool:
        if self._data_dir is None:
            self._error(req_id, "Engine not initialised — call init first")
            return False
        return True

    # ---- commands ----------------------------------------------------------
    def _cmd_ping(self, req_id: Any, args: dict) -> None:
        self._reply(req_id, {"pong": True, "version": __version__})

    def _cmd_init(self, req_id: Any, args: dict) -> None:
        data_dir = Path(args["dataDir"])
        data_dir.mkdir(parents=True, exist_ok=True)
        self._data_dir = data_dir
        configure(data_dir)
        self._protected = ProtectedStore(data_dir)
        self._recovery = RecoveryManager(data_dir)
        self._thumbs = ThumbnailCache(data_dir)
        from .imageio import HEIC_SUPPORTED
        from .blur import _HAVE_CV2
        from .recovery import _HAVE_SEND2TRASH

        # VideoScan availability depends on the bundled FFmpeg; report it so the
        # UI can show a clear message instead of failing mysteriously.
        try:
            from .video import ffmpeg as _vffmpeg

            video_supported = _vffmpeg.AVAILABLE
        except Exception:  # noqa: BLE001 - never let video import break init
            video_supported = False

        self._reply(
            req_id,
            {
                "version": __version__,
                "heicSupported": HEIC_SUPPORTED,
                "acceleratedBlur": _HAVE_CV2,
                "recycleBinSupported": _HAVE_SEND2TRASH,
                "videoSupported": video_supported,
            },
        )

    def _cmd_scan(self, req_id: Any, args: dict) -> None:
        if not self._require_init(req_id):
            return
        if self._scan_thread and self._scan_thread.is_alive():
            self._error(req_id, "A scan is already running")
            return

        root = args.get("root")
        if not root or not Path(root).exists():
            self._error(req_id, "Folder not found")
            return

        options = ScanOptions.from_dict(args.get("options"))
        self._cancel_event.clear()

        def worker() -> None:
            try:
                result = run_scan(
                    root=root,
                    options=options,
                    protected=self._protected,  # type: ignore[arg-type]
                    on_progress=lambda d: self._emit("scan_progress", d),
                    is_cancelled=self._cancel_event.is_set,
                )
                if result is None:
                    self._reply(req_id, {"cancelled": True})
                else:
                    self._reply(req_id, {"cancelled": False, "result": result.to_dict()})
            except Exception as exc:  # noqa: BLE001
                log.exception("Scan failed")
                self._error(req_id, f"Scan failed: {exc}")

        self._scan_thread = threading.Thread(target=worker, name="scan", daemon=True)
        self._scan_thread.start()

    def _cmd_cancel_scan(self, req_id: Any, args: dict) -> None:
        self._cancel_event.set()
        self._reply(req_id, {"cancelling": True})

    # ---- video commands ----------------------------------------------------
    def _get_video_cache(self):
        if self._video_cache is None:
            from .video.cache import VideoCache

            self._video_cache = VideoCache(self._data_dir)  # type: ignore[arg-type]
        return self._video_cache

    def _cmd_scan_videos(self, req_id: Any, args: dict) -> None:
        if not self._require_init(req_id):
            return
        if self._scan_thread and self._scan_thread.is_alive():
            self._error(req_id, "A scan is already running")
            return

        root = args.get("root")
        if not root or not Path(root).exists():
            self._error(req_id, "Folder not found")
            return

        from .settings import VideoScanOptions
        from .video import ffmpeg as vffmpeg
        from .video.pipeline import run_video_scan

        if not vffmpeg.AVAILABLE:
            self._error(
                req_id,
                "The video engine (FFmpeg) is not available. Please reinstall the "
                "app so the bundled video tools are present.",
            )
            return

        options = VideoScanOptions.from_dict(args.get("options"))
        cache = self._get_video_cache()
        self._cancel_event.clear()

        def worker() -> None:
            try:
                result = run_video_scan(
                    root=root,
                    options=options,
                    protected=self._protected,  # type: ignore[arg-type]
                    cache=cache,
                    on_progress=lambda d: self._emit("video_scan_progress", d),
                    is_cancelled=self._cancel_event.is_set,
                )
                if result is None:
                    self._reply(req_id, {"cancelled": True})
                else:
                    self._reply(req_id, {"cancelled": False, "result": result.to_dict()})
            except Exception as exc:  # noqa: BLE001
                log.exception("Video scan failed")
                self._error(req_id, f"Video scan failed: {exc}")

        self._scan_thread = threading.Thread(target=worker, name="video_scan", daemon=True)
        self._scan_thread.start()

    def _cmd_clear_video_cache(self, req_id: Any, args: dict) -> None:
        if not self._require_init(req_id):
            return
        try:
            removed = self._get_video_cache().clear()
            self._reply(req_id, {"cleared": removed})
        except Exception as exc:  # noqa: BLE001
            self._error(req_id, f"Could not clear cache: {exc}")

    def _cmd_thumbnail(self, req_id: Any, args: dict) -> None:
        if not self._require_init(req_id):
            return
        path = args["path"]
        try:
            st = Path(path).stat()
        except OSError:
            self._error(req_id, "File not found")
            return
        thumb = self._thumbs.get(  # type: ignore[union-attr]
            path,
            size_bytes=st.st_size,
            modified=st.st_mtime,
            size=int(args.get("size", 320)),
        )
        if thumb is None:
            self._error(req_id, "Could not create preview")
            return
        self._reply(req_id, {"path": thumb})

    def _cmd_delete(self, req_id: Any, args: dict) -> None:
        if not self._require_init(req_id):
            return
        paths = list(args.get("paths", []))
        mode = DeleteMode(args.get("mode", DeleteMode.RECYCLE_BIN.value))
        # Protected files are refused even if the UI asked — belt and braces.
        protected = self._protected.snapshot()  # type: ignore[union-attr]
        refused = [p for p in paths if p in protected]
        allowed = [p for p in paths if p not in protected]
        report = self._recovery.delete(allowed, mode)  # type: ignore[union-attr]
        report["refusedProtected"] = refused
        self._reply(req_id, report)

    def _cmd_list_recovery(self, req_id: Any, args: dict) -> None:
        if not self._require_init(req_id):
            return
        self._reply(req_id, {"items": self._recovery.list_items()})  # type: ignore[union-attr]

    def _cmd_restore(self, req_id: Any, args: dict) -> None:
        if not self._require_init(req_id):
            return
        self._reply(req_id, self._recovery.restore(list(args.get("ids", []))))  # type: ignore[union-attr]

    def _cmd_restore_all(self, req_id: Any, args: dict) -> None:
        if not self._require_init(req_id):
            return
        self._reply(req_id, self._recovery.restore_all())  # type: ignore[union-attr]

    def _cmd_undo_last(self, req_id: Any, args: dict) -> None:
        if not self._require_init(req_id):
            return
        self._reply(req_id, self._recovery.undo_last())  # type: ignore[union-attr]

    def _cmd_permanent_delete(self, req_id: Any, args: dict) -> None:
        if not self._require_init(req_id):
            return
        self._reply(req_id, self._recovery.permanent_delete(list(args.get("ids", []))))  # type: ignore[union-attr]

    def _cmd_set_protected(self, req_id: Any, args: dict) -> None:
        if not self._require_init(req_id):
            return
        self._protected.set_protected(args["path"], bool(args.get("protected", True)))  # type: ignore[union-attr]
        self._reply(req_id, {"ok": True})

    def _cmd_list_protected(self, req_id: Any, args: dict) -> None:
        if not self._require_init(req_id):
            return
        self._reply(req_id, {"paths": self._protected.all()})  # type: ignore[union-attr]

    def _cmd_shutdown(self, req_id: Any, args: dict) -> None:
        self._cancel_event.set()
        if self._video_cache is not None:
            try:
                self._video_cache.close()
            except Exception:  # noqa: BLE001
                pass
        self._running = False
        self._reply(req_id, {"bye": True})
