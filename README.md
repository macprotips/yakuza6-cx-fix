# Yakuza 6 CX Fix

Fixes the startup crash in *Yakuza 6: The Song of Life* (Steam) when running under CrossOver with the DXMT graphics backend on Apple Silicon Macs.

**[Download the latest release](https://github.com/macprotips/yakuza6-cx-fix/releases/latest)**

## The problem

At startup the game creates several render targets with 8x multisampling. Apple Silicon GPUs support at most 4 samples per pixel, so DXMT rejects the request (`E_INVALIDARG`). The game does not check for the failure and dereferences the missing texture, crashing before the title screen. Lowering the in-game anti-aliasing setting does not help. D3DMetal also crashes at startup.

## The fix

The app installs a small `dinput8.dll` in the game folder, which the game loads at startup. It intercepts `ID3D11Device::CreateTexture2D` and changes 8-sample requests to 4 samples. All other textures and all DirectInput calls pass through unchanged. The only visual effect is 4x instead of 8x multisampling on those buffers.

## Requirements

- Apple Silicon Mac, macOS 15 or later (needed for Rosetta's AVX support)
- CrossOver, with Steam and Yakuza 6 installed in a 64-bit Windows bottle
- Bottle graphics set to DXMT

## Install

1. Download `Yakuza-6-CX-Fix-v1.0.zip` from [Releases](https://github.com/macprotips/yakuza6-cx-fix/releases/latest), unzip it, and move the app to Applications.
2. The app is not notarized by Apple, so macOS blocks the first launch. Open **System Settings › Privacy & Security** and click **Open Anyway**.
3. Quit the game. Open the app, check the game and bottle it found (or use **Choose…**), and click **Apply Fix**.
4. Click **Play**, or launch the game from Steam as usual.

**Play** starts Steam in the bottle with DXMT, MSync and AVX advertising enabled.

## What it changes

- Adds `dinput8.dll` to the game folder. An existing `dinput8.dll` is backed up first.
- Sets `HKCU\Software\Wine\AppDefaults\Yakuza6.exe\DllOverrides\dinput8` to `native,builtin` in the selected bottle only.
- The DLL writes a short log, `y6-d3d-probe.log`, to the game folder.

Backups go to `~/Library/Application Support/Yakuza6Fix/Backups`. **Undo Fix** restores the original DLL and registry value, and will not overwrite files that have changed since the fix was applied. The game executable, saves, other games and CrossOver itself are never modified.

## Tested with

| | |
|---|---|
| Mac | M3 Max, macOS 27.2.1 |
| CrossOver | Preview 20261211 |
| DXMT | v0.80-477-gd7e6a00b |
| Yakuza 6 | Steam build 6760571 |

Confirmed through to gameplay. Not yet tested: ARM64 bottles, D3DMetal, full campaign and minigames.

## Building from source

Requires Xcode Command Line Tools and mingw-w64 (`brew install mingw-w64`).

```sh
./build.sh
```

The app is written to the parent directory as a universal binary with an ad-hoc signature. To run the installer self-tests:

```sh
"../Yakuza 6 CX Fix.app/Contents/MacOS/Yakuza6Fix" --self-test
```

## Related

- [3Shain/dxmt#244](https://github.com/3Shain/dxmt/issues/244): another game that requires 8-sample textures
- [3Shain/dxmt#253](https://github.com/3Shain/dxmt/issues/253): earlier Yakuza 6 crash report

Not affiliated with SEGA, CodeWeavers or the DXMT project. No game files are included.
