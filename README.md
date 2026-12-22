# Syntax

Syntax is a native workout log for iPhone, iPad and Android. Workouts live in a Markdown folder you control. Core logging works offline without an account. The community client includes workout entry, the exercise library, personal records and a 90-day workout list. The list filter never deletes files.

## Build

Use a fresh checkout and a test vault. Install Bash, curl, Python 3 and unzip. From the repository root run

```sh
bash scripts/fetch-sdk.sh
```

The script downloads the pinned [workout SDK](https://github.com/sqminus/syntax-workout-sdk) release and verifies its checksums. No private token is required.

For Android, install JDK 17, Android SDK 36 and build tools 36.0.0. Set ANDROID_HOME and run

```sh
cd android
./gradlew :app:testDebugUnitTest :app:assembleDebug
```

Integration tests requiring a native host library skip unless SYNTAX_SDK_HOST_LIBS points to the host SDK directory.

For iOS use Xcode 26 on macOS. Open ios/Syntax.xcodeproj and select the Syntax scheme and an iPhone simulator. To build the app and test targets from Terminal run

```sh
xcodebuild -project ios/Syntax.xcodeproj -scheme Syntax \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build-for-testing
```

Use separate identifiers for your own distributed builds. Community builds contain no store purchase flow or official signing credentials. Send changes through pull requests with signed-off commits under the [DCO](DCO.md). Use synthetic data for tests.

## Licensing

Source code is under [Apache-2.0](LICENSE). See [NOTICE](NOTICE) for third-party data and illustration licenses and [TRADEMARKS.md](TRADEMARKS.md) for the name, icon and logo.
