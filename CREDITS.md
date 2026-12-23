# Авторы, источники и лицензии

Корка next-KS1-core собрана из чужих открытых модулей и собственного кода. Ниже —
всё, что взято (код), и всё, на что смотрели (документация, эмуляторы, другие проекты).
Если вы автор и что-то указано неверно — откройте issue, исправим.

Проект в целом распространяется под **GPL версии 3** (файл [LICENSE](LICENSE)), потому что
основа — модули ZX Spectrum Next под GPLv3. У отдельных файлов свои лицензии (указаны в их
заголовках и ниже); все они совместимы с GPLv3 для свободного некоммерческого распространения.
**Внимание:** HDMI-модули Алексея Спиркова разрешены только для некоммерческого использования
(как и в официальной корке Next) — продавать платы/прошивки с этой коркой без его согласия нельзя.

## Код, вошедший в корку

### ZX Spectrum Next (официальная корка), GPLv3
<https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA> (коммит b047011d…)

Alvin Albrecht, Fabio Belavenuto, Victor Trucco и другие авторы корки Next.

| Файл | Что | Изменения |
|---|---|---|
| `rtl/board/ks1_top.vhd` | топ платы (из `zxnext_top_issue2.vhd`): PLL, SRAM, видео, клавиатура, джойстики, I2C, SD | `zxnext` заменён на `machine`; арбитраж SD-карты с Raspberry Pi; автоопределение PS/2 мыши; сброс с пада |
| `rtl/board/next/pll/S6/*` | PLL, DRP (часть — сгенерированные Xilinx CoreGen обёртки, © Xilinx) | нет |
| `rtl/board/next/video/zxula_timing.vhd` | тайминги ULA (48K/128K/Pentagon) | нет |
| `rtl/board/next/video/hdmi/hdmi_frame.vhd` | кадр HDMI | нет |
| `rtl/board/next/audio/turbosound.vhd`, `dac.vhd` | TurboSound (2×AY), ЦАП | нет |
| `rtl/board/next/device/divmmc.vhd` | DivMMC (esxDOS) | нет |
| `rtl/board/next/serial/spi_master.vhd` | SPI (SD-карта) | нет |
| `rtl/board/next/input/…` | мембрана, PS/2 клавиатура, джойстики MD (`md6_joystick_connector_x2`), `emu_fnkeys` | `membrane_stick.vhd`: Sinclair/Cursor берут доп. кнопки из таблицы KeyJoy (помечено `KS1`) |
| `rtl/board/next/misc/*`, `ram/*`, `ipcore/*` | flashboot, антидребезг, двухпортовая RAM, карта KeyJoy | нет |

### Модули других авторов, пришедшие вместе с кодом Next
| Файл | Автор | Лицензия |
|---|---|---|
| `video/hdmi/hdmi.vhd`, `encoder.vhd`, `hdmidelay.vhd`, `hdmidataencoder.v` | © 2016 Alexey Spirkov (звук/инфокадры по коду Charlie Cole 2015) | **только некоммерческое использование** |
| `video/hdmi/xilinx/hdmi_out_xilinx_s6.vhd` | © 2015 Davor Jadrijevic | BSD 2-clause |
| `video/vga/scan_convert.vhd` | © 2012 d18c7db | GPLv3 |
| `audio/ym2149.vhd` | © 2005 MikeJ (fpgaarcade) | BSD-подобная |
| `input/ps2_mouse.v` | © 2006–2007 Dennis van Weeren | GPLv3 |
| `input/keyboard/ps2_iobase.vhd` | © 2010 Thiago Borges Abdnur | GPLv3 |
| `ram/dpram2.vhd` | см. заголовок файла | BSD-подобная |

### MiSTer ZX-Spectrum
<https://github.com/MiSTer-devel/ZX-Spectrum_MISTer>

| Файл | Что | Лицензия |
|---|---|---|
| `rtl/machine/t80/*` | процессор T80: © 2001–2002 Daniel Wallner, доработки TobiFlex, Sean Riddle, © 2018 Sorgelig и др. (версия из MiSTer) | BSD-подобная (OpenCores) |
| `rtl/machine/saa1099.vhd` | Philips SAA1099 — наш перевод на VHDL `saa1099.sv` (© 2016 Sorgelig; основан на SAA1099.v Miguel Angel Rodriguez Jodar и SAASound Dave Hooper) | GPLv2 или новее |

### Собственный код проекта (GPLv3)
- `rtl/machine/machine_pentagon.vhd` — машина Pentagon 512: память, порты, ULA-выход, ULA+,
  Covox/Soundrive, Kempston, мышь, Z-Controller, I2C, турбо, TR-DOS (Beta 128), регистры настройки;
- `rtl/machine/gs.vhd` — General Sound; логика портов, страниц и ЦАП повторяет CPLD
  **ZXM-GeneralSound v1.02 (Mick Laboratory)**, который в свою очередь повторяет GS от X-Trade (1997);
- `rtl/machine/fdc_wd.vhd` — WD1793 на «сырых» дорожках; `pi_spi.vhd`, `pi_uart.vhd` — связь с Raspberry Pi;
- `rtl/machine/gluk_rtc.vhd` — часы Gluk (MC146818) поверх DS1307 платы Next;
- `tools/mgr/*` — менеджер M1 (Z80): меню, настройки, KeyJoy, браузер FAT32;
- `tools/pi/trdosd.py` — демон TR-DOS на Raspberry Pi (FAT32, TRD/SCL/FDI/UDI/TD0);
- `tools/pi/*.asm` — dot-команды `.trd`, `.piterm`, `.picopy`;
- `sim/*`, `tools/*` — тестбенчи, модели SD/DS1307, генераторы тестов, скрипты сборки.

### Шрифт менеджера
**Rebound Open** из коллекции ZX Origins — © 1988–2023 Damien Guard, <https://damieng.com/zx-origins>.
Бесплатен для использования с упоминанием автора. Данные символов встроены в `tools/mgr/font6.inc`
(генерирует `tools/mgr/font6.py` из `Rebound.zip` с сайта автора; сам архив в репозиторий не входит).
Символ 127 (многоточие) и запасной шрифт в `font6.py` нарисованы нами.

## На что смотрели (код не копировался)
- **ZX-Uno / ZXDOS** — интерфейс регистров настройки #FC3B/#FD3B (MASTERCONF, COREID…);
- **desxtop** (kolnogorov, <https://github.com/kolnogorov/desxtop>, GPLv2-only) — внешний вид
  менеджера M1: полоса заголовка с полосками Spectrum, цвета тем Classic/Dark, панель полного имени,
  42 колонки шрифтом 6 точек. Код и шрифт SMART (Bob Fossil) не копировались;
- **ProfROM** (Скорпион) — идеи меню и быстрых клавиш; исходники лицензии не имеют, код не брали;
- **DivGMX** — изучался, код не использован (некоммерческая лицензия);
- **Unreal Speccy / Unreal-NG** и **Xpeccy** — сверка поведения (Pentagon 1024, #EFF7, тайминги);
- **ZX Evolution (Pentagon 1024 / ZX-Evo)** — семантика #EFF7;
- **Karabas Pro** — идея раздельных режимов esxDOS / TR-DOS;
- **NextPi** (Raspberry Pi в Next) — среда для `trdosd.py`;
- форматы образов: описания TRD, SCL, FDI, UDI, TD0 (Teledisk), Hobeta;
- «The ZX Spectrum ULA» (Chris Smith) и описание Pentagon 128 от Z.A.N. — через `zxula_timing` Next.

## Чего нет в репозитории (скачать отдельно)
Эти файлы защищены авторским правом их владельцев и не входят в проект:
- **ПЗУ Pentagon** (`pentagon.rom`, 64K: Service, TR-DOS, 128, 48) — например, из комплекта Unreal-NG;
- **esxDOS** (`esxmmc.bin`, папки SYS/BIN/TMP) — <https://www.esxdos.org>;
- **ПЗУ General Sound** 1.05a/1.08 (X-Trade) — `gsauto.rom` делается из 1.08 правкой пяти байт
  скриптом `tools/make_gsauto.py`;
- образы игр и программ.

## Инструменты
Xilinx ISE 14.7 WebPACK, GHDL, sv2v, sjasmplus, Python.
