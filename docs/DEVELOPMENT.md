# next-KS1-core: для разработчиков

Сборка, симуляция, устройство ядра и журнал этапов. Для пользователя — [README](../README.md).

Альтернативная корка для **ZX Spectrum Next KS1** (issue 2, Spartan-6 xc6slx16):
Pentagon 128/512/1024 и Scorpion ZS-256 с General Sound, TurboSound и SAA1099.
Машина будет портирована из корки MiSTer ZX-Spectrum, обвязка платы взята из
официальной корки Next. Подробный разбор — [ANALYSIS.md](../ANALYSIS.md).

**Состояние: Pentagon 512 с GS, TurboSound, SAA1099, esxDOS и TR-DOS — всё проверено на железе:** Pentagon 128/512,
esxDOS 0.9.0, TR-DOS с образами через Raspberry Pi, Z-Controller, Kempston 8 бит, мышь (PS/2 напрямую),
турбо 7/14 МГц, ULA+, Covox/Soundrive, часы Gluk, General Sound, SAA1099, менеджер M1 с настройками и KeyJoy.
Ниже — журнал этапов в порядке появления.

- Этап 0: каркас и тестовая машина (`ks1test`) проверяют всю цепочку:
  сборка → слот flash → загрузка ресурса в SRAM → видео/звук/клавиатура → выход в Next.
- Этап 1: `machine_pentagon` — T80 из MiSTer, тайминги Pentagon (71680 T, INT 32 T),
  7FFD, Kempston, TurboSound (2×AY через #FFFD/#BFFD). В GHDL-симуляции машина загружается
  до меню 128K за 60 кадров, экран совпадает с Unreal-NG. Unreal-NG грузит `pentagon128k.rom`,
  где вместо «Tape Loader» стоит «TR-DOS»; кроме этого пункта экраны одинаковы.
- DivMMC (`divmmc.vhd` и `spi_master.vhd` из Next): esxDOS грузится с SD-карты Next (FAT32).
  SPI работает от `CLK_CPU` = 7 МГц (`o_CPU_SPEED = "01"`), процессор остаётся на 3,5 МГц:
  esxDOS читает сектор двумя `INIR` подряд, и на 3,5 МГц байт на стыке терялся.
- Z-Controller (#57/#77) на той же карте, мышь Kempston (#FBDF/#FFDF/#FADF), I2C Next (#103B/#113B) для RTC.
- Мышь: разъём PS/2 один; после включения `ks1_top` сам определяет, что в нём (мышь отвечает на сброс
  `FA AA 00`, клавиатура — `FA AA`). С клавиатурой мышь ищется на разветвителе, как в Next.
- Турбо: F8 (или **M1 + 8** на клавиатуре KS1) переключает 3,5 → 7 → 14 МГц;
  #EFF7 бит 4 = 1 (как на Pentagon 1024 / ZX-Evo) принудительно даёт 3,5 МГц, 0 — скорость по F8. `CLK_CPU` (только для SPI)
  всегда вдвое быстрее процессора, байт SPI = 8 T на любой скорости. INT — 32 T на любой скорости.
  На 14 МГц каждое чтение памяти идёт с одним тактом ожидания: T80 берёт код команды (и 4-й байт
  DD CB/FD CB) в конце T2, SRAM к этому моменту не успевает. В среднем это ~11-12 МГц.
- SAA1099 (#1FF адрес, #FF данные, 8 МГц): `saa1099.vhd` — перевод `saa1099.sv` из MiSTer на VHDL,
  проверен тестом `sim/tb_saa1099.vhd` и `tools/make_port_test5.py`.
- General Sound 1 МБ (`gs.vhd`, по CPLD ZXM-GeneralSound v1.02): порты #B3/#BB, #33 бит 4 = 1 выключает GS;
  Z80 GS 14 МГц, ПЗУ — `resource=` в `core.cfg` (`gsauto.rom` — 1.08, мгновенно определяет 512K/1 МБ, `gs108.rom`, `gs105a.rom`).
  Проверен `tools/make_port_test7.py` (команды #02, #20, #0C, ЦАП и громкость).
- ULA+ (#BF3B/#FF3B, 64 цвета), Covox #FB, Soundrive 1.05 (#0F/#1F/#4F/#5F), Covox Profi (#3F/#5F).
- Часы Gluk (#EFF7 бит 7, #DFF7 адрес, #BFF7 данные): `gluk_rtc.vhd` держит копию DS1307 Next и
  пишет в него по I2C. Ячейки CMOS 0E..3F лежат в ОЗУ DS1307 08..39, так что часы и настройки
  общие с Next (RTC.SYS esxDOS/NextZXOS).

Обе машины в обоих вариантах (HDMI и VGA) собираются в ISE 14.7 без временных ошибок (`core.bit` ≈ 465 КБ).

## Структура

| Путь | Что там |
|---|---|
| `rtl/board/ks1_top.vhd` | топ KS1 = `zxnext_top_issue2.vhd` из Next, где `zxnext` заменён на `machine` (минимальный diff, см. заголовок файла) |
| `rtl/board/next/` | модули Next (PLL, HDMI, VGA, SRAM-арбитр в топе, мембрана, PS/2, flashboot, DAC); изменён только `membrane_stick.vhd` (метки `KS1`) |
| `rtl/machine/` | реализации `machine`; контракт — [rtl/machine/README.md](../rtl/machine/README.md) |
| `syn/` | UCF (общий + HDMI/VGA), списки исходников (`board.files`, `machines/*.files`) |
| `tools/build.sh` | сборка ISE 14.7 из командной строки |
| `tools/check_machine_ports.py` | проверка, что `machine` совпадает по портам с `zxnext` |
| `tools/make_test_scr.py` | генератор тестового экрана |
| `tools/check_vhdl.sh`, `tools/sim_testpattern.sh`, `tools/sim_pentagon.sh`, `tools/check_sim_frame.py` | GHDL-анализ и симуляция машин |
| `sim/` | тестбенч и заглушка UNISIM для анализа |
| `sdcard/machines/ks1test/`, `sdcard/machines/pentagon/` | папки для SD-карты (`core.cfg`, `core.bit` для HDMI, ресурсы) |
| [`docs/SV2V.md`](SV2V.md) | какие блоки брать из MiSTer/Next и как переводить SystemVerilog |
| `ref/` | клоны исходных репозиториев (не часть проекта, в `.gitignore`) |

## Сборка

Нужен **Xilinx ISE 14.7** (WebPACK) и бесплатная лицензия `ISE WebPACK License` с
сайта AMD (https://www.xilinx.com/getlicense, Host ID = Any). Spartan-6 Vivado не поддерживает.
Без лицензии проходят XST и ngdbuild, `map` останавливается.

Сборка идёт в **WSL** (Ubuntu 22.04). Windows-версия ISE 14.7 на Windows 11 у нас зависала
при запуске любой утилиты (`xst`, `bitgen` висят на 0% CPU без вывода), Linux-версия с того же ISO работает.

```sh
# WSL, из корня проекта (/mnt/c/.../next-KS1-core)
source tools/ise_env.sh              # ISE_DS=~/Xilinx/14.7/ISE_DS по умолчанию
tools/build.sh testpattern hdmi      # -> build/testpattern-hdmi/core.bit
tools/build.sh testpattern vga       # -> build/testpattern-vga/core.bit
tools/build.sh pentagon hdmi         # -> build/pentagon-hdmi/core.bit
tools/build.sh pentagon vga          # -> build/pentagon-vga/core.bit
```

Установка ISE в WSL без root (с ISO `Xilinx_ISE_DS_14.7_1015_1`):
1. Скопировать содержимое ISO в WSL, например в `~/ise147_dvd` (из Windows: `robocopy E:\ \\wsl.localhost\Ubuntu\home\<user>\ise147_dvd /E`).
2. Библиотеки, которых нет в Ubuntu 22.04, распаковать без установки:
   `apt-get download libncurses5 libtinfo5 libxi6 libxrandr2`, затем `dpkg -x <deb> ~/xlibs/root` для каждого пакета
   (`tools/ise_env.sh` сам добавит их в `LD_LIBRARY_PATH`).
3. `batchxsetup --samplebatchscript` даёт шаблон; поставить `destination_dir=$HOME/Xilinx`,
   `package=ISE WebPACK::1`, остальные `application=...::0`. Запуск:
   `yes Y | ./bin/lin64/batchxsetup --batch batch.txt > install.log 2>&1`. Установщик спрашивает
   согласие с лицензией в цикле: без `yes Y` лог вырастает до гигабайт; вывод не пропускать через `tail`.
4. Лицензию положить в `~/.Xilinx/Xilinx.lic`.

После распаковки 8 ГБ WSL держит гигабайты файлового кэша (`vmmemWSL`); вернуть память Windows — `wsl --shutdown`.

Обе версии нужны потому, что на LX16 не хватает глобальных буферов тактов
для HDMI и VGA одновременно; Next тоже собирается в двух вариантах.

## Проверки без ISE

GHDL 6.0.0 и sv2v 0.0.13 стоят в `%LOCALAPPDATA%\Programs\fpga-tools\`. Скрипты находят их там сами
или берут из `PATH`; другой путь к GHDL можно задать через переменную `GHDL=...`.

```sh
python -I tools/check_machine_ports.py   # machine == zxnext по портам
tools/check_vhdl.sh                      # GHDL-анализ всех VHDL-файлов сборки (UNISIM — заглушка sim/unisim_stub)
tools/sim_testpattern.sh                 # симуляция 3 кадров (~1 мин): экран сверяется попиксельно, плюс проверки клавиш и F1
tools/sim_pentagon.sh 70                 # загрузка pentagon.rom, ~1 мин на кадр; меню 128K появляется к 60-му кадру
```

Симуляции берут ПЗУ из `rom/pentagon.rom` (папка не входит в репозиторий; подходит `rom/pentagon.rom` из
Unreal-NG); для `tools/sim_pentagon.sh` другой путь можно задать вторым аргументом. Результат — `build/sim-pentagon/frame.png` и `screen.scr` (банк 5).

Симуляция DivMMC: `tools/make_sd_image.sh` (WSL: mkfs.fat + mtools) делает образ карты 16 МБ,
`sim/sd_card_spi.vhd` — модель SD в режиме SPI. Переменные `tools/sim_pentagon.sh`:
`ESX=` ПЗУ esxDOS, `SD=` образ, `SD_TRACE=1` — каждый байт SPI в лог, `TRACE=A-B` — все обращения
процессора к памяти в кадрах A..B (`trace.txt`), `SIMDIR=` — каталог. `tools/make_port_test.py`
делает тестовое ПЗУ для портов Z-Controller, мыши и I2C (результаты в `screen.scr` с #4000),
`tools/make_port_test4.py` — все 32 банка Pentagon 512 и режим 128K (#EFF7 бит 2).
`tools/make_port_test3.py` (с `SPEED=2`) — бит 4 #EFF7 сбрасывает 14 МГц в 3,5 и обратно.
`tools/make_port_test2.py` — для ULA+, Covox и часов Gluk (модель DS1307 — `sim/ds1307_i2c.vhd`).
`SPEED=1` или `SPEED=2` — нажать F8 один или два раза после сброса (7 или 14 МГц).

`tools/sim_testpattern.sh` кладёт снимок кадра в `build/sim/frame.png`.
Verilog-файлы (PLL, `ps2_mouse`, `hdmidataencoder`) этими проверками не покрыты: их проверит только XST.

## Установка на Next

1. Скопировать `sdcard/machines/ks1test/` на SD в `/machines/ks1test/`. Там уже лежит `core.bit` для HDMI;
   для VGA-монитора заменить его на `build/testpattern-vga/core.bit`.
2. Hard reset с зажатой **C** → меню ядер → SPACE на свободном слоте (8..31) → выбрать `KS1 test (stage 0)` → прошить.
3. ENTER на слоте — корка стартует. Из NextBASIC: `.CORE KS1TEST`.

Pentagon ставится так же:
1. Скопировать `sdcard/machines/pentagon/` в `/machines/pentagon/` (там `core.bit` для HDMI;
   для VGA взять `build/pentagon-vga/core.bit`) и положить рядом:
   - **`pentagon.rom`** — 64 КБ: Service, TR-DOS, 128, 48. Подходит `rom/pentagon.rom` из Unreal-NG;
   - **`esxmmc.bin`** — ПЗУ esxDOS для DivMMC: `roms/esxdos-0.9.0-divmmc.bin` из esxDOS 0.9.0
     (или `ESXMMC.BIN` из 0.8.x). Версия ПЗУ и `/SYS` должны совпадать. Без этого файла машина не стартует.
   В репозитории ROM нет.
2. В корень карты скопировать `sys` и `bin` из того же архива esxDOS. С NextZXOS они не пересекаются
   (у Next dot-команды в `/DOT`). Для часов положить в `/SYS` файл `SYS/RTC.SYS` от Next (256 байт).
   `NEXTZXOS/RTC.SYS` (324 байта) не подходит: esxDOS грузит в #2700 только 256 байт, и `.date` сбрасывает машину.
3. Прошить в свободный слот, выбрать `Pentagon 512`.

### Что должно получиться (этап 0)

- синий бордюр, в центре тестовый экран: рамка, крест, диагонали, 8 цветных полос,
  мигающие клетки в нижних трёх рядах. Шум вместо картинки означает, что ресурс не загрузился
  (проверить `core.cfg`), но SRAM читается;
- любая клавиша (мембрана или PS/2) — бордюр красный и тон ~430 Гц в jack, HDMI и динамик;
- **F1** — перезагрузка в штатную корку Next.

### Что должно получиться (Pentagon)

- меню 128K («Tape Loader / 128 BASIC / …») на сером бордюре, кадр 50 Гц Pentagon;
- при старте экран esxDOS: `sda: <карта>`, `hd0: <метка>, FAT32`, `Loading ESXDOS.SYS... [OK]`, затем меню 128K;
- клавиатура мембраны и PS/2, джойстики: Kempston 1/2, Sinclair 1/2, Cursor, KeyJoy 1/2 на любом порту (M1 → 1/2; после включения Joy 1 — Kempston 1, Joy 2 — Sinclair 2), мышь Kempston (PS/2), звук AY/TurboSound, SAA1099, General Sound, Covox/Soundrive и бипер в jack и HDMI;
- **F8** или **M1 + 8** — скорость 3,5 → 7 → 14 МГц; программа может выключить турбо битом 4 #EFF7;
- **Drive** (или F10 на PS/2) — NMI-браузер esxDOS; **F1** — выход в Next, **F4** — сброс машины;
- **F7** или **M1 + 7** — переключить режим esxDOS ↔ TR-DOS (со сбросом), см. раздел «TR-DOS» ниже.
- **F6** или **M1 + 6** — память 512К ↔ только 128К (биты 7:6 #7FFD не используются, как бит 2 #EFF7), без сброса;
  после включения 512К. Нужен для программ 128К, которые пишут в #7FFD лишние биты (NetWalk, X-Reversi).
- **M1** (нажать и отпустить без цифры; на PS/2 — F9) — менеджер поверх любой программы, как Multiface:
  `mgr.rom` (`tools/mgr/mgr.asm` → `build/mgr.rom`, в `core.cfg`: `resource=mgr.rom,7`). Во всех меню
  одинаково: Q/A или 7/6 (стрелки, джойстик) — курсор, ENTER или 0 (огонь) — пункт под курсором,
  инверсная буква — пункт сразу, B или BREAK — назад. Главное меню:
  - **Drives** — пункты A–D вверху меню (полное имя образа; в esxDOS — «Drives (TR-DOS mode)»). ENTER/0 на
    дисководе, **SS + A..D** откуда угодно или SPACE (дисковод под курсором, иначе A) — браузер SD-карты:
    папки и образы (TRD, SCL, FDI, UDI, TD0) по алфавиту, длинные имена; ENTER/0 — открыть папку или вставить
    образ в этот дисковод, SS + A..D — в другой (остальные остаются), DELETE — папка выше, O/P или 5/8 —
    страница, B — назад. DEL (CS + 0) на дисководе в меню — вынуть диск.
    Менеджер читает карту сам (порты Z-Controller, FAT32); если esxDOS или программа в этот момент работает
    с картой — не трогает её. Образы уходят в `trdosd.py` короткими именами 8.3, пустой дисковод — `-`;
    нужен `trdosd.py` не старше ядра;
  - **O** — режим esxDOS ↔ TR-DOS: сброс в новый режим при выходе; **M** — 512К/128К; **C** — скорость сейчас;
  - **1 / 2** — что в порту Joy 1 (левый) / Joy 2 (правый): Kempston 1 (#1F), Kempston 2 (#37), Sinclair 1
    (клавиши 6–0), Sinclair 2 (1–5), Cursor, KeyJoy 1, KeyJoy 2, off. Конфликтные пары пропускаются: один тип
    на обоих портах, Cursor вместе с Sinclair 1/2 (клавиши пересекаются). Пады Mega Drive читаются целиком
    (6 кнопок: Kempston 8 бит = направления, B, C, A, START); A+B+C+START — сброс. У Kempston, Sinclair и
    Cursor кнопки сверх своих (C, A, START, Y, Z, X, MODE) нажимают клавиши из набора KeyJoy номера порта;
    пока менеджер на экране, джойстики клавиш не нажимают (кроме Y Z X MODE);
  - **K** — KeyJoy: два набора (1 / 2 — переключить), какая клавиша Спектрума нажимается каждой из 12 кнопок
    (ENTER — назначить, DELETE — убрать); набор 2 по умолчанию — клавиши Sinclair 1;
  - **S** — настройки (`settings.asm`): список `s_lay` с заголовками блоков, окно 16 строк с прокруткой и
    полосой в столбце 31, O/P — блок назад/вперёд; режим и скорость при старте, звуковые устройства, ULA+, Kempston, SD; **S** —
    сохранить в часы (DS1307), **F** — всё включить; **K** — страница часов (`clock.asm`: Gluk CMOS
    #EFF7/#DFF7/#BFF7, к #EFF7 программы добавляется бит 7 и возвращается; выбранный программой номер
    регистра CMOS не сохраняется). Дата и время — в заголовке каждой страницы (смотрим ~5 раз в секунду,
    пока ждём клавишу); в сборке EMU часов нет (не влезают ниже #8000). Тест: `TB_ARGS="-gg_script=7
    -gg_end_ms=3150"` (модель CMOS в `tb_mgr.vhd`, записи в часы видны в логе);
  - **B** — назад в программу с того же места (регистры, экран и бордюр восстанавливаются; в памяти программы
    меняются только 2 байта под её SP; выход — после отпускания всех клавиш).

  Пока менеджер на экране, звук выключен, процессор работает на 7 МГц. Типы джойстиков (#E3) и оба набора
  KeyJoy хранятся в `ks1.cfg` (`tools/mgr/cfgfile.asm`): 512 байт, «KS1C», версия 1, #E3, 24 байта наборов, тема (байт 30), шрифт (байт 31).
  Прошивка Next грузит его при включении (`resource=ks1.cfg,24` в `core.cfg`; без файла ядро не стартует),
  через 4 кадра после последнего сброса ядро один раз вызывает менеджер без клавиши (#07EF бит 0 = 0),
  он применяет файл и сразу возвращается, экран не трогает. S в настройках и на странице KeyJoy
  перезаписывает первый сектор `/MACHINES/PENTAGON/KS1.CFG` на карте (CMD24; файл есть и размер не
  меняется, FAT не трогаем). Проверка: `TB_ARGS="-gg_script=5 -gg_end_ms=2300" tools/sim_mgr.sh`. Посмотреть менеджер без железа: `sjasmplus -DEMU
  tools/mgr/mgr.asm` → `build/mgr_emu.sna` для любого эмулятора Pentagon/128 (порты ядра там подменены).

### Регистры настройки (как у ZX-Uno: #FC3B — номер, #FD3B — данные)

| Рег. | Что |
|---|---|
| #00 | только чтение: бит 7 = 1, бит 1 = DivMMC включён (режим esxDOS) |
| #0B | биты 7:6 — скорость сейчас: 00 3,5, 01 7, 10 14 МГц |
| #0E | 1 = выкл: 0 AY, 1 TurboSound, 2 #7FFD, 7 SD-карта (DivMMC и Z-Controller) |
| #0F | 1 = выкл: 0 ULA+, 3 Covox/Soundrive; бит 7: 1 = порт расширения включён |
| #E0 | 0 TR-DOS, 1 128К, 2 TR-DOS при включении, 4:3 скорость после сброса, 5 режим OFF, 6 OFF при включении; запись бита 7 = сброс |
| #E1 | 1 = выкл: 0 GS, 1 SAA1099, 2 мышь, 3 Kempston, 4 Z-Controller; 6 стерео ACB, 7 моно |
| #E2 | запись #53 — сохранить #0E, #0F, #E0, #E1 в DS1307 (3A..3D); чтение: бит 7 = взято при включении, 0 = пишется |
| #E3 | джойстики: 2:0 Joy 1, 6:4 Joy 2 (0 K1, 1 K2, 2 S1, 3 S2, 4 Cursor, 5 KeyJoy 1, 6 KeyJoy 2, 7 выкл) |
| #E4/#E5 | KeyJoy: адрес (бит 4 правый, 3:0 кнопка R L D U B C A START Y Z X MODE) / клавиша (полуряд 5:3, бит 2:0, 7 = нет) |
| #C6 | UART ESP (WiFi), 115200 8N1: запись — послать байт, чтение — следующий принятый (FIFO 2К) |
| #C7 | чтение: бит 7 — есть принятый байт, бит 6 — ещё передаётся (как у ZX-Uno) |
| #FF | COREID: строка «KS1-PENT512-0612» |

Порт расширения (generic `g_expbus`, включён в сборке; у пользователя по умолчанию выключен): плата видит все
циклы программы, но не менеджера. Свои порты ядро читает само, остальные — с платы. ROMCS заменяет
#0000–#3FFF; работают WAIT, INT и NMI. В турбо растягиваются только циклы платы. Пока программа выполняется
в ПЗУ платы (внешний Beta 128), порты #1F/#37/#3F/#5F/#FF отдаются ей. В режиме OFF DivMMC и встроенный
Beta 128 молчат. Проверка: `tools/sim_expbus.sh` (модель платы в `sim/tb_machine_pentagon.vhd`).

AY-UART в сборку не входит (generic `g_ay_uart`, по умолчанию false). При `true` ESP подключён
и как AY-UART: порт A первого AY (регистр 14), бит 3 — Tx, бит 7 — Rx, как RS232
у 128К. Tx идёт на ESP, только пока порт A — выход (регистр 7, бит 6 = 1); после сброса
регистр 14 = #FF (линия в покое). Обе линии Tx соединены по «И», Rx общий.
Проверка обоих UART: `tools/sim_esp.sh` (ПЗУ `sim/rom/esp_test.asm`, Tx ESP замкнут на Rx), нужен
`g_ay_uart` = true.

Страница WiFi менеджера — `tools/mgr/wifi.asm`, через порты ZX-Uno и AT-команды; подключение к сети проверено на железе.
Проверка с моделью ESP: `TB_ARGS="-gg_script=9 …" tools/sim_mgr.sh`. Шрифты менеджера — `build/font6.bin`
(`tools/mgr/font6bin.asm`, 1540 байт: «KSF6» + два шрифта), в `core.cfg`: `resource=font6.bin,25`; если
содержимое страницы не опознано, берётся шрифт ПЗУ 48К.

## Лицензия

GPLv3 (модули Next — GPLv3, MiSTer ZX-Spectrum — GPL), текст — [LICENSE](../LICENSE). Кто что написал, откуда
взят каждый модуль и чего нет в репозитории (ПЗУ, esxDOS) — [CREDITS.md](../CREDITS.md). HDMI-модули
Алексея Спиркова — только для некоммерческого использования.

## SD-карта и Raspberry Pi

SD-карта Next общая с SPI0 Raspberry Pi (GPIO 8 CE0, 9 MISO, 10 MOSI, 11 SCLK). Pi получает карту, только
пока сам Спектрум её не выбрал (#E7), и держит до подъёма CE0; на это время выбор карты со стороны
Спектрума маскируется. На GPIO 8 подтяжка вверх, так что без Pi или с выключенным SPI на Pi всё как раньше.

Связь с консолью Pi — UART в ядре (порты Next #133B/#143B), терминал `.piterm`, копирование файла
с карты Next в `/NextPi` — `.picopy файл` (оба в `sdcard/BIN`).

Скорость чтения карты с Pi меряет `tools/pi/sdbench.py` (на железе: 0.8 МБ/с при 12 МГц, выше 12 МГц
не работает).

## TR-DOS

У ядра два режима, переключаются клавишей **F7** (или **M1 + 7**) со сбросом машины; после включения —
режим esxDOS, F4 режим не меняет. Вместе они работать не могут: esxDOS и TR-DOS перехватывают одни и те
же адреса.

* **esxDOS** — DivMMC с автомапом, esxDOS, dot-команды; Beta 128 и ПЗУ TR-DOS выключены.
* **TR-DOS** — Beta 128 с настоящим ПЗУ TR-DOS 5.04T; автомап DivMMC выключен совсем (esxDOS не
  включается, NMI идёт в ПЗУ TR-DOS), порты карты (#E7/#EB) и #E3 работают.

В режиме TR-DOS режим DOS (Beta 128) включается при выборке команды из #3Dxx с ПЗУ 48, выключается при
выборке из #4000 и выше; на #0000 — страница 1 `pentagon.rom`. Порты WD1793 #1F/#3F/#5F/#7F и #FF
работают только в режиме DOS, вне его там Kempston, Soundrive и SAA, как раньше.

WD1793 (`rtl/machine/fdc_wd.vhd`) работает с «сырыми» дорожками: буфер на текущий цилиндр (обе стороны)
хранит поток байтов как на диске — пропуски, синхробайты, метки A1 с пропущенным синхроимпульсом,
заголовки, данные, CRC; диск вращается (32 мкс на байт, 6250 байт на дорожку). Поэтому работают
сектора любого размера (128..1024), удалённые метки, ошибки CRC, Read/Write Track, — то, на чём
держатся защиты. Дорожки в буфер кладёт Raspberry Pi по SPI0 CE1 (`rtl/machine/pi_spi.vhd`),
он же сохраняет изменённые дорожки обратно в образ.

Программа на Pi — `tools/pi/trdosd.py` (Python 2.7 NextPi, без модулей). Читает образы прямо с карты Next
(свой FAT32, длинные имена). Форматы:

* **TRD** — чтение и запись (обратно пишутся только изменённые блоки файла, размер и FAT не меняются);
* **SCL** — переводится в TRD;
* **FDI** — сектора любого размера, удалённые, с ошибкой CRC, без данных, с чужим номером дорожки;
* **UDI** — дорожки как есть (метки A1/C2 по карте синхроимпульсов), длинные дорожки до 8000 байт;
  «слабые» биты и FM-дорожки не поддерживаются;
* **TD0** (Teledisk, в т.ч. сжатый «td») — как FDI, плюс сектора без заголовка.

FDI/UDI/TD0/SCL записываются только в память Pi (до перезапуска программы), файл на карте не меняется.
Сжатый TD0 на Pi Zero открывается долго (до минуты).

Установка (один раз): в ядре Pentagon `.picopy trdosd.py` (файл должен лежать в текущей папке карты),
SPI на Pi включён (см. выше: `/dev/spidev0.1` должен существовать). `trdosd.py` и ядро обновлять
вместе: цилиндр передаётся командой SPI 08 (байт на слово, метки отдельно), старое ядро её не знает.

Запуск — в режиме esxDOS: `.trd` (`sdcard/BIN/TRD`, исходник `tools/pi/trd.asm`) отправляет команду
в консоль Pi и показывает ответ, без `.piterm`:

    .trd /GAMES/ELITE.TRD [/PATH/B.FDI ...]

То же вручную: `.piterm`, затем `python /NextPi/trdosd.py /GAMES/ELITE.TRD [/PATH/B.FDI ...]`

(диски A..D; `-r` — только чтение; `--stop` — остановить; `--ls /GAMES` — список папки). Программа
уходит в фон, журнал — `/ram/trdosd.log`. BREAK — выход из `.piterm`, потом **F7**: сброс в режим
TR-DOS, диски остаются вставленными (программа на Pi продолжает работать). Обратно в esxDOS — снова F7.
Сменить диск: F7 в esxDOS, `.piterm`, запуск `trdosd.py` с другим образом, F7.

Проверки: `tools/sim_fdc.sh` (WD1793 + SPI: чтение/запись секторов, Read Address, сектора 128/1024,
удалённые данные, ошибка CRC, отсутствующий сектор, защита от записи, нет диска; сохранённая дорожка
разбирается обратно в TRD), машинный тест через ПЗУ TR-DOS — `tools/fdc_mtest.asm`,
`tools/make_fdc_mtest.py`, `TRDOS=1 FDC=... tools/sim_pentagon.sh`. Образы: `tools/check_images.py` (дорожки,
построенные из файла, читаются обратно как WD1793 и сравниваются со списком секторов; `--same A.FDI
A.UDI`), `tools/sim_fdc_img.sh` (дорожки защищённых образов через VHDL-модель WD1793).
Менеджер: `MGR=build/mgr.rom M1=50 tools/sim_pentagon.sh 70` — M1 в меню 128, экран менеджера, B, экран и
программа возвращаются (`M1 TEST PASSED`). Браузер отдельно: `tools/sim_mgr.sh` — `mgr.rom` на T80 с моделью
SD-карты и FAT32-образом из `tools/make_fat32_image.py` (длинные имена, фрагментированная папка, скрытые
файлы); экраны перед каждой клавишей сценария — `build/sim-mgr/kN.txt` и `.png` (`tools/scr_text.py`,
`tools/scr_png.py`), в конце — строка, ушедшая на Pi; `TB_ARGS=-gg_script=3` — меню, KeyJoy, настройки; `TB_ARGS="-gg_script=6 -gg_end_ms=3300"` — дисководы (ENTER на A:, SS+C, DEL); `-gg_script=8 -gg_end_ms=2980` — прокрутка настроек; `-gg_script=1 -gg_end_ms=1400` — папка GAMES и полоса прокрутки браузера; `SHOWCASE=1 TB_ARGS="-gg_script=4 -gg_end_ms=2700"` —
снимки для README (карта с «настоящими» именами, правила джойстиков; несколько часов).
Джойстик → клавиши: `tools/sim_mstick.sh` (`membrane_stick` с доп. кнопками Sinclair/Cursor).
Регистры настройки: `tools/make_port_test9.py` (`tools/port_test9.asm`).
