# Yakuza 6 CX Fix

Fixes the startup crash in *Yakuza 6: The Song of Life* when running in CrossOver on Apple Silicon Macs.

The game requests 8x multisampled textures, which Apple Silicon GPUs don't support, so it crashes before the title screen. This app adds a small DLL that changes those requests to 4x.

## Install

1. [Download the latest release](https://github.com/macprotips/yakuza6-cx-fix/releases/latest), unzip it, and move the app to Applications.
2. On first launch macOS will block the app. Open **System Settings › Privacy & Security** and click **Open Anyway**.
3. Quit the game, open the app, and click **Apply Fix**.
4. Click **Play**.

Requires macOS 15 or later. **Undo Fix** reverts all changes.

Not affiliated with SEGA or CodeWeavers.
