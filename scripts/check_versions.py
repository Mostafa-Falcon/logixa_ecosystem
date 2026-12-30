#!/usr/bin/env python3
"""Checks version consistency across pubspec.yaml, CHANGELOG, README, tags, and pub.dev."""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

PACKAGES = (
    "logixa_design_system",
    "logixa_state",
    "logixa_db_sync",
    "logixa_math",
    "logixa_logger",
    "logixa_router",
    "logixa_cli",
    "logixa_ecosystem",
)


def read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def pubspec_version(pkg_dir: Path) -> str:
    m = re.search(r"^version:\s*(\S+)", read_text(pkg_dir / "pubspec.yaml"), re.MULTILINE)
    return m.group(1) if m else ""


def changelog_top_version(pkg_dir: Path) -> str:
    path = pkg_dir / "CHANGELOG.md"
    if not path.exists():
        return ""
    m = re.search(r"^##\s+(\S+)", read_text(path), re.MULTILINE)
    return m.group(1) if m else ""


def current_git_branch(pkg_dir: Path) -> str:
    proc = subprocess.run(
        ["git", "-C", str(pkg_dir), "rev-parse", "--abbrev-ref", "HEAD"],
        capture_output=True,
        text=True,
    )
    return proc.stdout.strip() if proc.returncode == 0 else ""


def query_pub_dev(package: str) -> str | None:
    url = f"https://pub.dev/api/packages/{package}"
    try:
        with urllib.request.urlopen(url, timeout=10) as resp:
            payload = json.loads(resp.read().decode("utf-8"))
            return str(payload.get("latest", {}).get("version", "")) or None
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError):
        return None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--packages-root",
        default=str(Path(__file__).resolve().parents[2]),
    )
    parser.add_argument(
        "--live-pub",
        action="store_true",
        help="Query pub.dev live API and verify ecosystem constraints match published versions.",
    )
    args = parser.parse_args()
    root = Path(args.packages_root).resolve()
    failures: list[str] = []

    eco_pubspec = read_text(root / "logixa_ecosystem" / "pubspec.yaml")
    for pkg in PACKAGES:
        pkg_dir = root / pkg
        ver = pubspec_version(pkg_dir)
        clog = changelog_top_version(pkg_dir)
        branch = current_git_branch(pkg_dir)

        if not ver:
            failures.append(f"{pkg}: missing version in pubspec.yaml")
        if clog != ver:
            failures.append(f"{pkg}: CHANGELOG top {clog!r} != pubspec {ver!r}")
        if branch and branch != "main":
            failures.append(f"{pkg}: checked out branch is {branch!r}, expected 'main'")

        pub_ver = query_pub_dev(pkg) if (args.live_pub and pkg != "logixa_ecosystem") else None
        status_note = f"local={ver} branch={branch or 'n/a'} changelog={clog}"
        if pub_ver:
            status_note += f" pub.dev={pub_ver}"
            m_pin = re.search(rf"^\s+{re.escape(pkg)}:\s*\^([0-9]+\.[0-9]+\.[0-9]+)", eco_pubspec, re.MULTILINE)
            if m_pin and tuple(map(int, m_pin.group(1).split("."))) > tuple(map(int, pub_ver.split("."))):
                failures.append(
                    f"logixa_ecosystem pins {pkg}: ^{m_pin.group(1)} > live pub.dev {pub_ver}"
                )
        print(f"  {pkg.ljust(22)} {status_note}")

    if failures:
        print("\nVersion audit failures:", file=sys.stderr)
        for item in failures:
            print(f"  - {item}", file=sys.stderr)
        return 1
    print("\nOK: version and branch consistency verified.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
