"""Run the Syntax unit and multilingual UI tests on an available iPhone simulator."""
import argparse
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def iphone(devices):
    candidates = []
    for runtime, group in devices.items():
        match = re.fullmatch(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-([0-9-]+)", runtime)
        if not match:
            continue
        version = tuple(map(int, match[1].split("-")))
        if version < (17,):
            continue
        for device in group:
            if device.get("isAvailable") and ".iPhone-" in device["deviceTypeIdentifier"]:
                candidates.append((version, device["state"] == "Booted", device["udid"]))
    if not candidates:
        raise SystemExit("Install an iPhone simulator with iOS 17 or later in Xcode.")
    return max(candidates)[2]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--unit-only", action="store_true", help="Skip the multilingual UI suite.")
    args = parser.parse_args()
    data = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "--json"])
    udid = iphone(json.loads(data)["devices"])
    targets = ["-only-testing:SyntaxTests"]
    if not args.unit_only:
        targets.append("-only-testing:SyntaxUITests/LocalizedWorkoutUITests")
    subprocess.run([
        "xcodebuild", "-project", "ios/Syntax.xcodeproj", "-scheme", "Syntax",
        "-destination", f"platform=iOS Simulator,id={udid}", *targets, "test",
    ], cwd=ROOT, check=True)
