# Corsair: macOS App

What the [Windows app](windows.md) does, `apps/corsair/macos/` does on a Mac with macOS 12 or newer, for Apple and Intel processors. It is Flutter's template without the tests and the sandbox, with `SoundPlayer.swift`, `MusicPlayer.swift`, `PicturePicker.swift`, and `WindowControls.swift` on the same channels. Another brand changes the icon, `AppInfo.xcconfig`, and the names in `Runner.xcodeproj`. What differs:

- **Run it** with [Xcode](https://apps.apple.com/app/xcode/id497799835): `flutter run -d macos --release` in `apps/corsair`. `flutter build macos` makes `build/macos/Build/Products/Release/Corsair.app`.
- **Not signed by a developer**: macOS opens it at once where it was built. A downloaded copy opens only after **System Settings > Privacy & Security > Open Anyway**. Avoiding that takes a paid Apple developer account.
- **On the device**: `~/Library/Application Support/Realm/corsair`, which only its owner can open, and own songs next to it in `corsair-music`. The session is there as it is, because the keychain would ask again after each new build that is not signed. macOS asks once before the app may use Downloads.
- **Fullscreen** is that of macOS: Control + Command + F, the green button, or the menu. So the window tells `AppWindow` when it changes (`fullscreenChanged`). Only the app keeps it for the next start; the window is not `isRestorable`, so that macOS does not bring back a state of its own.
- **Touchpad**: outside a browser, two fingers are no wheel. Whatever listens for a wheel uses `WheelListener`.
- **CI**: [`macos_app.yml`](../../../.github/workflows/macos_app.yml) tests it after a merge that can change it, and its `paths` say when. It blocks no PR, because GitHub often has no Mac free. After such a merge, look at its run, and fix a failure on `develop` in a new PR. It runs `integration_test/` and `scripts/test_macos_app.sh`, and keeps screenshots in the artifact `macos`.
