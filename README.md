# next-KS1-core — Pentagon 512 для ZX Spectrum Next KS1

<p>
  <a href="https://pay.cloudtips.ru/p/8c2ecee0"><img src="https://img.shields.io/badge/%D0%9F%D0%BE%D0%B4%D0%B4%D0%B5%D1%80%D0%B6%D0%B0%D1%82%D1%8C%20%D0%BD%D0%B0%20CloudTips-%D0%BA%D0%B0%D1%80%D1%82%D1%8B%20%D0%A0%D0%A4-1E88E5?style=social&amp;logo=githubsponsors" alt="Поддержать на CloudTips (карты РФ)" height="20"></a>
  <a href="https://ko-fi.com/marginal2k"><img src="https://ko-fi.com/img/githubbutton_sm.svg" alt="Support me on Ko-fi" height="20"></a>
</p>

*Pentagon 512 alternative core for the ZX Spectrum Next KS1 (issue 2): General Sound, TurboSound,
SAA1099, esxDOS or real TR-DOS with disk images, ULA+, turbo 7/14 MHz and an M1 manager with an SD card
browser, settings and joystick-to-key mapping.*

Классический Pentagon на плате Next: игры, демо и музыка с General Sound, TurboSound и SAA, дисковод
TR-DOS с образами TRD/SCL/FDI/UDI/TD0 прямо с SD-карты — и удобный менеджер по кнопке **M1**, который
открывается поверх любой программы.

| | |
|---|---|
| ![Менеджер M1](docs/img/menu.png) | ![Браузер образов](docs/img/browser.png) |
| **M1** — менеджер поверх программы: режим, память, скорость, джойстики, диски | Браузер SD-карты: длинные имена целиком, папки, дисководы A–D |
| ![KeyJoy](docs/img/keyjoy.png) | ![Настройки](docs/img/settings.png) |
| KeyJoy: любая кнопка джойстика или 6-кнопочного пада = любая клавиша клавиатуры | Настройки сохраняются в часы и действуют после включения |

## Что внутри

- **Pentagon 128 / 512** (память 512К, режим «только 128К» для капризных программ), тайминги Pentagon, INT 32 такта;
- **турбо 3,5 / 7 / 14 МГц** на лету (M1 → C или F8);
- **звук:**
  - AY
  - **TurboSound** (2×AY)
  - **SAA1099**
  - **General Sound 1 МБ**
  - **Covox** `#FB`
  - **Soundrive 1.05** `#0F/#1F/#4F/#5F`
  - **Covox Profi** `#3F/#5F`
  - бипер — в jack и HDMI;
- **диски:** три режима на выбор —
  - **esxDOS** (DivMMC): dot-команды, снапшоты, всё как обычно;
  - **TR-DOS**: "настоящий" Beta 128 с ПЗУ TR-DOS, контроллер WD1793 в ПЛИС, образы
    TRD (в т.ч. обрезанные и "гигантские" образы - до 1 МБ), SCL, FDI, UDI, TD0 (для защищённых программ) — дорожки подаёт
    Raspberry Pi, встроенный в Next;
  - **OFF**: встроенные DivMMC и Beta 128 отключены — для внешнего контроллера диска.
- **Z-Controller** (только SD-карта)
- **DivMMC**
- **мышь Kempston** (PS/2): 3 кнопки, колесо
- **часы Gluk** (общие с часами Next)
- **ULA+** (64 цвета);
- **джойстики:** на каждый порт Joy 1 / Joy 2 — Kempston 1, Kempston 2, Sinclair 1, Sinclair 2, Cursor,
  KeyJoy 1, KeyJoy 2; пады Mega Drive на 3 и 6 кнопок, все кнопки можно назначить на клавиши;
- **WiFi (ESP8266 в Next):** UART как у ZX-Uno (#FC3B, регистры #C6/#C7, 115200) — работает NetManZX
  в версии для ZX-Uno;
- **порт расширения:** внешние платы, например General Sound и NeoGS; включается в настройках M1, по
  умолчанию выключен. Платы, которые сами захватывают шину (BUSRQ), не поддерживаются;
- **HDMI** и **VGA** (две сборки).

## Менеджер M1

Кнопка **M1** на корпусе (на PS/2-клавиатуре — F9) останавливает программу и открывает менеджер; **B** —
вернуться в неё с того же места. Во всех меню одинаково: Q/A, 7/6 или джойстик — курсор; ENTER, 0 или
огонь — выбрать; инверсная буква — пункт сразу; B или BREAK — назад.

- **Drives** — вверху меню дисководы A–D с полными именами образов. ENTER/0 на дисководе (или **SS + A…D**
  откуда угодно) — браузер SD-карты, выбранный образ встаёт в этот дисковод; **DEL** (CS + 0) — вынуть диск;
  **SPACE** — браузер для дисковода под курсором (или A);
- **O** — режим esxDOS / TR-DOS / OFF (машина перезапустится в новом режиме при выходе), **M** — 512К / 128К,
  **C** — скорость процессора;
- **1 / 2** — что подключено к порту Joy 1 / Joy 2. Несовместимые пары (одно и то же на обоих портах,
  Cursor вместе с Sinclair) меню не предлагает;
- **K** — KeyJoy: два набора, у каждого игрока свой. Дополнительные кнопки пада (C, A, Start, X, Y, Z,
  Mode) работают и с Kempston, Sinclair, Cursor — берутся из набора своего порта;
- **S** — настройки, сгруппированные в блоки (Machine, Sound, Video and input, SD card, Manager) одним
  списком с прокруткой; O/P — к предыдущему/следующему блоку. Там режим, память и скорость после
  включения, звуковые устройства, ULA+, Kempston, SD, оформление менеджера — тема Classic (светлая) или Dark (тёмная) и шрифт [Rebound](https://damieng.com/typography/zx-origins/rebound/)
  от Damien Guard или собственный; **Clock (K)** — дата и время часов платы (они же видны в заголовке
  каждой страницы менеджера): день, месяц, год, часы, минуты, O/P — меньше/больше, ENTER — установить.
  Бордюр менеджера — в цвет темы;
  **S** — сохранить. Всё сохраняется и действует после выключения: настройки — в часах, джойстики и оба
  набора KeyJoy, тема и шрифт — в файле `ks1.cfg` на карте (S в настройках или на странице KeyJoy).

Вид менеджера навеян браузером [desxtop](https://github.com/kolnogorov/desxtop): 42 символа в строке,
длинные имена файлов видны целиком.

## Что готово и что в планах

✅ — сделано; ❓ — в планах или под вопросом. Подробности — [docs/IDEAS.md](docs/IDEAS.md).

**Машина**
- ✅ Pentagon 128 / 512, турбо 7 / 14 МГц, ULA+
- ✅ Часы Gluk, мышь Kempston, Z-Controller
- ❓ Память 1024К (Pentagon 1024) и выбор памяти GS — ПЛИС заполнена на 99%
- ❓ Тайминги Pentagon / 48 / 128 без перезагрузки — место в ПЛИС
- ✅ **Порт расширения**: включается в настройках, работают General Sound и NeoGS
- ❓ Платы Next с 1 МБ памяти: на железе не проверено
- ❓ Автоматически отключать General Sound, если второго мегабайта нет

**Звук**
- ✅ TurboSound, SAA1099, General Sound 1 МБ, Covox / Soundrive
- ❓ General Sound быстрее (20–24 МГц) — уложится ли по частоте

**Диски и файлы**
- ✅ esxDOS и TR-DOS с образами TRD / SCL / FDI / UDI / TD0, образы до 1 МБ
- ✅ Браузер SD-карты с длинными именами
- ❓ Запись новых файлов на карту и «Сохранить экран» (банк 5 или 7)
- ❓ Снапшоты SNA / Z80 и TAP из браузера
- ❓ Запуск Hobeta и список «Программы» в меню Basic 128
- ❓ Браузер в режиме esxDOS; монтирование образов TRD / SCL в дисководы esxDOS
- ❓ Проверка Raspberry Pi перед TR-DOS, обновление `trdosd.py` из менеджера

**WiFi**
- ✅ UART как у ZX-Uno
- ✅ Страница WiFi в M1: сети, пароль, подключение, диагностика
- ❓ Порт Кондратьева (ZX-WiFi, 16550) — если найдутся нужные программы
- ❓ `.date` в esxDOS и установка времени из NetManZX сбрасывают машину — причина не найдена
- ❓ Точное время из интернета (NTP)

**Менеджер M1**
- ✅ Настройки, темы Classic / Dark, часы в заголовке и страница Clock
- ✅ Joy 1 / Joy 2, KeyJoy с двумя наборами
- ✅ Новое главное меню и шрифт в отдельном файле `font6.bin`
- ❓ POKE: вручную и из файлов .POK
- ❓ Мышь: поменять кнопки, инвертировать колесо; мышь во всём менеджере
- ❓ CS + 1 в меню 128 открывает менеджер

## Внешние платы через ZX BUS

✅ — работает; ❌ — не работает. Платы подключаются к порту расширения (M1 → Settings → Expansion bus → on);
вставлять и вынимать их можно только при выключенном питании.

| Устройство | Работает | Примечание |
|---|:---:|---|
| General Sound | ✅ | встроенный General Sound выключить в Settings |
| NeoGS (FW v1.11) | ✅ | встроенный General Sound выключить в Settings |
| NeoGS (FW v2.09) | ✅ | встроенный General Sound выключить в Settings |

## Проверенный софт

Программы и игры на дисках нестандартного формата и с защитой, режим TR-DOS. ✅ — работает; ❌ — не работает.

<!-- Образец строки: | Название | TD0 | 1.0 | ✅ | примечание | -->

| Название | Формат | Версия | Работает | Примечание |
|---|:---:|:---:|:---:|---|
|Spectrofon 20|UDI| |✅| - |
|Spectrofon 21|UDI| |✅| - |
|Spectrum Expert #1|UDI| |✅| - |
|ZX Format #1|FDI| |✅| - |
|X-Reversy|FDI| |✅| - |
|NetWalk (Style Group 1997)|FDI| |✅| загрузка второго диска с любого дисковода |
|Mortal Kombat (AWS 1997)|UDI| |✅| Covox ✅|
|Mortal Kombat (AWS 1997)|FDI| |✅| Covox ✅|
|Prince of Persia|UDI| |✅| - |
|Звездное Наследие: Черная кобра|UDI| |✅| - |

## Клавиши

| Клавиша | Что делает |
|---|---|
| **M1** (F9) | менеджер |
| **F8** или M1 + 8 | скорость 3,5 → 7 → 14 МГц |
| **F7** или M1 + 7 | режим esxDOS ↔ TR-DOS (со сбросом); из OFF — в esxDOS |
| **F6** или M1 + 6 | память 512К ↔ 128К |
| **F4** | сброс |
| **Drive** (F10) | NMI: браузер esxDOS или TR-DOS |
| **F1** | выход в Next |
| A + B + C + Start на паде | сброс |

## Что нужно

- ZX Spectrum Next KS1 (issue 2), SD-карта с прошивкой Next;
- файлы, которых нет в репозитории (они чужие, см. [CREDITS.md](CREDITS.md)):
  - `pentagon.rom` — 64К: Service, TR-DOS, 128, 48 (например, `rom/pentagon.rom` из Unreal-NG);
  - `esxmmc.bin` и папки `SYS`, `BIN` из [esxDOS 0.9.0](https://esxdos.org);
  - ПЗУ General Sound 1.08 → `gsauto.rom`: `python tools/make_gsauto.py gs108.rom gsauto.rom`;
- для TR-DOS — Raspberry Pi в Next (NextPi) с файлом `trdosd.py`.

## Установка

1. Скопировать папку `sdcard/machines/pentagon/` на карту в `/machines/pentagon/` (вместе с `ks1.cfg`
   и `font6.bin` — без них ядро не загрузится) и положить туда `pentagon.rom`, `esxmmc.bin`, `gsauto.rom`. В корень карты — `SYS` и `BIN` из esxDOS и файлы из `sdcard/BIN`.
   Для VGA-монитора нужен `core.bit` из сборки VGA (`tools/build.sh pentagon vga`, см. docs/DEVELOPMENT.md).
2. Включить Next с зажатой **C** → меню ядер → SPACE на свободном слоте → выбрать **Pentagon 512** → прошить.
3. Для TR-DOS: в режиме esxDOS выполнить `.picopy trdosd.py` (файл `sdcard/trdosd.py` в текущей папке карты) —
   один раз; дальше диски вставляются из менеджера M1.

Подробно — устройство ядра, порты, регистры, сборка и проверки: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## Авторы и лицензия

Корка собрана на основе открытого кода ZX Spectrum Next (Alvin Albrecht, Fabio Belavenuto, Victor Trucco
и др.), MiSTer (T80, SAA1099 — Sorgelig и др.) и других авторов; полный список, откуда что взято и на что
смотрели — [CREDITS.md](CREDITS.md). Лицензия — GPLv3 ([LICENSE](LICENSE)); HDMI-модули Алексея Спиркова —
только для некоммерческого использования.

Проект бесплатный, донат добровольный: сборки одинаковые для всех.
