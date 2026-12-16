# Yakuza 6 CX Fix

Fixes the startup crash in *Yakuza 6: The Song of Life* when running in CrossOver on Apple Silicon Macs.

**[Download](https://github.com/macprotips/yakuza6-cx-fix/releases/latest)**

## The problem

At startup the game requests textures with 8x multisampling. Apple Silicon GPUs support at most 4x, so the request fails, and the game crashes before reaching the title screen.

## The fix

The app adds a small `dinput8.dll` to the game folder that changes those 8x requests to 4x. Nothing else about the game is changed.

## Requirements

- Apple Silicon Mac, macOS 15 or later
- CrossOver with Steam and Yakuza 6 installed

## Install

1. Download the zip from [Releases](https://github.com/macprotips/yakuza6-cx-fix/releases/latest), unzip it, and move the app to Applications.
2. On first launch macOS will block the app. Open **System Settings › Privacy & Security** and click **Open Anyway**.
3. Quit the game, open the app, and click **Apply Fix**.
4. Click **Play**.

**Undo Fix** restores everything to how it was.

## Building

Requires Xcode Command Line Tools and mingw-w64 (`brew install mingw-w64`).

```sh
./build.sh
```

Not affiliated with SEGA or CodeWeavers.
