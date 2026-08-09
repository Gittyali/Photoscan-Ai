# PhotoPilot AI

**Clean up and organize large photo libraries — completely offline.**

PhotoPilot AI is a Windows desktop app that finds exact duplicates, blurry
shots, and visually similar look-alikes in your photo collection, recommends
what to remove, and frees up storage — **without ever sending a single image off
your computer.** No cloud, no accounts, no AI API keys, no internet required.

<p align="center"><em>Privacy first. Everything runs locally.</em></p>

---

## ⬇️ Download the ready-to-run app (no coding needed)

A finished Windows build is produced automatically in the cloud on every update.

1. Open the **[Releases page](https://github.com/gittyali/photoscan-ai/releases)**.
2. Under **"PhotoPilot AI — Windows (latest build)"**, download either:
   - **`PhotoPilotAI-Setup.exe`** — run it to install (adds Start Menu & desktop
     shortcuts; no admin rights required), **or**
   - **`PhotoPilotAI-Windows-Portable.zip`** — unzip anywhere and double-click
     `photopilot_ai.exe`.

> If the build is still running, check the **Actions** tab for progress — the
> download appears when the green check mark shows.

The rest of this document is for developers who want to build from source.

## Two areas: Photo Scan & Video Scan

The app has two top-level areas you switch between from the title bar:

- **Photo Scan** — exact duplicates, blurry shots, and similar look-alikes (below).
- **Video Scan** — the same idea for videos: pick a folder (optionally including
  subfolders, off by default), and get a responsive grid of video cards with
  duration, resolution, size and format. **Hover a card to preview it** — the
  cursor scrubs through the timeline (left = start, right = end) and, after a
  moment, plays a live looping preview with **audio and volume controls**.
  Double-click for a full built-in viewer with a keyboard-first review flow
  (Previous · Keep · Delete · Next). Find **duplicate**, **similar**, **blurry**,
  **short**, and **large** videos; deletes go to the **Windows Recycle Bin**.
  Everything is analysed locally with a bundled FFmpeg — nothing is uploaded.

## Highlights

- 🔒 **100% offline & private** — images and videos are analysed on your machine and never uploaded.
- 🖼️ **Handles big libraries** — designed for 10,000+ photos across nested subfolders.
- ⚡ **Never freezes** — heavy work runs in a multi-process engine; the UI stays smooth.
- 🎯 **Three kinds of cleanup**
  - **Exact duplicates** — byte-identical copies; best copy auto-kept, rest pre-selected.
  - **Blurry photos** — flagged for review; you decide.
  - **Similar look-alikes** — burst shots, messenger re-compressions, slight edits; grouped, never auto-deleted.
- ♻️ **Nothing is lost** — deletes go to the Windows Recycle Bin or an in-app Recovery Bin, with Restore, Restore All, and Undo.
- 🛡️ **Protected photos** — mark any photo as protected and it will never be auto-selected for deletion.
- 🎨 **Modern, minimal UI** — Windows 11 / Fluent-inspired, light & dark, fully responsive.
- 🧩 **Formats** — JPG, JPEG, PNG, WEBP, BMP, HEIC/HEIF.

## Screens

Home → Scan (live progress) → Dashboard → Review (Duplicates / Blurry / Similar)
→ Recovery Bin → Settings. See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)
for the full flow.

---

## How it works (architecture in one paragraph)

PhotoPilot AI is two cooperating parts: a **Flutter** desktop front-end for the
UI, and a **Python computer-vision engine** that does all the heavy lifting
(file walking, hashing, blur detection, similarity grouping, thumbnails,
deletion, and recovery). They talk over a simple newline-delimited JSON protocol
on standard input/output — no network sockets, no ports. The engine ships as a
single bundled executable, so end users never install Python. Full details in
[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

```
┌─────────────────────────┐   JSON lines over stdio    ┌──────────────────────────┐
│  Flutter UI (Dart)      │  ───────────────────────▶  │  Python CV engine        │
│  windows desktop app    │   commands (scan, delete…) │  OpenCV · NumPy · Pillow │
│  Riverpod · window_mgr  │  ◀───────────────────────  │  multiprocessing pool    │
└─────────────────────────┘   replies + progress events └──────────────────────────┘
```

---

## Repository layout

```
Photoscan-Ai/
├── app/            Flutter Windows desktop application (UI)
│   └── lib/        core/ · engine/ · data/ · state/ · features/
├── engine/         Python computer-vision engine (all local processing)
│   └── photopilot_engine/
├── docs/           Architecture & build documentation
└── README.md
```

---

## Building & running

> The engine is developed and tested cross-platform (Python 3.10+). The Flutter
> UI targets **Windows 10/11**. Build the Windows app on a Windows machine with
> Flutter installed.

### 1. The Python engine

```bash
cd engine
pip install -r requirements.txt        # numpy, Pillow, + optional cv2/heic/send2trash
python -m pytest                        # run the test suite
python -m photopilot_engine             # runs the JSON stdio server (used by the app)
```

Build the distributable single-file binary (run on Windows for a Windows build):

```bash
pip install pyinstaller
python build_engine.py                  # → dist/photopilot_engine.exe
```

### 2. The Flutter app

```bash
cd app
flutter create --platforms=windows .    # generate the Windows runner (first time only)
flutter pub get
flutter run -d windows                   # dev run (uses the engine from ../engine)
```

For a release build, place the bundled engine next to the app and build:

```bash
# after `python build_engine.py`
copy engine\dist\photopilot_engine.exe app\windows\engine\photopilot_engine.exe
cd app
flutter build windows --release
# bundle app\windows\engine\photopilot_engine.exe alongside the built .exe under build\windows\runner\Release\engine\
```

See [`docs/BUILD.md`](docs/BUILD.md) for the full, step-by-step packaging guide.

---

## Privacy

PhotoPilot AI makes **no network requests**. There are no analytics, no
telemetry, and no external services. The engine reads your images, writes small
thumbnails to a local cache, and (only when you ask) moves files to the Recycle
Bin or the app Recovery Bin. That's it.

## License

Provided as-is for the project owner. Add a license of your choice before
distribution.
