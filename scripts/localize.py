#!/usr/bin/env python3
"""Generates Localizable.strings from translations.txt and fails on missing keys."""
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Keys built at run time, invisible to the source scan.
DYNAMIC = {"Format", "Duration", "Channels", "File Size", "File Name", "Plays", "Added", "Loudness Gain"}

rows = {}
for line in open(os.path.join(ROOT, "scripts/translations.txt"), encoding="utf-8"):
    if line.strip():
        en, ru, ro = line.rstrip("\n").split("|")
        rows[en] = {"en": en, "ru": ru, "ro": ro}

used = set(DYNAMIC)
for path in glob.glob(os.path.join(ROOT, "LumeMusic/**/*.swift"), recursive=True):
    used |= set(re.findall(r'\bLf?\("((?:[^"\\]|\\.)*)"', open(path, encoding="utf-8").read()))

problems = [f"missing translation: {k}" for k in sorted(used - rows.keys())]
spec = re.compile(r"%[@d]")
for key, values in rows.items():
    for language, text in values.items():
        if spec.findall(text) != spec.findall(key):
            problems.append(f"placeholder mismatch ({language}): {key}")
if problems:
    print("\n".join(problems))
    sys.exit(1)

def escape(s):
    return s.replace("\\", "\\\\").replace('"', '\\"')

for language in ("en", "ru", "ro"):
    folder = os.path.join(ROOT, f"LumeMusic/Localization/{language}.lproj")
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "Localizable.strings"), "w", encoding="utf-8") as out:
        for key in sorted(rows):
            out.write(f'"{escape(key)}" = "{escape(rows[key][language])}";\n')
print(f"{len(rows)} keys, 3 languages")
