# PhotoPilot AI — Engine

The local computer-vision engine. It performs **all** filesystem, CV, deletion,
recovery, and thumbnail work for the desktop app and communicates over a
newline-delimited JSON protocol on stdin/stdout. It never accesses the network.

## Modules

| Module | Responsibility |
| --- | --- |
| `__main__.py` | Entry point; wires multiprocessing and starts the protocol server. |
| `protocol.py` | JSON-lines request/response server; runs scans on a worker thread. |
| `pipeline.py` | Orchestrates a scan: walk → parallel analyse → group → summarise. |
| `scanner.py` | Recursive folder walking with format filtering. |
| `hashing.py` | SHA-256 (exact duplicates) and dHash (perceptual similarity). |
| `blur.py` | Variance-of-Laplacian blur detection (OpenCV or NumPy fallback). |
| `similarity.py` | Union-find clustering of perceptual hashes. |
| `quality.py` | Best-copy recommendation scoring. |
| `thumbnails.py` | On-demand, disk-cached thumbnail generation. |
| `recovery.py` | Recycle/Recovery Bin deletion, restore, undo, permanent delete. |
| `imageio.py` | Safe image loading (HEIC-aware, error-tolerant). |
| `settings.py` | Scan options and the protected-photo set. |
| `models.py` | Serializable data structures shared with the UI. |
| `log.py` | Stderr/file logging (never touches stdout). |

## Quick start

```bash
pip install -r requirements.txt
python -m pytest            # 6 end-to-end tests
python -m photopilot_engine # start the stdio server
```

Then drive it by writing one JSON object per line to stdin:

```json
{"id": "1", "cmd": "ping"}
{"id": "2", "cmd": "init", "args": {"dataDir": "/tmp/ppdata"}}
{"id": "3", "cmd": "scan", "args": {"root": "/path/to/photos"}}
```

## Dependencies

Required: `numpy`, `Pillow`. Optional (recommended) for the full experience:
`opencv-python-headless` (faster blur), `pillow-heif` (HEIC), `send2trash`
(Windows Recycle Bin). The engine degrades gracefully without the optional ones.

## Design notes

- The scan pool uses the **spawn** start method — it matches Windows and is safe
  to launch from the engine's scan worker thread (forking a multi-threaded
  process can deadlock).
- Workers return plain dicts and capture their own errors, so a single corrupt
  or locked file can never crash a worker or the scan.
- Images are downscaled before CV so memory stays bounded on huge libraries.
