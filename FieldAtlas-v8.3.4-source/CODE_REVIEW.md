# FieldAtlas v8.5.2 code review

## Changes made

- Added an optional FastAPI + SQLite backend with operator registration, phone/ESP32 device registration, API-key-authenticated survey sync, history endpoints, and browser 2D/perspective-3D visualizers.
- Added a non-blocking Flutter sync hook with a persistent phone device ID. It is disabled unless `FIELDATLAS_BACKEND_URL` and `FIELDATLAS_DEVICE_API_KEY` are supplied at build time.
- Bumped the Android app to version `8.5.2+852`, added Android internet permission for the opt-in sync path, and added a compile-time locked backend URL mode for production APKs.

- Fixed `FieldAtlasVolumeVisualizer` retaining the first `volume` forever; it now refreshes when its parent supplies a different volume.
- Replaced the Android plugin's stale template test, which expected an unsupported `getPlatformVersion` method, with a check for the documented unknown-method behavior.
- Added Android library Gradle configuration and plugin registration needed to compile the local Bluetooth plugin.
- Added API-aware parcelable extraction for Bluetooth discovery broadcasts so Android 13-only APIs are not called unconditionally on older releases.
- Added GitHub Actions checks for Dart formatting, analysis, Flutter tests, Android plugin unit tests, and a debug APK build. Source-root detection supports either repository-root files or the source folder nested under `FieldAtlas-v8.3.4-source/`.
- Formatted the app visualizer and Bluetooth plugin Dart files to match CI formatting checks.
- Applied the Kotlin Android plugin in the app module and aligned the Bluetooth plugin's Kotlin bytecode target with Java 17 to match Java compilation.
- Added the missing scalable Android launcher icon referenced by the app manifest.
- Updated the active `SurveyPainter` 3D surface. It now draws a denser bilinear surface with height varying at each mesh corner and no internal white subdivision strokes, removing artificial gaps between color patches.
- Kept the survey filters active during 3D interpolation. A patch is interpolated only when all four measured corners pass the selected filter; empty and filtered-out cells remain blank. Added a focused test and Settings explanation for this behavior.
- Included repository ignore rules, GitHub upload/build instructions, and the Gradle wrapper.

## Findings that still need follow-up

1. **Bluetooth permission/discovery flow is inconsistent.** `scanDevices` checks both `BLUETOOTH_SCAN` and `ACCESS_FINE_LOCATION` on every Android version, then requests permission and immediately returns an error instead of continuing. The app manifest declares location only through API 30 and declares `BLUETOOTH_SCAN` with `neverForLocation`. Discovery can fail on Android 12+ and needs implementation/device verification; the app currently lists paired devices and does not call discovery.
2. **Concurrent native reads can corrupt input.** `read` and `readLine` start separate threads against the same Bluetooth input stream. `readLine` also shares a mutable buffer. Serialize reads through one reader or reject overlapping calls.
3. **Activity detach can leave native calls unresolved.** Worker callbacks use nullable `activity?.runOnUiThread`; if the Activity detaches first, the method result may never complete. Engine detach also does not close the Bluetooth socket and streams.
4. **The advertised connection timeout is ignored.** Dart passes `timeoutMs`, but native `connect` does not read it and calls blocking `BluetoothSocket.connect()` without enforcing the requested duration.
5. **Release signing is development-only.** `android/app/build.gradle.kts` signs release builds with the debug key. Do not distribute release APK/AABs or publish to an app store until a private release keystore and protected signing configuration are installed.
6. **Firmware is incomplete in the supplied source.** Only one display header is present. There is no Arduino/PlatformIO project or board/library manifest, so firmware compilation and hardware protocol compatibility cannot be tested from this bundle.
7. **Flutter tests are not confirmed passing in this sandbox.** The focused SurveyPainter test and earlier suite attempts both crashed while loading tests because `flutter_tester` exited with signal 11 on this ARM64 sandbox running the x64 Flutter SDK under FEX. This is an execution-environment crash, not an observed assertion failure. GitHub Actions on its hosted runner must confirm the suite.

## Validation status

- App `flutter analyze --fatal-infos`: passed after the 3D painter and Settings changes, no issues.
- App Dart format check (`lib test`): passed after the final Settings text; 11 files, 0 changed.
- Bluetooth plugin Dart analysis and formatting: passed, no issues; the plugin has no `test/` directory.
- Android Bluetooth plugin Gradle unit-test task (`:bluetooth_serial_android:testDebugUnitTest`): passed.
- `flutter build apk --debug`: passed after the final 3D painter and Settings changes. The APK is generated at `field_atlas_flutter/build/app/outputs/flutter-apk/app-debug.apk`.
- Flutter tests: not verified in this ARM64/FEX sandbox because the test process crashed before running assertions.
- GitHub Actions itself has not yet run; verify a green hosted Actions run after uploading.
- Bluetooth hardware/device behavior and firmware compilation still require their respective source/hardware.
