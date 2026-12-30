<p align="center">
  <img src="docs/app-icon.png" width="112" height="112" alt="Иконка BattWatch" />
</p>

<h1 align="center">BattWatch</h1>

<p align="center">
  🇷🇺 Русский · 🇬🇧 <a href="README.md">English version</a>
</p>

Лёгкое нативное **меню-бар приложение для macOS** на **Swift + AppKit + IOKit** (~400 КБ, без Xcode и без Electron).

Показывает оставшееся время автономности и текущий расход в ваттах прямо рядом с часами (`~1:25 · 10W`), опираясь напрямую на датчики `AppleSmartBattery`.

## Скриншоты

<p align="center">
  <img src="docs/screenshot-ru-dark.png" width="265" alt="BattWatch тёмная тема RU" />
  <img src="docs/screenshot-en-dark.png" width="265" alt="BattWatch тёмная тема EN" />
  <img src="docs/screenshot-en-light.png" width="265" alt="BattWatch светлая тема EN" />
</p>

<p align="center">
  <sub>Тёмная тема (RU) · Тёмная тема (EN) · Светлая тема (EN)</sub>
</p>

## Скачать и установить (без команд и терминала)

- **В 2 клика (проще всего):** 👉 **[Скачать `BattWatch-1.7.0-macOS-universal.pkg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.7.0-macOS-universal.pkg)** — открой и нажми **Продолжить → Установить**; прога сама поставится в `/Applications/BattWatch.app` и **сразу запустится**.
- **Через DMG:** 👉 **[Скачать `BattWatch-1.7.0-macOS-universal.dmg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.7.0-macOS-universal.dmg)** — открой, перетащи **BattWatch** в папку **Программы (Applications)** и запусти кликом.
- Также ссылки есть на [странице релизов (`v1.7.0`)](https://github.com/FerumXL/battwatch/releases/tag/v1.7.0).

> **Первый запуск:** поскольку приложение не подписано платным сертификатом Apple Developer ID, если macOS скажет, что разработчик не проверен — один раз сделай **правый клик → Открыть → Открыть**.
>
> *Нативный **Universal Binary (`x86_64` + `arm64`)** — работает нативно и на Intel Mac, и на Apple Silicon (M1/M2/M3/M4) начиная с **macOS 12 Monterey**.*

Автозапуск при входе: **Системные настройки → Основные → Объекты входа** → добавь **BattWatch**.

## Старые версии (откат)

Начиная с **`v1.4.0`**, все релизы остаются здесь навсегда — если новая версия не понравится, можно в любой момент откатиться на предыдущую.

| Версия | Совместимость | Установщик `.pkg` | Образ `.dmg` | Описание |
| --- | --- | --- | --- | --- |
| **v1.7.0** *(актуальная)* | Universal (`x86_64` + `arm64`), macOS 12+ | [Скачать `.pkg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.7.0-macOS-universal.pkg) | [Скачать `.dmg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.7.0-macOS-universal.dmg) | [Список изменений](https://github.com/FerumXL/battwatch/releases/tag/v1.7.0) |
| **v1.6.0** | Universal (`x86_64` + `arm64`), macOS 12+ | [Скачать `.pkg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.6.0-macOS-universal.pkg) | [Скачать `.dmg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.6.0-macOS-universal.dmg) | [Список изменений](https://github.com/FerumXL/battwatch/releases/tag/v1.6.0) |
| **v1.5.0** | Universal (`x86_64` + `arm64`), macOS 12+ | [Скачать `.pkg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.5.0-macOS-universal.pkg) | [Скачать `.dmg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.5.0-macOS-universal.dmg) | [Список изменений](https://github.com/FerumXL/battwatch/releases/tag/v1.5.0) |
| **v1.4.0** | Universal (`x86_64` + `arm64`), macOS 12+ | [Скачать `.pkg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.4.0-macOS-universal.pkg) | [Скачать `.dmg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.4.0-macOS-universal.dmg) | [Список изменений](https://github.com/FerumXL/battwatch/releases/tag/v1.4.0) |

*(Более ранние теги доступны на странице [Releases](https://github.com/FerumXL/battwatch/releases).)*

## Возможности

- **Индикатор в строке меню** — сглаженный (EMA) прогноз времени + текущие ватты (`~1:25 · 10W`), а на зарядке текст **светится зелёным** (`⚡ ~1:15 · +28W`).
- **Время от АКБ с последней зарядки** — считает, сколько ноут уже проработал с момента отключения адаптера (сохраняется в `session.json` и при первом запуске подтягивается из `pmset -g log`), а на зарядке хранит результат прошлой сессии (`старт% → финиш%`).
- **Главная нагрузка (без `sudo`)** — учитывает не только CPU, а реальный Apple **`POWER`** (`CPU + idle wakeups`), **память RAM** и **блокировки сна `pmset`** (`☀` не гасит экран, `☕` не даёт спать), плюс общую сводку `CPU % · RAM GB`, подробный тултип при наведении и безопасное закрытие (`✕`). Опрос идёт только при открытом окне.
- **Время до полного заряда** — на зарядке крупное время подсвечивается зелёным с подписью **«до полного заряда»**, мощность показана со знаком `+ Вт`, а выше 80% автоматически учитывается замедление зарядки (CV-фаза) по данным контроллера `AvgTimeToFull`.
- **Живой график расхода за последний час** — плавная кривая с цветом по нагрузке (бирюзовый / оранжевый / красный, зелёный при зарядке) и тултипом при наведении мышки (точные Вт, % и время).
- **Раздел «Состояние батареи»** — отдельная карточка с бейджем статуса (`Нормальное` / `Умеренный износ` / `Нужна замена`), шкалой здоровья, фактической и паспортной ёмкостью (`мА·ч`), износом и счётчиком циклов (`x / 1000`).
- **Стабильное примерное время (`~Стаб.` / `Точно`)** — 5-минутное окно с отсечением 15% выбросов, медленный EMA, округление с шагом `5 / 10 / 15 мин` и гистерезис, чтобы прогноз не скакал `1:10 ↔ 2:00`.
- **Автопроверка обновлений с GitHub (`↻ Обновить`)** — сама проверяет новые релизы на `FerumXL/battwatch` (фоном раз в 6 часов и по кнопке), скачивает `.pkg`/`.dmg` в «Загрузки», проверяет файл и открывает установщик.
- **Два прогноза + оценка macOS** — мощность **сейчас**, **сглаженно** и прогноз **по macOS** рядом, плюс остаток энергии (`Вт·ч`), ток (`мА`), напряжение (`В`) и температура (`°C`).
- **Переключатель языков `RU / EN`** — мгновенно меняет язык интерфейса прямо в окне без перезапуска (выбор сохраняется).
- **Нативная иконка и запуск по клику** — кастомная иконка 1024×1024 (`AppIcon.icns`). Клик по иконке в `/Applications`, Launchpad, Spotlight или Dock сразу открывает панель.
- **История за час** — автоматически сохраняется в `~/Library/Application Support/BattWatch/history.json`.
- **Бережный опрос** — интервал `2с / 5с / 10с` с `tolerance` для энергосберегающих пробуждений CPU.

## Сборка из исходников (по желанию)

```bash
git clone https://github.com/FerumXL/battwatch.git
cd battwatch
bash build_app.sh              # собирает build/BattWatch.app
bash scripts/build_release.sh  # собирает установщики .dmg и .pkg
```

CLI-утилита:

```bash
bash build.sh
./build/battwatch-cli --watch
```

## Авторы

- [@FerumXL](https://github.com/FerumXL) — идея, постановка задачи и тестирование на Intel MacBook
- **Antigravity** (Google DeepMind) — архитектура и реализация кода
