# Перенос блоков MiSTer → ISE 14.7 (XST): что брать и что править

XST (ISE 14.7) понимает только **VHDL-93/200X и Verilog-2001**. SystemVerilog из
`ref/ZX-Spectrum_MISTer/rtl` нужно перевести в Verilog-2001: инструментом
[sv2v](https://github.com/zachjs/sv2v), а затем при необходимости поправить руками.
Счётчики конструкций ниже получены grep'ом по исходникам на 2026-12-01.

## Откуда брать каждый блок

| Блок | Источник | Язык | Что делать |
|---|---|---|---|
| Z80 (основной и GS) | MiSTer `rtl/T80/` (`T80pa`/`T80s` + ядро) | VHDL | как есть. `t80n` из Next не брать: там Z80N с лишними инструкциями |
| ULA, тайминги 48/128/Pentagon/**Scorpion**, INT, contention | MiSTer `rtl/ula.sv` (348 строк) | SV | sv2v; ULA+ (`palette[64]`, `hipalette` с `'{...}`) выкинуть или оставить после sv2v |
| Карта памяти, порты `#7FFD/#1FFD`, Pentagon 512/1024, Scorpion, ПЗУ, теневой монитор | MiSTer `ZX-Spectrum.sv` (топ, 1696 строк) | SV | **не портировать файл целиком**: переписать декодер в новом `machine` по образцу строк ~420–510 (`scorp`, `page_ram`, `page_rom`) |
| AY / TurboSound | **Next** `cores/zxnext/src/audio/turbosound.vhd` + `ym2149.vhd` | VHDL | взять из Next: уже работает на этой FPGA. MiSTer `turbosound.sv` тянет jt12 (FM) и HQ-фильтры, на LX16 не влезет |
| SAA1099 | MiSTer `rtl/saa1099.sv` (403 строки, 7 модулей) | SV | sv2v: 13 литералов `'{...}`, 11 подключений `.*`, `always_comb`. Альтернатива — `DivGMX/divgmx_speccy/rtl/sound/turbosound/saa1099.sv` (лицензия MVV только некоммерческая) |
| General Sound | MiSTer `rtl/gs.v` (255 строк) | Verilog-2001 | SV нет (совпадения `bit` — только комментарии). Заменить `dpram #(.ADDRWIDTH(16), .MEM_INIT_FILE("gs105b.mif"))` — это **64 КБ BRAM, весь BRAM LX16**: ПЗУ GS отдать в SRAM через `resource=`. Пересчитать `CLK_RATE` под 28 МГц |
| WD1793 (TR-DOS) | MiSTer `rtl/wd1793.sv` (912 строк) | SV | sv2v: `typedef enum`, `always_ff`, `logic`, `generate`. Ставить **`EDSK=0`** (таблицы `edsk[1992]` ×54 бит ≈ 107 Кбит BRAM). `RWMODE=0` — образ в RAM (см. ANALYSIS.md §4.7) |
| DivMMC | MiSTer `rtl/divmmc.v` (190 строк) | Verilog-2001 | как есть. Либо `divmmc.vhd` из Next, но он завязан на карту памяти Next |
| Двухпортовая RAM | MiSTer `rtl/dpram.v` | Verilog + **altsyncram** | заменить на инферируемую RAM (`rtl/board/next/ram/dpram2.vhd` из Next) |
| Клавиатура | MiSTer `rtl/keyboard.sv` | SV | **не нужна**: матрицу 8×5 уже выдают `membrane` и `ps2_keyb` в `ks1_top` |
| Видео-фреймворк, OSD, hps_io, ddram, sdram | MiSTer `sys/`, `ddram.sv`, `sdram.sv` | SV | не переносится: замена — `ks1_top` (HDMI/VGA, SRAM-арбитр) |
| Плееры TAP/TZX/PZX, snapshot, savestates, +3 (u765), +D, Dandanator, ULA+ | MiSTer | SV | на первых этапах не брать: на LX16 не влезет |

## Счётчики SV-конструкций

| Файл | Строк | Что встречается |
|---|---|---|
| `ula.sv` | 348 | `'{...}` ×2, распакованные массивы `x[N]` ×3 |
| `ym2149.sv` | 334 | `always_comb`, `'{...}` ×2, `'{default:0}`, массивы ×9 (не нужен: берём `ym2149.vhd` из Next) |
| `turbosound.sv` | 403 | `always_ff` ×2, `function`; HQ-тракт (не нужен) |
| `saa1099.sv` | 403 | `always_comb` ×2, `'{...}` ×13, `.*` ×11, массивы ×10 |
| `wd1793.sv` | 912 | `typedef enum`, `always_ff` ×2, `logic`, `generate` ×4, массивы ×18 |
| `gs.v` | 255 | SV нет; `dpram` + `.mif` |
| `divmmc.v` | 190 | SV нет |

## Процедура

```sh
# sv2v 0.0.13 установлен в %LOCALAPPDATA%\Programs\fpga-tools\sv2v\sv2v-Windows\sv2v.exe
mkdir -p rtl/machine/mister_v
sv2v ref/ZX-Spectrum_MISTer/rtl/ula.sv     > rtl/machine/mister_v/ula.v
sv2v ref/ZX-Spectrum_MISTer/rtl/saa1099.sv > rtl/machine/mister_v/saa1099.v
sv2v ref/ZX-Spectrum_MISTer/rtl/wd1793.sv  > rtl/machine/mister_v/wd1793.v
```

`EDSK` и `RWMODE` — параметры модуля, а не макросы: `-D` на них не действует. Задавать их
при инстанцировании: `wd1793 #(.RWMODE(0), .EDSK(0)) fdc (...)`.

Пробный прогон 2026-12-01: `ula`, `saa1099`, `wd1793`, `ym2149`, `turbosound` конвертируются
без ошибок (342 / 463 / 775 / 259 / 351 строк), SV-конструкций в результате не остаётся.
Синтезируются ли они в XST, ещё не проверено (ISE 14.7 теперь стоит в WSL, см. README).

После конвертации:
1. Синтезировать каждый модуль в XST отдельно (`-top <module>`) и проверить предупреждения: инициализацию `reg`, `initial`, ширины.
2. Для BRAM с init-файлами (`$readmemh`) убедиться, что XST вывел RAMB16, а не логику.
3. Прогнать модуль в симуляции (ISim/GHDL/iverilog) и сравнить поведение с эталоном в Unreal-NG (MCP `unreal-ng`, модели `PENTAGON` / `SCORPION`).
4. Сгенерированные `.v` коммитить вместе с хэшем коммита MiSTer, из которого они получены. Править руками только их, исходный `.sv` не трогать.

## Лицензии

MiSTer ZX-Spectrum — GPL; Next FPGA — GPLv3. Ядро распространяется под GPLv3
вместе с исходниками. Код DivGMX (лицензия MVV, только некоммерческое
использование) в ядро не включаем.
