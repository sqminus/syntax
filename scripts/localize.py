#!/usr/bin/env python3
"""Compile the shared UI translations to native resources. No build-time downloads."""
import argparse
import csv
import hashlib
import json
import re
from pathlib import Path
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "android/app/src/main/res"
LOCALES = {"en": "", "zh-Hans": "-b+zh+Hans"}


# WORKAROUND: The app's binary SDK pin predates the translation exporter. Lock the reviewed
# export independently until the source can be fetched at a published revision.
PACK_SHA256 = {
    "zh-Hans": "f5f265889be3ac8af6e0d2cfa1d632756d80bdf4645067bb75618ffd21f1e234",
}


def compact(value):
    return json.dumps(value, separators=(",", ":"), ensure_ascii=False).encode()


def digest(data):
    return hashlib.sha256(data).hexdigest()


def check_catalog(root):
    folder = root / "ios/Syntax/Catalog"
    pin = (root / "sdk/syntax-workout-sdk.rev").read_text().strip()
    if not re.fullmatch("[0-9a-f]{40}", pin):
        raise ValueError("Invalid SDK pin")
    catalog = (folder / "exercise-catalog.json").read_bytes()
    exercises = json.loads(catalog)["exercises"]
    by_id = {row["id"]: row for row in exercises}
    if len(by_id) != len(exercises):
        raise ValueError("Duplicate catalog ID")
    mapping = [[key, by_id[key]["name"]] for key in sorted(by_id)]
    expected = set()
    for locale, checksum in PACK_SHA256.items():
        path = folder / f"exercise-l10n-{locale}.json"
        manifest = path.with_suffix(".manifest.json")
        expected.update([path, manifest])
        data = path.read_bytes()
        if digest(data) != checksum:
            raise ValueError(f"{locale}: pack changed. Verify the SDK export before updating PACK_SHA256.")
        pack = json.loads(data)
        if pack["schema"] != 1 or pack["locale"] != locale or locale not in LOCALES:
            raise ValueError(f"{locale}: unsupported pack")
        for key, entry in pack["exercises"].items():
            if key not in by_id:
                raise ValueError(f"{locale}: missing catalog ID {key}")
            if "instructions" in entry:
                steps = by_id[key].get("instructions", [])
                if (len(steps) != len(entry["instructions"])
                        or digest(compact(steps)) != entry["sourceInstructionsSha256"]):
                    raise ValueError(f"{locale}: stale steps for {key}")
        meta = dict(schema=1, locale=locale, mappingSha256=digest(compact(mapping)),
                    catalogSha256=digest(catalog), packSha256=checksum, sdk=pin)
        if manifest.read_bytes() != compact(meta) + b"\n":
            raise ValueError(f"{locale}: stale catalog manifest. Re-export from the SDK.")
    if set(folder.glob("exercise-l10n-*.json")) != expected:
        raise ValueError("Unexpected catalog pack or manifest")


def read_table(path):
    with path.open(encoding="utf-8", newline="") as source:
        reader = csv.reader(source, delimiter="\t", quoting=csv.QUOTE_NONE)
        if next(reader, []) != ["key", *LOCALES]:
            raise ValueError("Expected key and locale columns in " + str(path))
        rows = {}
        english = set()
        for line, fields in enumerate(reader, 2):
            key, *values = fields or [""]
            if not re.fullmatch("[a-z][a-z0-9_]*", key) or key in rows:
                raise ValueError(f"Line {line}: invalid or duplicate key {key!r}")
            if len(values) != len(LOCALES) or any(not v.strip() for v in values):
                raise ValueError(f"Line {line}: missing or extra translation for {key}")
            if values[0] in english:
                raise ValueError(f"Line {line}: duplicate iOS key {values[0]}")
            english.add(values[0])
            for value in values:
                if (value.count("{count}") != values[0].count("{count}") or
                        value.count("{count}") > 1 or re.search(r"[{}%]", value.replace("{count}", ""))):
                    raise ValueError(f"Line {line}: invalid placeholder for {key}")
            rows[key] = dict(zip(LOCALES, values))
        if not rows:
            raise ValueError("No UI messages in " + str(path))
        return rows


def swift(value):
    return json.dumps(value.replace("{count}", "%lld"), ensure_ascii=False)


def android(value):
    value = value.replace("{count}", "%1$d").replace("\\", "\\\\").replace('"', '\\"')
    return '"' + escape(value) + '"'


def outputs(rows):
    for locale, suffix in LOCALES.items():
        xml = ["<resources>"]
        strings = []
        for key, values in rows.items():
            xml.append(f'    <string name="ui_{key}">{android(values[locale])}</string>')
            strings.append(f'{swift(values["en"])} = {swift(values[locale])};')
        yield RES / f"values{suffix}/ui.xml", "\n".join(xml + ["</resources>", ""])
        yield ROOT / f"ios/Syntax/{locale}.lproj/Localizable.strings", "\n".join(strings) + "\n"
    config = ['<locale-config xmlns:android="http://schemas.android.com/apk/res/android">']
    config.extend(f'    <locale android:name="{locale}" />' for locale in LOCALES)
    yield RES / "xml/locales_config.xml", "\n".join(config + ["</locale-config>", ""])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    try:
        if args.check:
            check_catalog(ROOT)
        rows = read_table(ROOT / "localization/ui.tsv")
    except (OSError, KeyError, ValueError) as error:
        parser.error(str(error))
    for path, content in outputs(rows):
        if args.check:
            if not path.exists() or path.read_bytes() != content.encode():
                raise SystemExit(f"Run python3 scripts/localize.py to refresh {path.relative_to(ROOT)}")
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(content.encode())
    print(f"{len(rows)} UI messages across {len(LOCALES)} locales")


if __name__ == "__main__":
    main()
