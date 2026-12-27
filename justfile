# One-command local verification. Mirrors .github/workflows/community.yml.

default: l1

# Inner loop: source and translation checks.
l0: verify-checks

# PR gate: everything CI runs.
l1: verify-checks verify-android verify-ios

fetch-sdk:
    bash scripts/fetch-sdk.sh

verify-checks:
    bash scripts/check-community.sh
    python3 scripts/localize.py --check
    python3 scripts/test_check_comments.py
    python3 scripts/check-comments.py

# Builds the pinned SDK host library so native vault tests run instead of skipping.
verify-android: fetch-sdk
    #!/usr/bin/env bash
    set -euo pipefail
    pin=$(cat sdk/syntax-workout-sdk.rev)
    [[ -d syntax-workout-sdk ]] || git clone https://github.com/sqminus/syntax-workout-sdk.git syntax-workout-sdk
    git -C syntax-workout-sdk fetch --quiet origin "$pin"
    git -C syntax-workout-sdk checkout --quiet --detach "$pin"
    (cd syntax-workout-sdk && cargo build --locked --release -p syntax-workout-uniffi)
    export SYNTAX_SDK_HOST_LIBS="$PWD/syntax-workout-sdk/target/release"
    (cd android && ./gradlew :app:testDebugUnitTest :app:assembleDebug)
    python3 scripts/check-sdk-tests.py

verify-ios: fetch-sdk
    python3 scripts/test-ios.py
