# wayland-android-emu

Run the Android emulator on a Wayland session.

The emulator's bundled Qt only ships the X11 (xcb) plugin, so it fails on
Wayland unless XWayland is used and the xcb plugin is forced. This script
checks the usual failure points and launches an AVD.

## Usage

```sh
bash emulator.sh
```

| Flag | Meaning |
| --- | --- |
| `-a NAME` | Launch a specific AVD |
| `-g MODE` | GPU mode: `auto`, `host`, `software`, `angle` |
| `-c` | Run checks only, don't launch |
| `-i` | Install missing libraries (uses sudo) |
| `-v` | Verbose emulator output |
| `-s PATH` | Set the SDK path manually |

If it still fails, try software rendering:

```sh
bash emulator.sh -g software
```

If packages fail to install on Arch, refresh the mirrors first:

```sh
sudo pacman -Syu
```
