# Android locale regression

Run this test on an unlocked Android 13 (API 33) or newer device or emulator.
Use an arm64-v8a or x86_64 system image and keep the app in the foreground.
Prepare the pinned SDK as described in the repository README.

From the Android directory, build the isolated app and instrumentation APKs:

```sh
./gradlew -PsyntaxLocaleTest=true :app:assembleLocalization :app:assembleLocalizationAndroidTest
```

Run the test on connected devices:

```sh
./gradlew -PsyntaxLocaleTest=true :app:connectedLocalizationAndroidTest
```

The opt-in build uses `com.yuanjiasu.syntax.localetest`. It does not share the
normal app's language settings, internal files or preferences. Use a fresh
test package with default settings and an empty internal vault. The test
restores the original app language and removes its synthetic workout files
in a finally block. If a test is interrupted, reinstall only the isolated
test package before retrying.

The test drives the real Activity and ViewModel, checks the visible exercise
title through Android accessibility, and switches the per-app language via
LocaleManager. It verifies the pre-log draft across an Activity relaunch,
checks that a running rest timer keeps its deadline, and compares the workout
file bytes before and after language changes. Taiwan and Hong Kong Chinese
use an explicit English fallback. The test also checks the saved workout's
title, notes, personal record and previous set. A fresh Activity relaunch
recreates the ViewModel within the same process. OS process termination
requires a separate device check.
