# next-KS1-core — Pentagon 512 for the ZX Spectrum Next KS1

[Русская версия](README.md) (full)

<p>
  <a href="https://ko-fi.com/marginal2k"><img src="https://ko-fi.com/img/githubbutton_sm.svg" alt="Support me on Ko-fi" height="20"></a>
</p>

An alternative core that turns the ZX Spectrum Next KS1 (issue 2) into a Pentagon, the Russian Spectrum
clone that much of the demoscene writes for. It runs TR-DOS disk images straight from the SD card and
has a pop-up manager on the **M1** button.

| | |
|---|---|
| ![M1 manager](docs/img/menu.png) | ![Disk image browser](docs/img/browser.png) |
| ![KeyJoy](docs/img/keyjoy.png) | ![Settings](docs/img/settings.png) |

## Features

- **Pentagon 128 / 512** with Pentagon timings, 3.5 / 7 / 14 MHz, ULA+
- **Sound:** TurboSound (2×AY), SAA1099, General Sound 1 MB, Covox, Soundrive
- **Disks:** esxDOS (DivMMC), or a real TR-DOS ROM with a Beta 128 controller in the FPGA and TRD, SCL,
  FDI, UDI and TD0 images, including copy-protected disks
- **Joysticks:** Kempston, Sinclair, Cursor, or any button mapped to any key; 3- and 6-button Mega Drive pads
- **Expansion port:** external cards work; tested with General Sound and NeoGS
- Kempston mouse (PS/2), real-time clock, Z-Controller, WiFi with a ZX-Uno compatible UART
- HDMI and VGA builds; only the HDMI build has been tested on hardware

## Keys

| Next | PS/2 keyboard | Action |
|---|:---:|---|
| **M1** | F9 | manager |
| **M1 + 8** | F8 | CPU speed |
| **M1 + 7** | F7 | esxDOS ↔ TR-DOS (resets the machine) |
| **M1 + 6** | F6 | 512K ↔ 128K |
| **M1 + 4** or short **Reset** | F4 | reset |
| **M1 + 1** or long **Reset** (over 1 s) | F1 | back to the Next core |
| **Drive** | F10 | NMI: esxDOS browser or TR-DOS |

The PS/2 keyboard has not been tested yet.

## Installation

You need a KS1 with the Next distribution on its SD card. TR-DOS mode also needs the Raspberry Pi
accelerator with NextPi: it feeds the disk images to the controller.

1. Copy `sdcard/machines/pentagon/` to `/machines/pentagon/` on the card.
2. Add the files that are not included here because they belong to other authors:
   - `pentagon.rom`: 64K, in the order Service, TR-DOS, 128, 48 (for example `rom/pentagon.rom` from Unreal-NG);
   - `esxmmc.bin` from [esxDOS 0.9.0](https://esxdos.org);
   - `gsauto.rom`, made from the General Sound 1.08 ROM: `python tools/make_gsauto.py gs108.rom gsauto.rom`.
3. Copy the esxDOS `SYS` and `BIN` folders to the root of the card, then add the files from `sdcard/BIN` to `BIN`.
4. Power on holding **C**, press SPACE on a free slot, choose **Pentagon 512** and flash it.
5. For TR-DOS, copy `sdcard/trdosd.py` to the card and run `.picopy trdosd.py` once in esxDOS mode, from the
   folder that holds the file. After that, insert disks from the M1 manager.

For a VGA monitor, build `core.bit` yourself: `tools/build.sh pentagon vga`.

## More

The [Russian README](README.md) has the list of tested software and the plans.
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) covers ports, registers and building (in Russian).

Based on open source code from the ZX Spectrum Next, MiSTer and other projects, see [CREDITS.md](CREDITS.md).
Licensed under GPLv3 ([LICENSE](LICENSE)); the HDMI modules by Alexey Spirkov are for non-commercial use only.

The project is free and donations are voluntary: everyone gets the same builds.
