# Контракт `machine`

`rtl/board/ks1_top.vhd` — это `zxnext_top_issue2.vhd` из Next, где вместо
`entity work.zxnext` подставлена `entity work.machine`. Поэтому любая машина
(тестовая, Pentagon, Scorpion) обязана:

- иметь **ровно тот же список портов**, что `entity zxnext` (имена, направления, типы).
  Проверка: `python -I tools/check_machine_ports.py`. `tools/build.sh` запускает её сам;
- принимать generics `g_machine_id … g_video_inc`. Свои generics добавлять можно, но только со значениями по умолчанию.

## Что делает оболочка за машину

| Сигналы | Поведение `ks1_top` |
|---|---|
| `i_CLK_28/14/7`, `i_CLK_28_n` | PLL Next, 28 МГц ± (видеорежим `o_VIDEO_MODE`). Режим 0 — стандартный |
| `i_RESET` | power-on и soft/hard reset держатся много тактов |
| `o_RESET_HARD` (1 такт) | **перезагрузка FPGA в корку Next (слот 1)** через `flashboot` — так альт-корка выходит в меню |
| `o_FLASH_BOOT` + `o_CORE_ID` | загрузить другой слот flash (0..31) |
| `o_RAM_A_*` | SRAM порт A: чтение/запись, высший приоритет, один цикл 28 МГц на запрос (`REQ=1` на фронте). Данные чтения в `i_RAM_A_DI` после регистрации |
| `o_RAM_B_*` | SRAM порт B: только чтение, запрос — **переключение** `REQ_T`, обслуживается в свободный такт. Задержка до данных ≈ 2 такта 28 МГц |
| `o_RAM_x_ADDR(20:0)` | линейный адрес байта в 2 МБ. 16K-страница `N` из `core.cfg` = адрес `N*16384` |
| `o_RGB`, `o_RGB_HS_n/VS_n/BK_n` | 9 бит RGB333 в домене `i_CLK_14`, идут в scandoubler (VGA) |
| `o_HDMI_PIXEL`, `o_HDMI_LOCK`, `o_MACHINE_TIMING` | HDMI 720×576@50 из окна 360×288; `hdmi_pll` подстраивает пиксельную частоту под кадр (`1XX` Pentagon, `01X` 128K, `00X` 48K/Scorpion) |
| `o_AUDIO_L/R` (13 бит) | sigma-delta на jack (используются 12 младших бит) и PCM в HDMI |
| `o_AUDIO_EAR`, `o_AUDIO_SPEAKER_*` | внутренний динамик |
| `o_KBD_ROW` → `i_KBD_COL` | матрица 8×5 (мембрана + PS/2), `i_SPKEY_FUNCTION(10:1)` = F1…F10 |
| `o_SPI_*`, `i_SPI_SD_MISO` | SD-карта (SS0/SS1) и flash; синхронно с `i_CLK_CPU` |

Порт A сейчас отдан CPU (включая ОЗУ/ПЗУ DivMMC); GS, видео и WD1793 придётся мультиплексировать внутри машины
(порт B — видео, порт A — арбитр CPU/GS/WD).

## Машины

| Файл | Список исходников | Статус |
|---|---|---|
| `machine_testpattern.vhd` | `syn/machines/testpattern.files` | этап 0: тайминги Pentagon, ZX-экран из SRAM (страница 10), бордюр/писк по клавишам, F1 — выход в Next |
| `machine_pentagon.vhd` | `syn/machines/pentagon.files` | этап 1: Pentagon 512 (T80pa из MiSTer, `zxula_timing` Next в режиме Pentagon), 7FFD, Kempston, TurboSound Next, DivMMC (`divmmc.vhd` + `spi_master.vhd` Next, SPI на `CLK_CPU` 7 МГц), Z-Controller, мышь Kempston, I2C Next, турбо 7/14 МГц, SAA1099 (`saa1099.vhd`), General Sound 1 МБ (`gs.vhd`, ПЗУ GS — страницы 5..6, ОЗУ GS — 64..127), ULA+, Covox/Soundrive, часы Gluk (`gluk_rtc.vhd`). SRAM: ROM — страницы 0..3, esxDOS — 4, RAM 512K — 32..63, ОЗУ DivMMC — 8..15; экран читается через порт B |
