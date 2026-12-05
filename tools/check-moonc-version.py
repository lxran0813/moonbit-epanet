#!/usr/bin/env python3
"""Fail CI when the installed MoonBit compiler is below the minimum supported version (>= 1.0.0-rc1)."""

from __future__ import annotations

import re
import subprocess

MINIMUM_TEXT = "1.0.0-rc1"


def parse_version(text: str):
    match = re.fullmatch(r"v?(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?", text.strip())
    if match is None:
        raise ValueError(f"Invalid version string: {text!r}")
    core = tuple(int(p) for p in match.groups()[:3])
    pre = match.group(4)
    if pre is None:
        return (core, 1, ())
    tokens = []
    for part in pre.split("."):
        for chunk in re.findall(r"\d+|[A-Za-z-]+", part):
            tokens.append((0, int(chunk)) if chunk.isdigit() else (1, chunk.lower()))
    return (core, 0, tuple(tokens))


MINIMUM = parse_version(MINIMUM_TEXT)


def main() -> int:
    result = subprocess.run(
        ["moon", "version", "--all"],
        check=True,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    match = re.search(
        r"(?m)^moonc\s+v?(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)(?=[+\s]|$)",
        result.stdout,
    )
    if match is None:
        raise SystemExit("Cannot find moonc version in `moon version --all` output")
    actual_text = match.group(1)
    if parse_version(actual_text) < MINIMUM:
        raise SystemExit(f"moonc {actual_text} is below required {MINIMUM_TEXT}")
    print(f"PASS moonc version {actual_text} >= {MINIMUM_TEXT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
