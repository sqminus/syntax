# Contributing to Syntax

`sqminus/syntax` is the upstream repository for the open-source community app. Open pull requests here directly.

## Build prerequisites and commands

Use a fresh checkout and a synthetic test vault (for example `fixtures/vault/`). Install Bash, curl, Python 3, and [just](https://github.com/casey/just).

```sh
just l0              # Community source check + localization check
just verify-android  # JDK 17, Android SDK 36, ANDROID_HOME, rustup
just verify-ios      # macOS, Xcode 26, iOS 17+ iPhone simulator
just l1              # Full CI gate (all of the above)
```

Without `just`, run `bash scripts/check-community.sh`, `python3 scripts/localize.py --check`, `bash scripts/fetch-sdk.sh`, then `python3 scripts/test-ios.py` (`--unit-only` for unit tests) or `(cd android && ./gradlew :app:assembleDebug)`.

## Workflow

1. Run `just l0` while editing (`scripts/check-community.sh` keeps purchase and proprietary Syntax Pro code out of `ios/` and `android/`) and `just l1` before opening a PR.
2. Keep pull requests focused. State the behavior change, reproduction steps, platforms tested, and any skipped check.
3. Sign off every commit with `git commit -s` under the [Developer Certificate of Origin](DCO.md). CI rejects unsigned commits.
4. Never commit or attach personal workout files, credentials, or screenshots with private paths.

## Cross-platform parity

Shared parsing, formatting, and calculation rules live in `syntax-workout-sdk` and are checked against `fixtures/parity/vectors.json` on both platforms. Read [ARCHITECTURE.md](ARCHITECTURE.md) before changing storage, recovery, or editing state machines.

## Use your own identifiers

- **iOS:** copy `ios/Local.xcconfig.example` to `ios/Local.xcconfig` (gitignored) and set `SYNTAX_BUNDLE_IDENTIFIER`, `DEVELOPMENT_TEAM`, `SYNTAX_APPLINKS_DOMAIN`, and optional `SYNTAX_CIQ_APP_UUID` / `SYNTAX_CIQ_URL_SCHEME`. Test, Live Activity, and watch bundle IDs derive from `SYNTAX_BUNDLE_IDENTIFIER`. Simulator builds need no overrides.
- **Android:** pass `-Psyntax.applicationId=com.example.syntax.dev` to Gradle or set `syntax.applicationId` in `~/.gradle/gradle.properties`. Keep the Kotlin package and `namespace` as `com.yuanjiasu.syntax`.

## Localization

For Simplified Chinese UI strings, SDK exercise catalog exports, and offline locale testing, see [localization/README.md](localization/README.md).
