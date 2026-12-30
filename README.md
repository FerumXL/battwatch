<p align="center">
  <img src="docs/app-icon.png" width="112" height="112" alt="BattWatch icon" />
</p>

<h1 align="center">BattWatch</h1>

<p align="center">
  🇬🇧 English · 🇷🇺 <a href="README.ru.md">Русская версия</a>
</p>

Lightweight native **macOS Menu Bar** battery monitor built with **Swift + AppKit + IOKit** (~400 KB binary, zero Electron, minimal battery overhead).

Displays your real-time remaining battery life and live power draw right next to the clock (`~1:25 · 10W`), backed by direct `AppleSmartBattery` hardware telemetry.

## Screenshots

<p align="center">
  <img src="docs/screenshot-en-dark.png" width="265" alt="BattWatch English Dark Mode" />
  <img src="docs/screenshot-ru-dark.png" width="265" alt="BattWatch Russian Dark Mode" />
  <img src="docs/screenshot-en-light.png" width="265" alt="BattWatch English Light Mode" />
</p>

<p align="center">
  <sub>Dark Mode (EN) · Dark Mode (RU) · Light Mode (EN)</sub>
</p>

## Download & Install (No Terminal Needed)

- **One-click installer (easiest):** 👉 **[Download `BattWatch-1.7.0-macOS-universal.pkg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.7.0-macOS-universal.pkg)** — open it, click **Continue → Install**; it installs into `/Applications/BattWatch.app` and **launches automatically**.
- **Drag-and-drop:** 👉 **[Download `BattWatch-1.7.0-macOS-universal.dmg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.7.0-macOS-universal.dmg)** — open it, drag **BattWatch** into **Applications**, and double-click to launch.
- Also available on the [Releases page (`v1.7.0`)](https://github.com/FerumXL/battwatch/releases/tag/v1.7.0).

> **First launch tip:** Since this app is not notarized with a paid Apple Developer ID, if macOS says the developer cannot be verified, **Right-click → Open → Open** once.
>
> *Native **Universal Binary (`x86_64` + `arm64`)** — runs natively on both Intel Macs and Apple Silicon (M1/M2/M3/M4) on **macOS 12 Monterey or newer**.*

To start automatically at login: **System Settings → General → Login Items** → add **BattWatch**.

## Previous Versions (Rollback)

Starting with **`v1.4.0`**, every release remains permanently downloadable here so you can easily roll back if a newer version doesn't suit you.

| Version | Compatibility | One-click `.pkg` | Drag-and-drop `.dmg` | Notes |
| --- | --- | --- | --- | --- |
| **v1.7.0** *(current)* | Universal (`x86_64` + `arm64`), macOS 12+ | [Download `.pkg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.7.0-macOS-universal.pkg) | [Download `.dmg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.7.0-macOS-universal.dmg) | [Release notes](https://github.com/FerumXL/battwatch/releases/tag/v1.7.0) |
| **v1.6.0** | Universal (`x86_64` + `arm64`), macOS 12+ | [Download `.pkg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.6.0-macOS-universal.pkg) | [Download `.dmg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.6.0-macOS-universal.dmg) | [Release notes](https://github.com/FerumXL/battwatch/releases/tag/v1.6.0) |
| **v1.5.0** | Universal (`x86_64` + `arm64`), macOS 12+ | [Download `.pkg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.5.0-macOS-universal.pkg) | [Download `.dmg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.5.0-macOS-universal.dmg) | [Release notes](https://github.com/FerumXL/battwatch/releases/tag/v1.5.0) |
| **v1.4.0** | Universal (`x86_64` + `arm64`), macOS 12+ | [Download `.pkg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.4.0-macOS-universal.pkg) | [Download `.dmg`](https://github.com/FerumXL/battwatch/raw/main/releases/BattWatch-1.4.0-macOS-universal.dmg) | [Release notes](https://github.com/FerumXL/battwatch/releases/tag/v1.4.0) |

*(Earlier tags can still be browsed on the [Releases](https://github.com/FerumXL/battwatch/releases) page.)*

## Features

- **Menu Bar Live Indicator** — EMA-smoothed time remaining + real-time wattage (`~1:25 · 10W`), glowing **green** (`⚡ ~1:15 · +28W`) while charging or fully charged on AC.
- **On Battery Since Last Charge** — tracks elapsed runtime since unplugging (persisted in `session.json` and seeded from `pmset -g log` on first run), plus shows the completed last battery run (`start% → end%`) while plugged in.
- **Top Energy Impact (Overall Load, No `sudo`)** — combines Apple's `top` **`POWER`** metric (CPU + idle wakeups), **RAM usage**, and `pmset` **sleep-prevention assertions** (`☀` keeps display on, `☕` prevents sleep) with an overall `CPU % · RAM GB` summary, hover breakdown tooltips, and a safe graceful **Quit (`✕`)** button for non-system apps. Refreshes only while the popover is open.
- **Time to Full Charge** — while charging, BattWatch highlights the ETA in green with a clear **"to full charge"** readout, shows `+W` charging power, and automatically switches to the controller's `AvgTimeToFull` above 80% to account for CV trickle-charge taper.
- **Live 1-Hour Power Graph** — smooth color-coded wattage curve (teal / orange / red by load, green on charge) with interactive hover tooltips (exact Watts, %, and timestamp).
- **Battery Health Section** — dedicated card with condition badge (`Good` / `Fair` / `Service Recommended`), visual health bar, current vs. design capacity (`mAh`), wear percentage and lost `mAh`, and cycle count (`x / 1000`).
- **Stable Approximate ETA (`~Stable` / `Exact`)** — uses a 5-minute trimmed-mean window (drops extreme 15% CPU spikes/dips), slow EMA blending, adaptive rounding (`5 / 10 / 15 min`), and hysteresis deadband so the remaining time stays calm instead of jumping `1:10 ↔ 2:00`.
- **One-Click GitHub Auto-Update (`↻ Update`)** — checks `FerumXL/battwatch` releases automatically in the background (every 6 hours) and on click, downloads the verified `.pkg`/`.dmg` installer into Downloads, and opens it automatically.
- **Two Forecasts + macOS Comparison** — instant draw, EMA-smoothed draw, and macOS system estimate side by side, plus remaining `Wh`, live current (`mA`), voltage (`V`), and temperature (`°C`).
- **RU / EN Language Switcher** — toggle English and Russian directly inside the popover with zero restart (remembered across launches).
- **Click-to-Open App Icon** — ships with a custom 1024×1024 macOS squircle icon (`AppIcon.icns`). Launching or clicking the app icon in `/Applications`, Launchpad, Spotlight, or Dock opens the panel immediately.
- **Persistent 1-Hour History** — saved automatically to `~/Library/Application Support/BattWatch/history.json`.
- **Battery-Friendly Polling** — configurable `2s / 5s / 10s` refresh interval using timer `tolerance` for CPU sleep coalescing.

## Build from Source (Optional)

Requires macOS 12 (Monterey) or newer and Command Line Tools (`swiftc` — full Xcode is **not** required):

```bash
git clone https://github.com/FerumXL/battwatch.git
cd battwatch
bash build_app.sh          # builds build/BattWatch.app
bash scripts/build_release.sh  # builds .dmg & .pkg installers
```

Terminal telemetry tool:

```bash
bash build.sh
./build/battwatch-cli --watch
```

## Project Structure

```
Sources/
  BatteryMonitor.swift        # IOKit AppleSmartBattery reader, stable ETA engine, history storage
  Localization.swift          # RU / EN language strings & formatter helpers
  UpdateChecker.swift         # GitHub Releases auto-update checker & installer downloader
  ProcessMonitor.swift        # Grouped Top-3 CPU/RAM energy hog monitor & safe quit
App/
  PowerGraphView.swift        # CoreGraphics 1-hour wattage sparkline with hover tooltip
  PopoverViewController.swift # Native translucent popover UI & Battery Health card
  main.swift                  # Menu bar controller & launch/reopen handling
CLI/
  main.swift                  # Terminal live readout tool
scripts/
  generate_icon.swift         # Pure Swift .icns generator (16px to 1024px)
  build_release.sh            # Creates .dmg and non-relocatable auto-launch .pkg installers
build_app.sh                  # Builds, generates icon, and ad-hoc signs BattWatch.app
build.sh                      # Builds battwatch-cli
```

## Authors

- [@FerumXL](https://github.com/FerumXL) — concept, feature direction, and testing on Intel MacBook
- **Antigravity** (Google DeepMind) — architecture and implementation
