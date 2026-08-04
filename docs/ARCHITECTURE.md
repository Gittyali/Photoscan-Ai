# PhotoPilot AI — Architecture

This document explains how PhotoPilot AI is put together and why. It's aimed at
anyone extending the app or auditing its privacy claims.

## Goals that shaped the design

1. **Absolute privacy.** No image, hash, or metadata ever leaves the machine.
   That rules out any cloud AI API and means *all* processing is local.
2. **Scale.** Must sweep 10,000+ photos across nested folders without freezing.
3. **Robustness.** One corrupt/locked/removed file must never crash a scan.
4. **A calm, simple UI.** Users see plain language ("Looks blurry"), never
   thresholds, hashes, or model names.
5. **Reversibility.** Nothing is destroyed by default; every delete is undoable.

## The two-process model

```
        Flutter desktop app  (Dart)                 Python engine  (bundled .exe)
        ───────────────────────────                 ─────────────────────────────
        • Windows 11-style UI                        • Recursive file walking
        • Riverpod state, theming                    • SHA-256 exact-duplicate hash
        • Spawns & supervises engine   ── stdin ──▶  • Perceptual dHash + clustering
        • Streams progress to screens  ◀─ stdout ──  • Variance-of-Laplacian blur
        • Never touches the filesystem               • Thumbnails (disk-cached)
          or does CV itself                          • Delete → Recycle/Recovery Bin
                                                      • Restore / Undo / Protected set
```

**Why two processes instead of pure Dart?** Mature computer vision (OpenCV,
NumPy, Pillow, HEIC codecs) lives in the Python ecosystem and is far faster and
more reliable than re-implementing it in Dart. Isolating it in a subprocess also
means a CV crash can be recovered by the UI, and the heavy CPU work is trivially
parallelised with a process pool.

**Why stdio JSON instead of a local web server?** No open ports (nothing for
firewalls or other apps to see), no port-collision handling, simpler lifecycle,
and it reinforces the "nothing is on the network" guarantee.

### The protocol

Newline-delimited JSON. stdout carries only protocol messages; all logging goes
to stderr.

```jsonc
// UI → engine
{"id": "7", "cmd": "scan", "args": {"root": "C:/Photos", "options": {…}}}

// engine → UI  (command reply, routed by id)
{"id": "7", "ok": true, "result": {"cancelled": false, "result": {…}}}

// engine → UI  (unsolicited progress event, no id)
{"event": "scan_progress",
 "data": {"phase": "scanning", "processed": 4210, "total": 10234,
          "currentFile": "IMG_0421.JPG", "remainingSeconds": 38.2,
          "duplicatesFound": 87, "blurryFound": 33, "recoverableBytes": 734003200}}
```

Commands: `ping`, `init`, `scan`, `cancel_scan`, `thumbnail`, `delete`,
`list_recovery`, `restore`, `restore_all`, `undo_last`, `permanent_delete`,
`set_protected`, `list_protected`, `shutdown`.

A long scan runs on a worker **thread** inside the engine, so the main loop can
still receive `cancel_scan` while the scan is in flight.

## The scan pipeline

`engine/photopilot_engine/pipeline.py`

1. **Index** — walk the folder tree once (`scanner.py`), filtering to supported
   extensions and skipping unreadable directories. We now know the true total.
2. **Analyse (parallel)** — a `ThreadPoolExecutor` computes per file (threads,
   not processes: a packaged Windows app can't reliably spawn child processes,
   and the heavy steps — file reads, hashlib, Pillow decode, NumPy — release the
   GIL, so threads parallelise well):
   - SHA-256 of the raw bytes (exact duplicates),
   - perceptual dHash (similarity),
   - variance-of-Laplacian sharpness (blur),
   - dimensions.
   Each worker returns a plain dict and captures its own errors, so one bad file
   never kills a worker. Results stream back, driving live progress + ETA and
   running tallies (duplicates/blurry/recoverable) shown on the scan screen.
3. **Group** — cheap metadata passes:
   - duplicates by identical SHA-256,
   - blurry by sharpness below the chosen sensitivity threshold,
   - similar by union-find clustering over dHash Hamming distance (bucketed by
     hash bands to avoid O(n²)); exact duplicates are excluded so they aren't
     double-counted.
4. **Recommend a keeper** — `quality.py` scores each candidate by resolution,
   sharpness, and file size (protected photos always win) to pick the copy to
   keep. Duplicates pre-select the rest; similar/blurry never auto-select.

### Keeping memory bounded

Full-resolution images are never held in the UI. For CV, each image is
downscaled (longest side ≤ 1024 px) before analysis. Thumbnails are generated on
demand and cached to disk; the UI requests them lazily per viewport tile and
releases them when scrolled away (`thumbnailProvider`, `autoDispose`).

## Deletion & recovery

`engine/photopilot_engine/recovery.py`

- **Recycle Bin** (default) via `send2trash` — recoverable through Windows.
- **Recovery Bin** — files *moved* into an app-managed folder and tracked in a
  JSON manifest, restorable to their exact original path.
- **Permanent** — only on explicit confirmation.

Every delete is a *batch* (so "Undo last delete" reverses a whole operation),
and protected photos are refused at the engine even if the UI asked — defence in
depth.

## Flutter app structure

```
app/lib/
├── core/            Design system & shared widgets
│   ├── theme/       Colours, ThemeData (light/dark), typography
│   ├── constants/   App-wide constants & user-facing copy
│   ├── utils/       Formatters (bytes, durations, counts)
│   └── widgets/     WindowScaffold (custom title bar), cards, tiles, thumbnails
├── engine/          Dart side of the bridge
│   ├── engine_client.dart   Process spawn + JSON protocol multiplexing
│   └── engine_models.dart   DTOs mirroring the engine's JSON
├── data/models/     App settings model
├── state/           Riverpod providers & controllers
│   ├── app_providers.dart      engine lifecycle, recovery list, selected folder
│   ├── scan_controller.dart    scan state machine + live result mutations
│   ├── settings_controller.dart persisted preferences
│   └── thumbnail_provider.dart  lazy, memory-bounded thumbnails
└── features/        One folder per screen
    ├── root_gate     engine startup gate (splash / error / app)
    ├── home          choose folder · scan · settings
    ├── scan          live progress with ETA and running findings
    ├── dashboard     stats + review actions
    ├── duplicates    grouped, pre-selected extras, one-click delete
    ├── blurry        flat grid, user-selected
    ├── similar       grouped look-alikes, recommend best, manual review
    ├── recovery      restore / restore all / undo / permanent delete
    ├── settings      appearance, delete destination, detection, sensitivity
    └── common        reusable review scaffold, photo tile/grid, viewer, delete actions
```

**State management:** Riverpod. The engine client is a single long-lived
provider; the scan controller is a `StateNotifier` holding a small state machine
(`idle → running → complete/cancelled/error`) plus helpers that mutate the
in-memory result after a delete so the dashboard and lists update instantly
without a re-scan.

**Windowing:** `window_manager` gives a frameless window; a custom title bar
(`WindowScaffold`) provides drag-to-move and min/max/close. An in-app nested
`Navigator` sits below the title bar so it stays visible across all screens.

## Error handling philosophy

Failures are contained at the smallest scope: a bad file is recorded as a
skipped/error file and the scan continues; a failed thumbnail shows a
placeholder; a delete reports per-file success/failure; the engine dying
completes all pending requests with a friendly error and the UI offers a retry.
The app is designed so **no single file can crash it.**
