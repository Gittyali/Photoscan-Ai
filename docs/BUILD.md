# Building & Packaging PhotoPilot AI

This guide walks through building the app for Windows from a clean checkout.

> **Where things build:** The Python engine is cross-platform and can be
> developed/tested on any OS. The shippable engine binary and the Flutter
> Windows app must be built **on Windows** (PyInstaller and Flutter produce
> platform-native output).

---

## Prerequisites (Windows 10/11)

- [Flutter SDK](https://docs.flutter.dev/get-started/install/windows) 3.27 or newer, with Windows desktop enabled:
  ```
  flutter config --enable-windows-desktop
  flutter doctor            # resolve any reported issues
  ```
- **Visual Studio 2022** with the *Desktop development with C++* workload (required by Flutter for Windows).
- **Python 3.10+** (64-bit).

---

## Step 1 — Build the engine binary

```bat
cd engine
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
pip install pyinstaller

python -m pytest            :: optional but recommended
python build_engine.py      :: produces dist\photopilot_engine.exe
```

`build_engine.py` bundles NumPy, Pillow, and — when installed — OpenCV,
pillow-heif, and send2trash. The result is a single self-contained
`photopilot_engine.exe`; end users need no Python install.

> HEIC support requires `pillow-heif`; Recycle Bin support requires
> `send2trash`. Both are optional — the engine degrades gracefully (HEIC files
> are skipped, deletes fall back to the app Recovery Bin) but installing them is
> recommended for the full experience.

---

## Step 2 — Prepare the Flutter Windows runner

First time only, generate the native Windows runner into the existing project:

```bat
cd app
flutter create --platforms=windows .
flutter pub get
```

`flutter create .` adds the `windows/` folder **without** touching `lib/` or
`pubspec.yaml`.

---

## Step 3 — Run in development

You can run against the engine source tree directly (no bundling needed):

```bat
cd app
flutter run -d windows
```

At startup the app looks for a bundled `photopilot_engine.exe` next to the
executable; if it isn't found, it falls back to running
`python -m photopilot_engine` from the sibling `engine/` folder (great for
development). Ensure the engine's dependencies are importable (activate the venv,
or `pip install -r engine/requirements.txt`).

---

## Step 4 — Release build with the bundled engine

1. Copy the engine binary into the app so it ships alongside the UI:

   ```bat
   mkdir app\windows\engine
   copy engine\dist\photopilot_engine.exe app\windows\engine\photopilot_engine.exe
   ```

2. Build the release:

   ```bat
   cd app
   flutter build windows --release
   ```

   Output: `app\build\windows\x64\runner\Release\`.

3. Place the engine next to the built app executable so the app can find it:

   ```bat
   mkdir app\build\windows\x64\runner\Release\engine
   copy engine\dist\photopilot_engine.exe ^
        app\build\windows\x64\runner\Release\engine\photopilot_engine.exe
   ```

The app searches these locations (in order) for the engine:

```
<exe dir>\engine\photopilot_engine.exe
<exe dir>\data\flutter_assets\engine\photopilot_engine.exe
<exe dir>\photopilot_engine.exe
```

Ship the entire `Release\` folder (or wrap it with an installer such as Inno
Setup or MSIX).

---

## Optional — MSIX packaging

Add [`msix`](https://pub.dev/packages/msix) to `dev_dependencies` and configure
`pubspec.yaml`, then:

```bat
flutter pub run msix:create
```

Remember to include the `engine\photopilot_engine.exe` as an asset so it lands
in the package.

---

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| "The photo engine didn't start" | In dev, ensure Python deps are installed and `engine/` is a sibling of `app/`. In release, confirm `photopilot_engine.exe` sits in one of the search paths above. |
| HEIC files skipped | `pip install pillow-heif` before building the engine. |
| Deletes go to Recovery Bin instead of Recycle Bin | `pip install send2trash` before building the engine. |
| White flash on launch | Expected to be minimal; the window is shown only once Flutter is ready to paint. |
| Blur/similarity feels too aggressive or too lax | Settings → *How thorough* → adjust Blur detection / Look-alike grouping. |
