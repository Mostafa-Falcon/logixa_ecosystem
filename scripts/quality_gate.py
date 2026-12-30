#!/usr/bin/env python3
"""Entrypoint wrapper running the workspace quality gate and dependency audit."""
from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--packages-root",
        default=str(Path(__file__).resolve().parents[2]),
    )
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()

    root = Path(args.packages_root).resolve()
    workspace_gate = root / "scripts" / "quality_gate.py"
    eco_scripts = Path(__file__).resolve().parent

    dep_proc = subprocess.run(
        [sys.executable, str(eco_scripts / "check_dependencies.py"), "--packages-root", str(root)],
    )
    if dep_proc.returncode != 0:
        return dep_proc.returncode

    if workspace_gate.exists():
        cmd = [sys.executable, str(workspace_gate), "--packages-root", str(root)]
        if args.json:
            cmd.append("--json")
        return subprocess.run(cmd).returncode
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
