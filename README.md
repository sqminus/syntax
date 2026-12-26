# Syntax

Syntax is a native workout log for iPhone, iPad, and Android that stores workouts as plain Markdown files in a folder you control. Core logging works offline without an account.

## Vault format

```markdown
# 2026-06-01 Sample Strength Session

bodyweight: 75kg
duration: 45min

## Bench Press
- 40kg × 8 *warmup*
- 60kg × 6 @RPE8 "steady reps"

### Plank
- 45s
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

## Scope

Included:

- iOS, iPadOS, Apple Watch, and Live Activity clients (`ios/`)
- Android client (`android/`)
- Apple Health (HealthKit), Health Connect, and calendar sync for planned workouts
- Phone-side Garmin Connect IQ bridge
- AI coach config copy for the external `syntax mcp` CLI in [syntax-workout-sdk](https://github.com/sqminus/syntax-workout-sdk)
- Workout logging, exercise library, personal records, and a 90-day workout list (the filter never deletes files)

Not included:

- Garmin Connect IQ watch app source or binary
- Proprietary Syntax Pro or purchase code (blocked by `scripts/check-community.sh`)

English is the baseline language. Simplified Chinese (`zh-Hans`) is a partial preview (350 of 1,125 exercise names, 61 category/muscle/equipment terms, 13 of 447 instruction sets) that falls back to English without altering workout files. See [localization/README.md](localization/README.md).

## Architecture

iOS and Android share one Rust core, [syntax-workout-sdk](https://github.com/sqminus/syntax-workout-sdk), over UniFFI. The SDK parses and transforms Markdown text in memory and never touches disk. Each client owns file I/O, optimistic concurrency, crash recovery, and OS integrations. See [ARCHITECTURE.md](ARCHITECTURE.md).

## Build and test

Use a fresh checkout and a synthetic test vault. Prerequisites: Bash, curl, Python 3, and [just](https://github.com/casey/just).

```sh
just l0   # Community source check + localization check
just l1   # Full CI gate: l0 + Android unit/SDK tests + iOS simulator tests
```

Platform-only targets: `just verify-android` (JDK 17, Android SDK 36, `ANDROID_HOME`, rustup) and `just verify-ios` (macOS, Xcode 26, iOS 17+ iPhone simulator).

Without `just`, run `bash scripts/check-community.sh`, `python3 scripts/localize.py --check`, `bash scripts/fetch-sdk.sh`, then `python3 scripts/test-ios.py` (`--unit-only` for unit tests) or `(cd android && ./gradlew :app:assembleDebug)`.

See [CONTRIBUTING.md](CONTRIBUTING.md) for DCO sign-off, identifier overrides for your own builds, and PR rules.

## Licensing

Source code is licensed under [Apache-2.0](LICENSE). See [NOTICE](NOTICE) for third-party data, illustrations, and SDKs, and [TRADEMARKS.md](TRADEMARKS.md) for the Syntax name, icon, and logo.
