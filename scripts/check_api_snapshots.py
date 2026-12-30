#!/usr/bin/env python3
"""Runs public API snapshot checks across every Logixa package that ships one."""
from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

PACKAGES = (
    "logixa_design_system",
    "logixa_state",
    "logixa_db_sync",
    "logixa_math",
    "logixa_logger",
    "logixa_router",
)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--packages-root",
        default=str(Path(__file__).resolve().parents[2]),
    )
    args = parser.parse_args()
    root = Path(args.packages_root).resolve()
    failures = 0

    for pkg in PACKAGES:
        pkg_dir = root / pkg
        script = pkg_dir / "scripts" / "check_api_snapshot.py"
        if not script.exists():
            print(f"[SKIP] {pkg}: no check_api_snapshot.py")
            continue
        proc = subprocess.run(
            [sys.executable, str(script)],
            cwd=pkg_dir,
            capture_output=True,
            text=True,
            encoding="utf-8",
        )
        if proc.returncode == 0:
            print(f"[PASS] {pkg} snapshot")
        else:
            failures += 1
            detail = (proc.stdout + proc.stderr).strip()
            print(f"[FAIL] {pkg} snapshot:\n{detail}", file=sys.stderr)

    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
