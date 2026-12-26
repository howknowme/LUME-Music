#!/usr/bin/env python3
"""Prints the UDID of an iPhone simulator on the newest installed iOS 26 or later runtime."""
import json
import re
import subprocess
import sys

listing = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"])
devices = json.loads(listing)["devices"]
found = []
for runtime, entries in devices.items():
    version = re.search(r"SimRuntime\.iOS-(\d+)-(\d+)", runtime)
    if version and int(version.group(1)) >= 26:
        for device in entries:
            if device["name"].startswith("iPhone"):
                number = (int(version.group(1)), int(version.group(2)))
                found.append((number, "Pro" in device["name"], device["name"], device["udid"]))
if not found:
    sys.exit("error: no iPhone simulator with iOS 26 or later. Installed runtimes: " + ", ".join(devices))
number, _, name, udid = max(found)
print(f"Simulator: {name}, iOS {number[0]}.{number[1]}", file=sys.stderr)
print(udid)
