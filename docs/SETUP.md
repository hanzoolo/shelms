# SHELMS — Workstation Setup (Android Studio)

How this project is built and run on the owner's machine (Arch Linux).
Android Studio is the IDE; Flutter does the building.

## What's installed

| Piece | Where |
|---|---|
| Flutter SDK (stable) | `~/development/flutter` (on `PATH`) |
| Android Studio | `/opt/android-studio`, launched with `android-studio` |
| Android SDK | `~/Android/Sdk` (build-tools, platforms, cmdline-tools, emulator) |
| JDK | Android Studio's bundled JBR; Gradle uses it through Flutter |

`android/local.properties` records the SDK and Flutter paths. It is machine-specific and git-ignored.

## One-time setup

1. **Flutter plugin.** In Android Studio go to *Settings → Plugins → Marketplace*, search **Flutter**, install it (Dart comes with it), then restart.
2. **Flutter SDK path.** Under *Settings → Languages & Frameworks → Flutter*, set it to `~/development/flutter`.
3. **`ANDROID_HOME`.** The permission check in `CLAUDE.md` needs it. In fish:
   ```fish
   set -Ux ANDROID_HOME ~/Android/Sdk
   ```
4. **Android licenses.** Run `flutter doctor --android-licenses` if `flutter doctor` asks for it.
5. **Check:** `flutter doctor -v`. You want ✓ for Flutter and the Android toolchain. Ignore the ✗ for Chrome; it only matters for web, which SHELMS doesn't target. This Flutter version no longer lists Android Studio in `doctor`, so check the plugin under *Settings → Plugins → Installed*.

## Opening the project

Use *File → Open → `~/development/shelms`*. Open the **project root**, not the `android/` folder. Opening the root gives you Flutter run configs, hot reload, and Dart analysis. Opening `android/` treats it as a plain Gradle project.

If you need to edit Gradle or Kotlin (rare), use *Tools → Flutter → Open Android module in Android Studio*.

## Devices

**Real phone (required for each milestone's manual check, see SPEC §9):**
1. On the phone: *Settings → About phone*, tap *Build number* 7 times. Then go to *Developer options* and turn on **USB debugging**.
2. Plug it in by USB and accept the "Allow USB debugging" prompt on the phone.
3. `adb devices` should list it as `device`, not `unauthorized`. It also shows up in Android Studio's device dropdown.

**Emulator (optional, quick UI checks):** create one in *Device Manager*, e.g. a Pixel with a recent API image. KVM is available, so it runs at full speed. An emulator doesn't count for the airplane-mode Definition of Done; use a real phone for that.

## Everyday commands

```bash
flutter run                    # debug build on the selected device (hot reload: r, restart: R)
flutter analyze
flutter test
flutter build apk --release    # output: build/app/outputs/flutter-apk/app-release.apk
```

Permission check after every dependency change: see *Commands* in `CLAUDE.md`.

## Notes

- `flutter create` was run with `--platforms=android`, so the project has no `ios/`, `web/` or desktop folders. That matches D1.
- Gradle's heap is capped at `-Xmx3G -XX:MaxMetaspaceSize=1G` in `android/gradle.properties` (the Flutter template asks for 8G + 4G). The laptop has 16 GB, and Android Studio (4G), Gradle, the Kotlin daemon and an emulator have to fit in it together.
- The application id is `io.github.hanzoolo.shelms` (`android/app/build.gradle.kts`). Don't change it after a build has been installed on someone's phone, because Android would treat it as a different app.
