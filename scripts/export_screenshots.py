#!/usr/bin/env python3
"""Copies the named UI-test screenshots from `xcresulttool export attachments` into the repository."""
import glob
import json
import os
import re
import subprocess

os.makedirs("Documentation/screenshots", exist_ok=True)
for old in glob.glob("Documentation/screenshots/99-*.jpg"):
    os.remove(old)
for test in json.load(open("build/attachments/manifest.json")):
    for attachment in test.get("attachments", []):
        match = re.match(r"(\d\d-[a-z-]+)", attachment.get("suggestedHumanReadableName", ""))
        if match:
            source = os.path.join("build/attachments", attachment["exportedFileName"])
            target = f"Documentation/screenshots/{match.group(1)}.jpg"
            subprocess.run(["sips", "-Z", "1300", "-s", "format", "jpeg", "-s", "formatOptions", "80", source, "--out", target], check=True)
