# Порт Pentagon / Scorpion + GS/TS/SAA на ZX Spectrum Next KS1 — разбор исходников

Исходники лежат в `ref/` (shallow clone, 2026-12-01):

| Каталог | Что это |
|---|---|
| `ref/tbblue` | Дистрибутив SD-карты Next (NextZXOS, доки). **HDL здесь нет.** Полезно: `docs/extracores/extracoresinstructions.txt` |
| `ref/ZX_Spectrum_Next_FPGA` | Исходники FPGA Next (GPLv3). KS1 = **issue 2**, `xc6slx16`, ISE |
| `ref/DivGMX` | Конфигурации MVV для DivGMX (Cyclone III/IV) |
| `ref/ZX-Spectrum_MISTer` | Корка ZX Spectrum для MiSTer (Sorgelig и др.) |

---

## 1. Главный вывод

**DivGMX как источник для «Pentagon + GS + TS + SAA» не годится, а вот MiSTer закрывает обе задачи сразу.**

### DivGMX
- `divgmx_gs`, `divgmx_sound`, `divgmx_duo` — **только бинарники `.jic`**, исходников GS в репо нет.
- `divgmx_speccy/rtl/speccy.vhd` (единственный автономный Spectrum с исходниками):
  - видео `video/sync.vhd` — **VGA 640×480@60**, INT берётся от VGA vsync → это **не Pentagon-тайминги** (нет 71680 тактов/кадр, мультиколор/демки поедут);
  - память Profi-style (`#7FFD/#1FFD/#DFFD`), ROM TR-DOS есть, но **WD1793 нет** (диски через Z-Controller/DivMMC);
  - GS в карте памяти помечен «ОТКЛЮЧЕНО».
- `divgmx_basic`, `divgmx_speccy` — это в основном **расширение для реального Спектрума через ZX-BUS**, CPU снаружи.
- Лицензия MVV — **только некоммерческое использование**.
- Что можно утащить: `sound/turbosound/saa1099.sv`, `ym2149.sv`, `zc/zcontroller.vhd`, `sound/soundrive/soundrive.vhd`. Но то же самое есть и в MiSTer/Next.

### MiSTer ZX-Spectrum (README + `ZX-Spectrum.sv`)
Всё нужное уже в одной корке:
- Pentagon 128 с **точными таймингами**, Pentagon 1024K, Profi 1024K;
- **Scorpion ZS-256** (`ARCH_SCORP`, тайминги Scorpion в `rtl/ula.sv`, Shadow Service Monitor);
- **General Sound** `rtl/gs.v` (обычный Verilog, 255 строк), 512K–2M;
- TurboSound (2×YM2149) и TurboSound-FM (`rtl/jt12`, YM2203), **SAA1099**, Covox;
- **WD1793** (TR-DOS, TRD r/w, SCL r/o), DivMMC + esxDOS, Multiface.

→ **Pentagon 512 + GS + TS + SAA и Scorpion — это одна и та же корка с разными режимами.** Делать один проект.

### Next FPGA
- `cores/zxnext/src/zxnext_top_issue2.vhd` — **готовая «плата» KS1**: PLL, SRAM, HDMI, VGA scandoubler, мембрана, PS/2, джойстики, DAC, flashboot. В конце (строка ~2283) инстанцирован `zxnext` — его и заменяем своей машиной.
- В самом Next уже есть: тайминги Pentagon (`video/zxula_timing.vhd`, с окном HDMI 360×288), маппинг Pentagon 512/1024 и Profi (NextReg `0x8F`), TurboSound 3×AY, Soundrive/Covox, DivMMC. **Нет: GS, SAA, Scorpion, WD1793.**
- Шаблон `cores/template` пустой (только `.gitkeep`).

---

## 2. Железо KS1 (из `zxnext_top_issue2.vhd`, `zxnext_pins_issue2.ucf`)

- FPGA **xc6slx16** (проект `synth-zxnext/zxnext-issue2.xise`), ISE 14.7. BRAM ≈ 64 КБ данных — **ПЗУ в BRAM не класть**.
- Клок 50 МГц (`T8`), PLL `pll/S6/system_pll.v` даёт семейство 28/14/7 МГц, отдельный `hdmi_pll.vhd`.
- SRAM **AS7C34096** (512K×8): `ram_addr_o[18:0]`, `ram_data_io[15:0]`, `ram_ce_n_o[3:0]` → 16-битная шина, 1 МБ базово / 2 МБ с расширением.
- Видео: VGA RGB333 + HDMI (TMDS из FPGA, `video/hdmi/*`, `hdmi_out_xilinx_s6`).
- Звук: `audioext_l/r`, `audioint` через `audio/dac.vhd` (sigma-delta), HDMI-аудио.
- Клавиатура: `keyb_row_o[7:0]`/`keyb_col_i[6:0]` → `input/membrane`; PS/2 → `ps2_keyb`.
- SD: `sd_cs0/1`, SPI. Flash: SPI (нужен `flashboot` для возврата в меню/перезагрузки).
- Плюс: ESP, Pi GPIO (`accel_io`), шина расширения — можно оставить в Z.

## 3. Как Next грузит альт-корки (`tbblue/docs/extracores/extracoresinstructions.txt`)

- Слоты flash 8..31, **только KS1 (Spartan-6)** — наш случай.
- SD: `/machines/<имя>/core.bit` + `core.cfg`; при старте держать **C** → меню ядер; из BASIC — `.CORE <8.3-имя>`.
- `core.cfg`:
  - `resource=FILE,PAGE` — **прошивка сама грузит файл в SRAM** с 16K-страницы PAGE. → ПЗУ Pentagon/Scorpion/GS/esxDOS грузятся так, BRAM не тратим.
  - `userfile=SUBDIR,DESC,PAGE,FLAGS,OFFSET` — пользователь выбирает файл, он грузится в SRAM (или в SRAM пишется только имя файла).
  - `config=PAGE,OFFSET` — прошивка кладёт настройки из config.ini: видеорежим, scandoubler, 50/60 Гц, PS/2 mode, scanlines, спикер, HDMI-звук + путь к корке.
- Ограничения: страницы 0..31 (первые 512K), **страницы 16, 18, 21 не использовать** (заняты прошивкой во время загрузки).

## 4. Что придётся сделать при порте из MiSTer

1. **SystemVerilog → Verilog-2001.** XST не понимает SV. Затронуто: `ZX-Spectrum.sv` (топ, всё равно переписываем), `ula.sv`, `turbosound.sv`, `ym2149.sv`, `saa1099.sv`, `wd1793.sv`, `keyboard.sv`. Конструкции в основном мелкие (`'{...}` литералы массивов, `always_comb`, `logic`). Инструмент: **sv2v** (github.com/zachjs/sv2v) + ручная правка. `gs.v`, `divmmc.v`, T80 (VHDL) — как есть.
2. **Фреймворк `sys/`** (hps_io, OSD, ascal, video_mixer) не переносится: замена — оболочка из `zxnext_top_issue2.vhd`, настройки через `config=` + горячие клавиши (F-клавиши PS/2 / NMI+клавиша на мембране).
3. **Память.** В MiSTer основная RAM — SDRAM (`sdram.sv`), GS — DDR3 через ARM (`ddram.sv`, `MEM_ADDR[20:0]`). На Next — один SRAM-арбитр со слотами (CPU, видео, GS, буфер WD1793). SRAM асинхронная ~10 нс, при 28 МГц внутри 3.5-МГц такта несколько слотов — проще SDRAM.
4. **ПЗУ GS:** в MiSTer это `dpram ADDRWIDTH=16` из `gs105b.mif` = **64 КБ BRAM — весь BRAM LX16**. Переносим в SRAM через `resource=`.
5. **Видео.** ULA MiSTer выдаёт «родные» пиксели; подключить к `video/vga/scan_convert.vhd` и `video/hdmi/hdmi_frame.vhd` Next. Тот ждёт сигналы `o_hdmi_pixel_en`/`o_hdmi_frame_lock` как у `zxula_timing.vhd` — либо адаптер, либо взять тайминг-генератор Next и добавить в него режим Scorpion (окно HDMI).
6. **Клоки.** MiSTer: `clk_sys` + `clk_56`, GS работает от 56 МГц с дробным CE (`CLK_RATE`). На Next — от 28 МГц, поправить `CLK_RATE`/делители.
7. **Диски TR-DOS.** `wd1793` в MiSTer работает в `RWMODE=1`: сектора отдаёт ARM. Варианты для Next:
   - `RWMODE=0` (образ в RAM) + загрузка TRD через `userfile=` — просто, но TRD = 640K, а `userfile` гарантирован только для первых 512K SRAM → **проверить экспериментально**; SCL/малые образы точно влезут;
   - свой загрузчик: маленькая Z80-программа в BRAM на основном CPU (FAT + выбор файла) читает образ с SD в SRAM до старта машины;
   - на первом этапе без FDC: DivMMC + esxDOS (и/или Z-Controller).
8. **Ресурсы LX16 — что выкинуть:** jt12 (FM), HQ-аудиообработку (`rtl/sound/hq_*`, ROM лимитеров огромные), savestates, TZX/PZX/tape-плееры, snap_loader, u765 (+3), +D, Dandanator, ULA+/Timex (по желанию). Оставить: 2×T80, ULA, 2×YM2149, SAA1099, GS, WD1793, DivMMC.

## 5. Карта SRAM (черновик)

| Конфигурация | Состав | Объём |
|---|---|---|
| 1 МБ (базовый KS1) | Pentagon 512 + GS 256K + ПЗУ (~200K) | ≈ 1 МБ впритык |
| 1 МБ, вариант | Pentagon 128 / Scorpion 256 + GS 512K + ПЗУ | ✓ |
| 2 МБ | Pentagon 1024 + GS 512K + ПЗУ + образ TRD 640K | ✓ |

ПЗУ: Pentagon/128+48+TR-DOS (48K–64K), Scorpion (64K), GS (32K), esxDOS (8K), GLUK (16K).

## 6. План работ

| Этап | Содержание | Оценка (вечера) |
|---|---|---|
| 0 | ISE 14.7, собрать `zxnext-issue2.xise` из исходников, прошить как альт-корку в `/machines/test` | дни |
| 1 | Оболочка (урезанный `zxnext_top_issue2`) + Pentagon 128 из MiSTer: T80 + ULA + SRAM + ПЗУ через `resource=`, мембрана/PS/2, VGA/HDMI | 2–4 недели |
| 2 | 2×AY (TurboSound), DivMMC + esxDOS, Pentagon 512/1024 | 1–2 недели |
| 3 | Режим Scorpion ZS-256 (память, тайминги, SSM) — код уже есть в MiSTer | ~неделя |
| 4 | SAA1099, затем GS (второй T80 в арбитре SRAM) | 2–4 недели |
| 5 | WD1793 / TR-DOS с загрузкой образов | 2–4 недели |

## 7. Лицензии
- Next FPGA — GPLv3; MiSTer ZX — GPL; DivGMX — некоммерческая (MVV).
- Если брать из MiSTer + Next → публиковать исходники под GPL. Код DivGMX лучше не тянуть.
