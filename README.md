# Syntax

Syntax is a native workout log for iPhone, iPad and Android. Workouts live in a Markdown folder you control. Core logging works offline without an account. The community client includes workout entry, the exercise library, personal records and a 90-day workout list. The list filter never deletes files.

## What the open-source build includes

- iPhone and iPad app, Apple Watch app and the rest-timer Live Activity
- Android app
- Apple Health (HealthKit) and Health Connect integration
- Calendar sync for planned workouts
- AI coach access to the vault through an external `syntax mcp` CLI. The app only copies its config.
- The phone-side Garmin Connect IQ bridge

It does not include the Garmin Connect IQ watch app (source or binary) or proprietary Syntax Pro features. `scripts/check-community.sh` keeps purchase and premium-access code out of this repository.

## Languages

English is the baseline. Simplified Chinese is a partial preview for the core workout flow. The current draft covers 350 of 1,125 exercise names, all 61 category, muscle and equipment terms, and 13 of 447 sets of instructions. These translations still need language and safety review. Missing translations fall back to English. Language changes preserve the original workout files, exercise identifiers and custom names.

See [Contributing](CONTRIBUTING.md) to translate a label, review an exercise or test language switching.

## Build

Use a fresh checkout and a test vault. Install Bash, curl, Python 3 and unzip. From the repository root run

```sh
bash scripts/check-community.sh
python3 scripts/localize.py --check
bash scripts/fetch-sdk.sh
```

The first script checks tracked iOS and Android files for purchase and premium access references. The Python check verifies translated resources and the catalog manifest. The last script downloads the pinned [workout SDK](https://github.com/sqminus/syntax-workout-sdk) release and verifies its checksums. No private token is required.

### Android

Install JDK 17, Android SDK 36 and build tools 36.0.0. Set `ANDROID_HOME`. To run the same native integration tests as CI on Linux, install rustup, then run these commands from a fresh client checkout. Cargo reads the toolchain file in the SDK directory.

```sh
git clone https://github.com/sqminus/syntax-workout-sdk.git syntax-workout-sdk
git -C syntax-workout-sdk checkout --detach "$(cat sdk/syntax-workout-sdk.rev)"
(cd syntax-workout-sdk && cargo build --locked --release -p syntax-workout-uniffi)
export SYNTAX_SDK_HOST_LIBS="$PWD/syntax-workout-sdk/target/release"
(cd android && ./gradlew :app:testDebugUnitTest :app:assembleDebug)
python3 scripts/check-sdk-tests.py
```

For an APK only, run `(cd android && ./gradlew :app:assembleDebug)`. The JVM test suite skips native vault tests when `SYNTAX_SDK_HOST_LIBS` is unset. CI checks the report and fails if those tests were skipped.

### iOS

Use Xcode 26 on macOS with an iPhone simulator running iOS 17 or later. Open `ios/Syntax.xcodeproj` and select the Syntax scheme. To run the simulator tests used by CI, run

```sh
python3 scripts/test-ios.py
```

This selects an available iPhone simulator and runs `SyntaxTests` and `LocalizedWorkoutUITests`. For unit tests only, run `python3 scripts/test-ios.py --unit-only`.

### One-command checks

With [just](https://github.com/casey/just) installed, `just l0` runs the source and translation checks. `just verify-android` and `just verify-ios` run the platform suites above, and `just l1` runs everything CI runs.

Use separate identifiers for your own distributed builds. See [Contributing](CONTRIBUTING.md#use-your-own-identifiers). Community builds contain no store purchase flow or official signing credentials. Send changes through pull requests with signed-off commits under the [DCO](DCO.md). Use synthetic data for tests.

## Licensing

Source code is under [Apache-2.0](LICENSE). See [NOTICE](NOTICE) for third-party data and illustration licenses and [TRADEMARKS.md](TRADEMARKS.md) for the name, icon and logo.
