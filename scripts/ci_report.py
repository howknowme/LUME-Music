#!/usr/bin/env python3
"""Turns an xcodebuild log into GitHub annotations, readable through the REST API."""
import re
import sys

log = open(sys.argv[1], encoding="utf-8", errors="replace").read().splitlines()

def emit(level, title, lines):
    if lines:
        body = "\n".join(lines)[:30000].replace("%", "%25").replace("\r", "").replace("\n", "%0A")
        print(f"::{level} title={title}::{body}")

def unique(items):
    return list(dict.fromkeys(items))

strip = lambda s: s.replace("/Users/runner/work/", "").strip()
errors = unique(strip(l) for l in log if re.search(r"(error:|\bfatal error\b|Restarting after unexpected exit|\*\* .*FAILED \*\*)", l))
tests = unique(strip(l) for l in log if re.match(r"\s*Test Case .*(passed|failed|skipped)", l))
failed = [t for t in tests if " failed " in t]
emit("error", "Errors", errors[:150])
emit("notice", "Test results", [f"passed={len(tests) - len(failed)} failed={len(failed)}"] + tests)
if errors or failed:
    emit("warning", "Log tail", [strip(l)[:300] for l in log[-60:]])
