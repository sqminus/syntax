# Security policy

## Report a vulnerability

Report privately through [GitHub private vulnerability reporting](https://github.com/sqminus/syntax/security/advisories/new). Do not open a public issue, pull request or discussion for a suspected vulnerability.

Include the affected platform and version or commit, reproduction steps and the impact you observed. Use a synthetic vault. Never attach personal workout files, health data, credentials or signing material.

We aim to acknowledge reports within 7 days and will coordinate a fix and disclosure date with you.

## Scope

- Reading and writing HealthKit (iOS, watchOS) and Health Connect (Android) data, including permission handling and data written to the wrong record or app.
- The local Markdown vault: path traversal, writes outside the chosen folder, data loss, and parsing of untrusted workout files.
- Verification of the pinned workout SDK binaries by `scripts/fetch-sdk.sh` against `sdk/SHA256SUMS` and `sdk/syntax-workout-sdk.rev`.
- Universal links, URL schemes, calendar sync, the MCP config snippet and the Connect IQ phone-side bridge.

Vulnerabilities in the workout SDK itself belong in [sqminus/syntax-workout-sdk](https://github.com/sqminus/syntax-workout-sdk/security/advisories/new). Third-party SDKs such as Garmin Connect IQ should be reported to their vendors.
