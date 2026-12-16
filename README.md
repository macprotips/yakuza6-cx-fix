# Yakuza 6 CX Fix

A small native macOS utility for the Yakuza 6 startup crash under CrossOver and DXMT.

## Download

1. Download **Yakuza-6-CX-Fix-v1.0.zip** from the [latest release](https://github.com/macprotips/yakuza6-cx-fix/releases/latest) and double-click it to unzip.
2. Move **Yakuza 6 CX Fix.app** to Applications (optional).
3. The app is not notarized by Apple, so the first launch is blocked. Double-click it, click **Done**, then open **System Settings › Privacy & Security**, scroll down and click **Open Anyway**. You only need to do this once.

   Or, in Terminal: `xattr -dr com.apple.quarantine "/Applications/Yakuza 6 CX Fix.app"`

Works on Apple Silicon and Intel Macs, macOS 13 or later.

## Use

1. Open **Yakuza 6 CX Fix.app**.
2. The app finds Steam installations in CrossOver bottles and external Steam libraries. If necessary, choose the folder containing `Yakuza6.exe`, or the executable itself.
3. Select the Intel CrossOver bottle containing Steam, then click **Apply Fix**. Close the game first; Steam can remain open.
4. Click **Play**. **Undo Fix** restores the original DLL and game-specific override.

The **Choose…** menu beside the game offers **Find Game Automatically** and **Choose Game Manually…**. **Options** contains CrossOver app and bottle folder selection. The game header reads its icon from your installed copy of Yakuza 6. You can move the app to any folder, including Applications.

## Scope

Tested with Apple M3 Max, macOS 27.2.1, CrossOver Preview 20261211, and DXMT `v0.80-477-gd7e6a00b`. The original workaround reached gameplay. The app supports Intel CrossOver bottles; ARM64/FEX/CrossArchitecture bottles have not been validated. The Mac utility is a universal ARM64/Intel binary with a macOS 13 minimum; the game's Rosetta AVX requirements generally require macOS 15 or later on Apple Silicon.

Apply Fix adds a local `dinput8.dll` and sets only `HKCU\Software\Wine\AppDefaults\Yakuza6.exe\DllOverrides\dinput8` to `native,builtin` in the chosen bottle. The DLL changes 8-sample texture requests to 4 samples. Existing DLLs and the previous override are backed up in `~/Library/Application Support/Yakuza6Fix/Backups`. Changed files and overrides are checked before restoring, so newer modifications are not silently overwritten.

Play starts Steam and launches the game with DXMT, MSync, AVX advertising and the proper Steam App ID. It does not change other games' graphics settings, game executables, saves, or CrossOver application files. Steam Cloud continues to behave normally. Normal Steam Play also uses the installed DLL override; keep the bottle on DXMT to use the tested graphics backend.

No game files, Steam credentials, CrossOver libraries, or game assets are distributed with this app. The icon uses the image supplied for this project.

## Build

Requires Xcode command-line tools and `x86_64-w64-mingw32-gcc` (e.g. Homebrew mingw-w64).

```sh
./build.sh
```

The app is built beside this source directory. Build products are universal; no third-party Mac runtime is required. To regenerate the icon:

```sh
swift Tools/MakeIcon.swift /tmp/Y6Icon.iconset Resources/Fighter.jpg
iconutil -c icns /tmp/Y6Icon.iconset -o Resources/AppIcon.icns
./build.sh
```

This build has a local ad-hoc code signature. It is not Apple notarized. Public distribution without the macOS unverified-developer prompt requires a Developer ID certificate and notarization; no security setting was disabled for this project.

## Checks

Run the isolated installer tests:

```sh
../'Yakuza 6 CX Fix.app'/Contents/MacOS/Yakuza6Fix --self-test
```

They cover existing-file backup, repeat application, registry restoration, rollback after failure, running-game protection, newer-file protection, multi-bottle ownership, external Steam path resolution, and manual executable validation. The native app’s Apply Fix, Undo Fix, and reapply actions also passed against the actual Steam-2 bottle and game installation. The Windows DLL was tested in the real CrossOver environment: a requested 8-sample texture was created as 4 samples without an enabling environment variable, and DirectInput forwarding succeeded.
