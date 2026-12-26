# Contributing to Syntax

`sqminus/syntax` is the upstream repository for the open-source community app. Open pull requests here directly.

## Workflow

1. Run `just l0` while editing (`scripts/check-community.sh` keeps purchase and proprietary Syntax Pro code out of `ios/` and `android/`) and `just l1` before opening a PR (see [README.md](README.md#build-and-test)).
2. Keep pull requests focused. State the behavior change, reproduction steps, platforms tested, and any skipped check.
3. Sign off every commit with `git commit -s` under the [Developer Certificate of Origin](DCO.md). CI rejects unsigned commits.
4. Use a disposable synthetic vault (for example `fixtures/vault/`). Never commit or attach personal workout files, credentials, or screenshots with private paths.

## Cross-platform parity

Shared parsing, formatting, and calculation rules live in `syntax-workout-sdk` and are checked against `fixtures/parity/vectors.json` on both platforms. Read [ARCHITECTURE.md](ARCHITECTURE.md) before changing storage, recovery, or editing state machines.

## Use your own identifiers

- **iOS:** copy `ios/Local.xcconfig.example` to `ios/Local.xcconfig` (gitignored) and set `SYNTAX_BUNDLE_IDENTIFIER`, `DEVELOPMENT_TEAM`, `SYNTAX_APPLINKS_DOMAIN`, and optional `SYNTAX_CIQ_APP_UUID` / `SYNTAX_CIQ_URL_SCHEME`. Test, Live Activity, and watch bundle IDs derive from `SYNTAX_BUNDLE_IDENTIFIER`. Simulator builds need no overrides.
- **Android:** pass `-Psyntax.applicationId=com.example.syntax.dev` to Gradle or set `syntax.applicationId` in `~/.gradle/gradle.properties`. Keep the Kotlin package and `namespace` as `com.yuanjiasu.syntax`.

## Localization

For Simplified Chinese UI strings, SDK exercise catalog exports, and offline locale testing, see [localization/README.md](localization/README.md).
