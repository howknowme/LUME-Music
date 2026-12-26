#!/usr/bin/env python3
"""Turns an xcodebuild log into GitHub annotations and, with a second argument, a text report."""
import re
import sys

log = open(sys.argv[1], encoding="utf-8", errors="replace").read().splitlines()
report = []


def emit(level, title, lines):
    if lines:
        report.extend([f"== {title}", *lines, ""])
        body = "\n".join(lines)[:30000].replace("%", "%25").replace("\r", "").replace("\n", "%0A")
        print(f"::{level} title={title}::{body}")


def unique(items):
    return list(dict.fromkeys(items))


def strip(line):
    return line.replace("/Users/runner/work/", "").strip()


# System frameworks log harmless "errors" that would bury the real ones.
log = [line for line in log if "CoreData:" not in line]
failures = unique(strip(l) for l in log if re.search(r"error: -\[|XCTAssert\w* failed", l))
errors = unique(strip(l) for l in log if re.search(r"(error:|\bfatal error\b|Restarting after unexpected exit|\*\* .*FAILED \*\*)", l))
tests = unique(strip(l) for l in log if re.match(r"\s*Test Case .*(passed|failed|skipped)", l))
failed = [t for t in tests if " failed " in t]
emit("error", "Test failures", failures[:60])
emit("error", "Errors", [e for e in errors if e not in failures][:150])
emit("notice", "Test results", [f"passed={len(tests) - len(failed)} failed={len(failed)}"] + tests)
if errors or failed:
    emit("warning", "Log tail", [strip(l)[:300] for l in log[-60:]])
if len(sys.argv) > 2:
    with open(sys.argv[2], "a", encoding="utf-8") as handle:
        handle.write("\n".join(report) + "\n")
