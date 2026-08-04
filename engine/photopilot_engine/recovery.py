"""Deletion and recovery.

Nothing is ever destroyed by default. Deletion routes to one of three places:

* **Recycle Bin** — the OS Recycle Bin via ``send2trash`` (the default on
  Windows). Fully recoverable through Windows itself.
* **Recovery Bin** — an app-managed folder inside the data directory. Files are
  *moved* here and tracked in a manifest so PhotoPilot can restore them exactly
  where they came from.
* **Permanent** — actually unlink. Only used when the user explicitly confirms.

Every delete is grouped into a *batch* so "Undo last delete" can reverse an
entire operation at once. A JSON manifest records enough to restore each file.
"""

from __future__ import annotations

import json
import os
import shutil
import threading
import time
import uuid
from pathlib import Path

from .log import get_logger
from .models import DeleteMode, RecoveryItem

log = get_logger()

try:  # send2trash is optional; we degrade to the Recovery Bin without it.
    from send2trash import send2trash  # type: ignore

    _HAVE_SEND2TRASH = True
except Exception:  # noqa: BLE001
    _HAVE_SEND2TRASH = False


class RecoveryManager:
    def __init__(self, data_dir: Path) -> None:
        self._data_dir = Path(data_dir)
        self._bin_dir = self._data_dir / "recovery_bin"
        self._bin_dir.mkdir(parents=True, exist_ok=True)
        self._manifest_path = self._data_dir / "recovery_manifest.json"
        self._lock = threading.Lock()
        self._items: dict[str, RecoveryItem] = {}
        self._load()

    # ---- persistence -------------------------------------------------------
    def _load(self) -> None:
        try:
            if self._manifest_path.exists():
                raw = json.loads(self._manifest_path.read_text(encoding="utf-8"))
                for d in raw:
                    item = RecoveryItem(
                        id=d["id"],
                        original_path=d["originalPath"],
                        stored_path=d.get("storedPath"),
                        mode=d["mode"],
                        size_bytes=d.get("sizeBytes", 0),
                        deleted_at=d.get("deletedAt", 0.0),
                        batch_id=d.get("batchId", ""),
                    )
                    self._items[item.id] = item
        except Exception:  # noqa: BLE001
            self._items = {}

    def _save(self) -> None:
        try:
            data = [i.to_dict() for i in self._items.values()]
            self._manifest_path.write_text(json.dumps(data, indent=2), encoding="utf-8")
        except Exception as exc:  # noqa: BLE001
            log.error("Failed to save recovery manifest: %s", exc)

    # ---- deletion ----------------------------------------------------------
    def delete(self, paths: list[str], mode: DeleteMode) -> dict:
        """Delete a list of files as one batch. Returns a per-file report so the
        UI can show exactly what happened, including partial failures."""

        batch_id = uuid.uuid4().hex
        now = time.time()
        succeeded: list[str] = []
        failed: list[dict] = []
        freed = 0

        with self._lock:
            for path in paths:
                try:
                    size = os.path.getsize(path) if os.path.exists(path) else 0
                except OSError:
                    size = 0
                try:
                    stored = self._delete_one(path, mode, batch_id)
                except FileNotFoundError:
                    failed.append({"path": path, "reason": "File no longer exists"})
                    continue
                except PermissionError:
                    failed.append({"path": path, "reason": "Permission denied"})
                    continue
                except Exception as exc:  # noqa: BLE001
                    failed.append({"path": path, "reason": str(exc)})
                    continue

                freed += size
                succeeded.append(path)
                if mode != DeleteMode.PERMANENT:
                    item = RecoveryItem(
                        id=uuid.uuid4().hex,
                        original_path=path,
                        stored_path=stored,
                        mode=mode.value,
                        size_bytes=size,
                        deleted_at=now,
                        batch_id=batch_id,
                    )
                    self._items[item.id] = item
            self._save()

        return {
            "batchId": batch_id,
            "deleted": succeeded,
            "failed": failed,
            "freedBytes": freed,
        }

    def _delete_one(self, path: str, mode: DeleteMode, batch_id: str) -> str | None:
        if not os.path.exists(path):
            raise FileNotFoundError(path)

        if mode == DeleteMode.PERMANENT:
            os.remove(path)
            return None

        if mode == DeleteMode.RECYCLE_BIN and _HAVE_SEND2TRASH:
            send2trash(os.path.abspath(path))
            return None  # lives in the OS Recycle Bin now; we can't restore it ourselves

        # Recovery Bin (also the fallback when send2trash is unavailable): move
        # the file into our managed folder under a collision-proof name.
        dest_dir = self._bin_dir / batch_id
        dest_dir.mkdir(parents=True, exist_ok=True)
        dest = dest_dir / f"{uuid.uuid4().hex}_{os.path.basename(path)}"
        shutil.move(path, dest)
        return str(dest)

    # ---- restore -----------------------------------------------------------
    def list_items(self) -> list[dict]:
        with self._lock:
            items = sorted(self._items.values(), key=lambda i: i.deleted_at, reverse=True)
            return [i.to_dict() for i in items]

    def restore(self, ids: list[str]) -> dict:
        restored: list[str] = []
        failed: list[dict] = []
        with self._lock:
            for item_id in ids:
                item = self._items.get(item_id)
                if item is None:
                    failed.append({"id": item_id, "reason": "Not found"})
                    continue
                ok, reason = self._restore_one(item)
                if ok:
                    restored.append(item.original_path)
                    del self._items[item_id]
                else:
                    failed.append({"id": item_id, "reason": reason})
            self._save()
        return {"restored": restored, "failed": failed}

    def _restore_one(self, item: RecoveryItem) -> tuple[bool, str]:
        if item.stored_path is None:
            return False, "This file is in the Windows Recycle Bin — restore it from there"
        if not os.path.exists(item.stored_path):
            return False, "Backup copy is missing"
        try:
            os.makedirs(os.path.dirname(item.original_path), exist_ok=True)
            target = item.original_path
            # Don't clobber a file that reappeared at the original location.
            if os.path.exists(target):
                base, ext = os.path.splitext(target)
                target = f"{base} (restored){ext}"
            shutil.move(item.stored_path, target)
            return True, ""
        except Exception as exc:  # noqa: BLE001
            return False, str(exc)

    def restore_all(self) -> dict:
        with self._lock:
            ids = list(self._items.keys())
        return self.restore(ids)

    def undo_last(self) -> dict:
        """Restore every file from the most recent delete batch."""

        with self._lock:
            if not self._items:
                return {"restored": [], "failed": []}
            latest = max(self._items.values(), key=lambda i: i.deleted_at)
            batch = latest.batch_id
            ids = [i.id for i in self._items.values() if i.batch_id == batch]
        return self.restore(ids)

    def permanent_delete(self, ids: list[str]) -> dict:
        """Empty selected items from the Recovery Bin for good."""

        removed: list[str] = []
        with self._lock:
            for item_id in ids:
                item = self._items.get(item_id)
                if item is None:
                    continue
                if item.stored_path and os.path.exists(item.stored_path):
                    try:
                        os.remove(item.stored_path)
                    except OSError:
                        pass
                removed.append(item.original_path)
                del self._items[item_id]
            self._save()
        return {"removed": removed}
