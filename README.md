<p align="center">
  <img src="docs/screenshots/icon.png" width="56" alt="Syntax icon">
</p>

<h1 align="center">Syntax</h1>

<p align="center">
  A native workout log for iPhone, iPad, and Android that writes plain Markdown files to a folder you control.
</p>

<p align="center">
  <a href="https://apps.apple.com/app/syntax-fitness/id6759859329">App Store</a> ·
  <a href="https://github.com/sqminus/syntax-site/releases/download/v2.0.1/syntax-2.0.1.apk">Android APK 2.0.1 (beta)</a> ·
  <a href="https://syntax.fitness">syntax.fitness</a> ·
  <a href="ARCHITECTURE.md">Architecture</a> ·
  <a href="#build-and-contribute">Build</a>
</p>

<!-- WHY: waiting on owner -->

<p align="center">
  <sub>iOS · iPadOS · watchOS · Android · Offline-first · Apache-2.0</sub>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/hero-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/hero-light.png">
    <img src="docs/screenshots/hero-light.png" width="960" alt="Syntax workout Markdown file alongside the active iOS workout screen">
  </picture>
</p>

- **Files you own.** Every session is a plain `.workout.md` file in your folder, readable in any text editor and synced with iCloud, Syncthing, or Git.
- **Native on every device.** Built with SwiftUI for iPhone, iPad, Apple Watch, and Live Activities, and Jetpack Compose for Android. Core logging works offline without an account.
- **Works with your tools.** Track full workout history, routines, schedules, goals, and personal records, or point external tools and the `syntax mcp` CLI in [syntax-workout-sdk](https://github.com/sqminus/syntax-workout-sdk) directly at your vault.
- **System integration.** Writes completed sessions to Apple Health (HealthKit) and Health Connect, and publishes planned sessions to your calendar.

## Vault format

```markdown
# 2026-04-12 Upper Push

bodyweight: 76kg
location: Iron Works

## Bench Press
- 60kg × 8 *warmup*
- 80kg × 8 @RPE7
- 80kg × 8 @RPE8 "bar speed solid"

## Incline Dumbbell Press

## Overhead Cable Triceps Extension
```

```text
<vault>/
  workouts/YYYY-MM-DD_HHMMSS.workout.md
  programs/<slug>.md
  next.md
  schedule.md
  goals.md
  exercises.json
```

## Architecture and localization

iOS and Android share one Rust text engine, [syntax-workout-sdk](https://github.com/sqminus/syntax-workout-sdk), over UniFFI. The SDK parses and formats Markdown in memory without touching disk; each client owns file I/O, SHA-256 optimistic concurrency, and crash recovery. See [ARCHITECTURE.md](ARCHITECTURE.md).

English is the baseline language, with a Simplified Chinese (`zh-Hans`) preview that falls back to English without altering workout files. See [localization/README.md](localization/README.md).

## Install

- **iOS, iPadOS, and watchOS:** Download from the [App Store](https://apps.apple.com/app/syntax-fitness/id6759859329).
- **Android (beta):** The newest APK published for download is [2.0.1](https://github.com/sqminus/syntax-site/releases/download/v2.0.1/syntax-2.0.1.apk). Releases in this repository have no APK yet. For 2.0.5, [build from source](#build-and-contribute).

## Build and contribute

```sh
just l0   # Community source and localization checks
just l1   # Full CI gate: l0 + Android unit/SDK tests + iOS simulator tests
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for platform prerequisites, raw build commands, DCO sign-off, and bundle ID overrides.

## License

Source code is licensed under [Apache-2.0](LICENSE). See [NOTICE](NOTICE) for third-party data, illustrations, and SDKs, and [TRADEMARKS.md](TRADEMARKS.md) for the Syntax name, icon, and logo.
