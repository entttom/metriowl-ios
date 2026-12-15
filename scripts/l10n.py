#!/usr/bin/env python3
"""Keeps the string catalog in step with the code.

Every text in the app is written as L("English text") or L("Format %lld", n). This script collects those keys from
the Swift sources and builds Packages/MetriOwlKit/Sources/Strings/Resources/Localizable.xcstrings from
Localization/translations.json, which holds the German text for each key (and, for plural keys, both languages).

    scripts/l10n.py          rebuild the catalog
    scripts/l10n.py --check  fail if a key has no German text or the catalog is out of date (used by `make check`)

translations.json entries:
    "Today": "Heute"
    "%lld open": {"en": {"one": "%lld open", "other": "%lld open"}, "de": {"one": "%lld offen", "other": "%lld offen"}}
    "key": {"en": "English text if it differs from the key", "de": "..."}
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCES = [ROOT / "Packages/MetriOwlKit/Sources", ROOT / "App", ROOT / "Widgets", ROOT / "NotificationService"]
CATALOG = ROOT / "Packages/MetriOwlKit/Sources/Strings/Resources/Localizable.xcstrings"
TRANSLATIONS = ROOT / "Localization/translations.json"
CALL = re.compile(r'\bL\(\s*"((?:[^"\\]|\\.)*)"')


def keys_in_code():
    found = {}
    for base in SOURCES:
        for path in sorted(base.rglob("*.swift")):
            for match in CALL.finditer(path.read_text(encoding="utf-8")):
                key = bytes(match.group(1), "utf-8").decode("unicode_escape").encode("latin-1").decode("utf-8")
                if "\\(" in match.group(1):
                    sys.exit(f"{path}: interpolation in L(\"{match.group(1)}\"); use a format key and arguments")
                found.setdefault(key, str(path.relative_to(ROOT)))
    return found


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def localization(value):
    if isinstance(value, dict):
        return {"variations": {"plural": {form: unit(text) for form, text in value.items()}}}
    return unit(value)


def build(keys, translations):
    strings = {}
    missing = []
    for key in sorted(keys):
        entry = translations.get(key)
        if entry is None:
            missing.append(f"{key}  ({keys[key]})")
            continue
        if isinstance(entry, str):
            en, de = key, entry
        else:
            en, de = entry.get("en", key), entry["de"]
        strings[key] = {"extractionState": "manual", "localizations": {"en": localization(en), "de": localization(de)}}
    return {"sourceLanguage": "en", "strings": strings, "version": "1.0"}, missing


def main():
    check = "--check" in sys.argv
    keys = keys_in_code()
    translations = json.loads(TRANSLATIONS.read_text(encoding="utf-8"))
    catalog, missing = build(keys, translations)
    unused = sorted(set(translations) - set(keys))
    text = json.dumps(catalog, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    if missing:
        print("Keys without German text in Localization/translations.json:")
        print("\n".join("  " + m for m in missing))
    if unused:
        print("Unused keys in Localization/translations.json:")
        print("\n".join("  " + u for u in unused))
    if check:
        current = CATALOG.read_text(encoding="utf-8") if CATALOG.exists() else ""
        if current != text:
            print("Localizable.xcstrings is out of date: run scripts/l10n.py")
            sys.exit(1)
        sys.exit(1 if missing or unused else 0)
    CATALOG.write_text(text, encoding="utf-8")
    print(f"{len(catalog['strings'])} keys written")
    sys.exit(1 if missing else 0)


if __name__ == "__main__":
    main()
