# Localization

English is the baseline. Simplified Chinese (`zh-Hans`) is a partial preview for the core workout flow (350 of 1,125 exercise names, all 61 category/muscle/equipment terms, 13 of 447 instruction sets); missing entries fall back to English without changing saved workout files, exercise IDs, or custom names.

## Translate UI strings

Edit [ui.tsv](ui.tsv) in UTF-8. Each row has three tab-separated columns: stable key, English phrase, and Simplified Chinese translation.

- English phrases are iOS lookup keys; if you edit one, update its iOS call sites.
- Preserve `{count}` and other format placeholders verbatim.
- Terminology: set = 组, rep = 次, saved routine = 训练模板, personal record = 纪录, log/record activity = 记录.

Regenerate and verify platform resources from the repository root:

```sh
python3 scripts/localize.py
python3 scripts/localize.py --check
```

Commit the generated iOS `Localizable.strings`, Android `ui.xml`, and `locales_config.xml` together. Edit platform permission prompts directly in native resources, and have a fluent speaker review permission and destructive-action copy.

## Review exercise catalog translations

Built-in exercise names, search aliases, muscles, equipment, and instructions live under `catalog/locales/` in [syntax-workout-sdk](https://github.com/sqminus/syntax-workout-sdk). Keep aliases search-only, review all instruction steps together, and never translate custom exercises or Markdown syntax.

With this repo checked out at `../syntax`, run from the SDK root:

```sh
python3 -m unittest catalog/test_sync_catalog.py catalog/test_localize.py
python3 catalog/localize.py ../syntax --locale zh-Hans
python3 catalog/localize.py ../syntax --locale zh-Hans --check
```

Include the SDK commit SHA and exported pack SHA-256 in the PR, update `PACK_SHA256` in `scripts/localize.py`, and rerun `python3 scripts/localize.py --check`. Only the SDK exporter should modify files under `ios/Syntax/Catalog/`.

## Offline locale tests

Run automated locale suites after `bash scripts/fetch-sdk.sh` (see also [android/LOCALE_TESTS.md](../android/LOCALE_TESTS.md)):

```sh
python3 scripts/test-ios.py
(cd android && ./gradlew -PsyntaxLocaleTest=true :app:connectedLocalizationAndroidTest)
```

Manual checks for language-switching PRs (synthetic vault only):

1. Set system language to Simplified Chinese. Search `卧推`, `平板卧推`, and `Bench Press` (all resolve to Bench Press); search `俯身划船` (barbell and dumbbell rows stay separate).
2. Log `周一卧推` with `62.5 kg × 8`, finish, switch back to English, and confirm saved file bytes match before and after switching.
3. Repeat with an unfinished draft, note, and custom exercise; relaunch, confirm draft restores intact, finish once, and verify a single saved file.
4. Check Dynamic Type / large text, VoiceOver / TalkBack labels, and English fallback under Traditional Chinese (`zh-Hant-TW` with English fallback). List untested platforms or screens in the PR.
