# Contributing to Syntax

`sqminus/syntax` is the upstream source of truth for the open-source community app. Downstream and private distributions consume it. Open external pull requests here directly.

Start with the [build and test instructions](README.md#build). `just l0` runs the quick checks and `just l1` runs the full local gate (see [One-command checks](README.md#one-command-checks)). GitHub Actions runs the same checks on every pull request and rejects commits without a `Signed-off-by:` trailer. Use a disposable vault with synthetic data. Never attach personal workout files, credentials or screenshots showing private paths.

Keep each pull request focused. Describe the behavior, how to reproduce it, the platforms tested and any skipped checks. Sign off your own commits with `git commit -s` under the [Developer Certificate of Origin](DCO.md).

## Use your own identifiers

On iOS, copy `ios/Local.xcconfig.example` to `ios/Local.xcconfig` (ignored by git) and set `SYNTAX_BUNDLE_IDENTIFIER`, `DEVELOPMENT_TEAM` and `SYNTAX_APPLINKS_DOMAIN`. Test, Live Activity and watch bundle IDs follow the app ID. Simulator builds need none of these.

On Android, pass `-Psyntax.applicationId=com.example.syntax.dev` to Gradle or set `syntax.applicationId` in `~/.gradle/gradle.properties`. The Kotlin package and `namespace` stay `com.yuanjiasu.syntax`.

## Translate the interface

Edit [localization/ui.tsv](localization/ui.tsv) with a UTF-8 text editor. Each row contains a stable key, the English phrase and its Simplified Chinese translation, separated by tabs. English phrases also serve as iOS lookup keys. If you change one, update its call sites. Use a whole phrase and keep the same `{count}` placeholder where present. Translate a set as 组, a rep as 次 and a saved routine as 训练模板. Use 纪录 for a personal record and 记录 for logging an activity.

From the client root, regenerate the resources and verify the result.

```sh
python3 scripts/localize.py
python3 scripts/localize.py --check
```

Include the generated iOS `Localizable.strings`, Android `ui.xml` and `locales_config.xml` changes in the same pull request. Edit platform-specific permission text in the native resources. Ask a fluent reviewer to check the wording in context, especially permission prompts and destructive actions.

## Review an exercise

Maintain translations for built-in names, search aliases, muscle groups, equipment and instructions in the [workout SDK](https://github.com/sqminus/syntax-workout-sdk) under `catalog/locales/`. Use the stable exercise ID. Review all steps together against the original instructions. Keep aliases for search only. Never translate custom exercises or rewrite the Markdown format.

Use an SDK checkout containing the translation exporter and the client's pinned commit. The current binary pin predates the exporter. With the client checked out at `../syntax`, run these commands from the SDK root.

```sh
python3 -m unittest catalog/test_sync_catalog.py catalog/test_localize.py
python3 catalog/localize.py ../syntax --locale zh-Hans
python3 catalog/localize.py ../syntax --locale zh-Hans --check
```

Review the changed IDs and ambiguous labels. Include the SDK source revision and exported SHA-256 in the pull request. After review, update `PACK_SHA256` in the client's `scripts/localize.py` and rerun the client check. Both platforms share the exported pack and manifest under `ios/Syntax/Catalog/`. Only the SDK exporter should change these files. The client check verifies the locked bytes, catalog, instructions and manifest. Re-exporting from source is a separate check.

## Test the workflow offline

Run the iPhone simulator tests from the client root with Xcode installed. For Android, connect a test device or emulator running API 33 or later. The Android command installs a build with its own application ID and storage. Run the SDK setup in the README before either command.

```sh
python3 scripts/test-ios.py
(cd android && ./gradlew -PsyntaxLocaleTest=true :app:connectedLocalizationAndroidTest)
```

Use the following checks for features and system-language changes that need manual verification.

1. In a synthetic vault, select Simplified Chinese through system language settings. Search for 卧推, 平板卧推 and Bench Press. Each should lead to the same bench press entry. Search for 俯身划船 and verify that barbell and dumbbell rows remain separate choices.
2. Name a workout 周一卧推, log 62.5 kg × 8, finish and switch back to English. Check the title, history, personal record and previous weight. Compare the saved file before and after changing language. Its bytes should match.
3. Repeat with an unfinished draft, a note and a custom exercise. Restart the app, check that the draft is intact and finish once. Confirm there is a single saved workout.
4. Check large text, screen reader labels and English fallback for untranslated entries. Use an English-only app-language list and a Traditional Chinese system with English as the next preferred language to check the catalog fallback. Record the device, OS, selected language and results. Include synthetic screenshots when helpful.

The Simplified Chinese preview still needs language and safety review. Coverage of phone and tablet screens, permissions, accessibility, watch features and extensions is incomplete. List untested surfaces explicitly.
