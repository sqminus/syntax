#!/usr/bin/env bash
# Check tracked client sources and build metadata before fetching the SDK.
set -euo pipefail
cd "$(dirname "$0")/.."

# Print paths only. git grep returns 1 for no matches and >1 on errors.
status=0
git grep -IilE \
  -e 'StoreKit|SKPayment|com\.apple\.InAppPurchase' \
  -e 'com\.android\.(billingclient|vending\.BILLING)|BillingClient' \
  -e 'syntax_pro_|ProAccessPolicy|ProEntitlement|ProPaywall|ProGate|Syntax Pro' \
  -- ios android || status=$?
case "$status" in
  0) echo "Remove purchase or premium access references from the community client." >&2; exit 1 ;;
  1) echo "Community source check passed." ;;
  *) exit "$status" ;;
esac
