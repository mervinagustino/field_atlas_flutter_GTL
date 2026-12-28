# FieldAtlas v8.5.2

FieldAtlas is an Android Flutter companion app for Field Atlas ESP32 scanners. This repository contains the Flutter application, a local Classic Bluetooth SPP plugin, and one TFT display header file.

## Repository layout

- `field_atlas_flutter/` — Flutter app, Dart tests, and Android project.
- `packages/bluetooth_serial_android/` — local Android Classic Bluetooth serial plugin.
- `firmware8.3.4/` — display header only; the complete Arduino/PlatformIO firmware project is not included.
- `backend/` — optional FastAPI + SQLite service for operator registration, device-authenticated survey sync, history, and browser 2D/3D visualization.
- `.github/workflows/ci.yml` — formatting, analysis, tests, and Android debug APK build on pushes and pull requests.

## Optional remote survey backend

The Android app still saves locally first. To enable remote tracking, install `backend/` with `./install.sh` and start it with `./start.sh` (or use the Windows `.bat` files). Register the operator and phone device in the dashboard, then build the app with `FIELDATLAS_BACKEND_URL` and `FIELDATLAS_DEVICE_API_KEY` Dart defines. For a production APK where operators cannot edit or see the URL field, add `--dart-define=FIELDATLAS_LOCK_BACKEND_URL=true`. The URL is hidden from the normal UI but is not a cryptographic secret; APK contents can be inspected. The app uploads saved sessions in the background; a backend outage never blocks local saving. See `backend/README.md` for the complete setup.

Production build example:

```bash
cd field_atlas_flutter
flutter build apk --release \\
  --dart-define=FIELDATLAS_BACKEND_URL=http://YOUR_SERVER:8000 \\
  --dart-define=FIELDATLAS_LOCK_BACKEND_URL=true
```

## Build locally

Install Flutter, Android SDK platform/build-tools, and Java 17 or newer. From the repository root, run:

```bash
cd field_atlas_flutter
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
flutter build apk --debug
```

The APK is written to `field_atlas_flutter/build/app/outputs/flutter-apk/app-debug.apk`. The repository includes the Gradle wrapper. If a checkout omits the wrapper scripts, run `gradle wrapper --gradle-version 9.5.0` from `field_atlas_flutter/android`.

The app resolves `bluetooth_serial_android` from the sibling `packages/` directory through a path dependency override. Keep that directory in the repository when building the app.

## 3D survey surface

The 3D Survey painter now blends color and surface height across smaller bilinear patches without drawing white subdivision seams. It interpolates only where all four measured cells in a patch pass the active filter. Missing cells and cells hidden by a filter remain blank; this avoids filling unsupported scan gaps. The height map is still a visualization of recorded response or calibrated estimates, not a validated underground object reconstruction or guaranteed depth measurement.

## GitHub upload

Create a repository, extract this source bundle, and push the project files. Put the contents of `FieldAtlas-v8.3.4-source/` at the repository root for the simplest layout. The CI workflow also detects the folder when it remains nested. Do not upload the ZIP as the only file.

GitHub Actions runs formatting, analysis, Flutter tests, Android plugin unit tests, and an Android debug APK build. The workflow uploads the APK as a 14-day artifact after a successful run.

## Current validation

App analysis passed after the 3D painter update, and `flutter build apk --debug` succeeded. The Bluetooth plugin's analysis, formatting, and Android Gradle unit tests passed. Flutter tests could not be confirmed because `flutter_tester` crashed with signal 11 while loading the focused test in this ARM64/FEX sandbox. GitHub Actions must confirm the test suite on its hosted runner.

Bluetooth discovery and SPP behavior still require device testing. The firmware bundle lacks its Arduino/PlatformIO entry point, board configuration, and library manifests. The Android release build uses the debug signing key; configure a private release keystore before distributing release APKs/AABs or publishing to an app store. Do not commit keystores, passwords, API keys, or generated local SDK files.
