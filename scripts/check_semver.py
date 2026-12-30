#!/usr/bin/env python3
"""Verifies semantic-version constraints used by the ecosystem release audit.

These checks back `scripts/check_versions.py`: the ecosystem pins packages with
caret constraints (`pkg: ^X.Y.Z`) and must only advertise versions that pub.dev
can actually resolve. A plain numeric comparison is wrong in both directions
(`1.10.0` vs `1.9.0`, pre-releases vs stable), so the constraint logic lives in
a dedicated SemVer implementation that this suite locks down.

Run:  python scripts/check_semver.py
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_versions import CaretRange, PubSemVer, pin_allows  # noqa: E402


def check(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)


def test_caret_ranges() -> None:
    # `^1.4.0` spans [1.4.0, 2.0.0).
    for version in ("1.4.0", "1.4.9", "1.5.0", "1.9.9", "1.10.0"):
        check(pin_allows("^1.4.0", version) is True, f"^1.4.0 should allow {version}")
    for version in ("1.3.9", "2.0.0", "2.1.0"):
        check(pin_allows("^1.4.0", version) is False, f"^1.4.0 must reject {version}")

    # 0.x minors are breaking: `^0.2.2` spans [0.2.2, 0.3.0).
    check(pin_allows("^0.2.2", "0.2.9") is True, "^0.2.2 should allow 0.2.9")
    check(pin_allows("^0.2.2", "0.3.0") is False, "^0.2.2 must reject 0.3.0")

    # 0.0.x patches are breaking: `^0.0.3` spans [0.0.3, 0.0.4).
    check(pin_allows("^0.0.3", "0.0.3") is True, "^0.0.3 should allow 0.0.3")
    check(pin_allows("^0.0.3", "0.0.4") is False, "^0.0.3 must reject 0.0.4")


def test_prereleases() -> None:
    # A stable lower bound never opts into pre-releases of the next patch.
    check(pin_allows("^1.4.0", "1.4.1-dev.1") is False, "^1.4.0 must reject 1.4.1-dev.1")
    # A pre-release lower bound does opt into pre-releases of its own tuple.
    check(pin_allows("^1.4.0-dev.1", "1.4.0-dev.2") is True, "pre-release opt-in")
    check(pin_allows("^1.4.0-dev.1", "1.4.0") is True, "stable release of opted-in tuple")


def test_ordering_and_numeric_precedence() -> None:
    ordered = [
        "1.9.0",
        "1.10.0-alpha",
        "1.10.0-beta.2",
        "1.10.0-dev.1",
        "1.10.0",
    ]
    parsed = [PubSemVer.try_parse(text) for text in ordered]
    check(all(version is not None for version in parsed), "fixtures must parse")
    sorted_versions = sorted(version for version in parsed if version is not None)
    check(
        [str(version) for version in sorted_versions] == ordered,
        "SemVer ordering must be numeric and pre-release aware",
    )

    # Numeric identifiers sort before alphanumeric ones (SemVer §11.4.4).
    check(
        PubSemVer.try_parse("1.0.0-1") < PubSemVer.try_parse("1.0.0-alpha"),
        "numeric pre-release identifiers must sort before alphanumeric",
    )


def test_invalid_inputs() -> None:
    check(pin_allows(">=1.0.0", "1.0.0") is None, "non-caret pins are not evaluated")
    check(pin_allows("^1.0.0", "not-a-version") is None, "invalid versions are rejected")
    check(CaretRange.parse("1.0.0") is None, "caret prefix is required")


def main() -> int:
    for test in (
        test_caret_ranges,
        test_prereleases,
        test_ordering_and_numeric_precedence,
        test_invalid_inputs,
    ):
        test()
        print(f"[PASS] {test.__name__}")
    print("OK: SemVer caret constraint checks passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
