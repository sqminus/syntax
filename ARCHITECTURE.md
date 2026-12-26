# Architecture

Syntax splits into two native clients and one shared Rust text engine. Both clients read and write the same Markdown folder so a user can move vaults across iOS, Android, iCloud, Syncthing, or Git.

## System boundary

```text
+-------------------------------+      +-------------------------------+
| iOS / iPadOS / Watch / Widget |      | Android (Kotlin / Compose)    |
| SwiftUI, HealthKit, EventKit  |      | SAF, Health Connect           |
| VaultStore + NSFileCoordinator|      | SafVaultStorage + Os.fstat    |
+---------------+---------------+      +---------------+---------------+
                | UniFFI (Swift)                       | UniFFI (Kotlin/JNI)
                +------------------+-------------------+
                                   v
                +--------------------------------------+
                | syntax-workout-sdk (Rust)            |
                | Pure-text parse, edit, format, stats |
                | Zero disk I/O, zero network          |
                +--------------------------------------+
```

`syntax-workout-sdk` takes Markdown strings and returns structured views or candidate Markdown bytes. The clients own every filesystem operation, bookmark, permission, and background timer.

## Vault layout

Every file is UTF-8 plain text inside a user-selected directory:

- `workouts/<name>.workout.md`: completed and active workout logs (new sessions use `YYYY-MM-DD_HHMMSS.workout.md`).
- `workouts/.trash-<name>`: deleted workouts retired in place so a user can recover them from Files. Dotfiles are excluded from workout lists.
- `programs/<slug>.md`: saved workout routines.
- `next.md`: single "Up Next" workout; takes precedence over `schedule.md` until started or cleared.
- `schedule.md`: planned training dates keyed by `YYYY-MM-DD`.
- `goals.md`: training targets and deadlines.
- `exercises.json`: user-defined custom exercises.
- `.syntax/config.yaml`: optional vault metadata.

## Write and crash-recovery invariants

1. **Optimistic concurrency (SHA-256).** Reads return file bytes alongside their SHA-256 digest. Edits pass the expected digest back to storage; if the file changed elsewhere, the write rejects with a conflict instead of silently overwriting external edits.
2. **SDK-only Markdown bytes.** Clients never hand-assemble workout Markdown. Every edit runs through `syntax-workout-sdk` to produce candidate bytes before touching storage.
3. **Recovery journal.** Both platforms persist a pending edit candidate to app-private storage (`RecoveryJournal`) before writing to the vault. On relaunch after a crash or killed process, recovery checks whether the vault already matches the candidate, retries once if the vault still matches the base digest, or holds the edit for user review on conflict.
4. **iOS storage (`VaultStore`).** Accesses security-scoped bookmarks through `NSFileCoordinator` using a shared concurrent work queue and serial timer queue, serializes vault-wide operations through a cancellation-aware FIFO lock (with non-cancellable cleanup on `close()`), replaces files atomically (falling back to atomic `Data.write` when `replaceItemAt` fails), and returns unified `Result<T, VaultError>`.
5. **Android storage (`SafVaultStorage`).** Works over Android Storage Access Framework (`DocumentFile`), which has no atomic replace. Writes stage a new file, verify bytes and `Os.fstat` device/inode identity, and use idempotent `writeRevision` checks. If an edit is interrupted after backing up the original file, `recoverEdits` restores the original from backup on the next directory scan (pending edit candidates recover through `RecoveryJournal`). Retired edits and deletions move to `.trash-*` files.
6. **Separated editing models (iOS).** Live workouts run in `ActiveWorkoutModel` with an explicit `WorkoutPhase` enum (`idle`, `staged`, `savingFirstSet`, `active`, `finishing`, `closing`). Editing a past workout uses `SavedWorkoutEditor`, which cannot hold live timers, HealthKit sessions, or Live Activities.

## Codemap

- `ios/Syntax/`: iPhone and iPad app (`Active/`, `History/`, `Planning/`, `Start/`, `Library/`, `Catalog/`, `Edit/`, `Watch/`, `Diagnostics/`).
- `ios/SyntaxWatch/`, `ios/SyntaxLiveActivity/`: Apple Watch companion and rest-timer Live Activity.
- `ios/SyntaxTests/`, `ios/SyntaxUITests/`: XCTest unit suite (including vault, recovery, editor, parity, and diagnostics tests) and multilingual UI tests.
- `android/app/`: Kotlin/Compose app (`vault/` for SAF + `RecoveryJournal`, `ui/` for screens, `domain/` for SDK adapters and catalog localization).
- `sdk/`: pinned SDK commit (`syntax-workout-sdk.rev`), release checksums (`SHA256SUMS`), and generated UniFFI bindings (`generated/`).
- `fixtures/`: synthetic test vault (`fixtures/vault/`) and cross-platform parsing/formatting parity vectors (`fixtures/parity/vectors.json`).
- `localization/`: source string table (`ui.tsv`) and workflow notes (`README.md`).
- `scripts/`: `check-community.sh`, `fetch-sdk.sh`, `localize.py`, `test-ios.py`, `check-sdk-tests.py`.

## Community boundary

- `scripts/check-community.sh` fails CI if purchase, billing, or proprietary Syntax Pro symbols enter `ios/` or `android/`.
- `ios/Config.xcconfig` holds default bundle, Associated Domains, and Garmin Connect IQ identifiers (`SYNTAX_BUNDLE_IDENTIFIER`, `SYNTAX_APPLINKS_DOMAIN`, `SYNTAX_CIQ_APP_UUID`, `SYNTAX_CIQ_URL_SCHEME`). Forks override them in an untracked `ios/Local.xcconfig` (see `ios/Local.xcconfig.example`).
