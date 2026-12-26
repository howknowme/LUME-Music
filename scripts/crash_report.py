#!/usr/bin/env python3
"""Summarises simulator crash reports (.ips) so that the reason fits into report.txt."""
import glob
import json
import os
import sys


def frames(stack, images, limit=30):
    for number, frame in enumerate(stack[:limit]):
        index = frame.get("imageIndex", -1)
        image = images[index].get("name", "?") if 0 <= index < len(images) else "?"
        source = f" ({frame['sourceFile']}:{frame.get('sourceLine')})" if frame.get("sourceFile") else ""
        symbol = frame.get("symbol") or hex(frame.get("imageOffset", 0))
        yield f"  {number:2} {image}: {symbol}{source}"


def summary(path):
    with open(path) as handle:
        handle.readline()  # one-line header, then the report itself
        report = json.load(handle)
    images = report.get("usedImages", [])
    lines = [f"=== Crash: {os.path.basename(path)}"]
    for key in ("exception", "termination", "asi"):
        if key in report:
            lines.append(f"{key}: {json.dumps(report[key])[:1500]}")
    if report.get("lastExceptionBacktrace"):
        lines.append("Exception backtrace:")
        lines.extend(frames(report["lastExceptionBacktrace"], images))
    for thread in report.get("threads", []):
        if thread.get("triggered"):
            lines.append("Crashed thread:")
            lines.extend(frames(thread.get("frames", []), images))
    return "\n".join(lines)


folder = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/Library/Logs/DiagnosticReports")
reports = sorted(glob.glob(os.path.join(folder, "LumeMusic*.ips")), key=os.path.getmtime)
if not reports:
    print("No crash report found.")
for path in reports[-2:]:
    try:
        print(summary(path))
    except (ValueError, OSError) as error:
        print(f"Could not read {path}: {error}")
