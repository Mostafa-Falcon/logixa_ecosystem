#!/usr/bin/env python3
"""Ecosystem release verification & isolated downgrade/upgrade runner across all publishable packages."""
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

PUBLISHABLE_PACKAGES: tuple[tuple[str, bool], ...] = (
    ("logixa_router", False),
    ("logixa_math", False),
    ("logixa_logger", False),
    ("logixa_cli", False),
    ("logixa_state", True),
    ("logixa_db_sync", True),
    ("logixa_design_system", True),
)


def run_step(cmd: list[str], cwd: Path) -> bool:
    proc = subprocess.run(cmd, cwd=cwd)
    return proc.returncode == 0


def run_worktree_bounds(pkg_dir: Path, is_flutter: bool) -> bool:
    tmp_dir = Path(tempfile.mkdtemp(prefix=f"lx_bounds_{pkg_dir.name}_"))
    wt_dir = tmp_dir / "wt"
    pub_cmd = (
        "flutter.bat"
        if (is_flutter and sys.platform == "win32")
        else ("flutter" if is_flutter else ("dart.bat" if sys.platform == "win32" else "dart"))
    )
    dart_cmd = "dart.bat" if sys.platform == "win32" else "dart"
    try:
        subprocess.run(
            ["git", "-C", str(pkg_dir), "worktree", "add", "--detach", str(wt_dir), "HEAD"],
            check=True,
            capture_output=True,
        )
        for mode in ("downgrade", "upgrade"):
            print(f"  -> {pkg_dir.name}: pub {mode}")
            for cmd in (
                [pub_cmd, "pub", mode],
                [dart_cmd, "analyze", "--fatal-infos"],
                [pub_cmd, "test", "--reporter", "compact"],
            ):
                if subprocess.run(cmd, cwd=wt_dir).returncode != 0:
                    return False
        return True
    finally:
        subprocess.run(
            ["git", "-C", str(pkg_dir), "worktree", "remove", "--force", str(wt_dir)],
            capture_output=True,
        )
        shutil.rmtree(tmp_dir, ignore_errors=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--packages-root",
        default=str(Path(__file__).resolve().parents[2]),
    )
    parser.add_argument("--live-pub", action="store_true")
    parser.add_argument("--require-tags", action="store_true")
    parser.add_argument(
        "--bounds",
        "--downgrade",
        dest="bounds",
        action="store_true",
        help="Run both `pub downgrade` and `pub upgrade` + analyze + test in detached worktrees for all 7 packages.",
    )
    args = parser.parse_args()
    scripts_dir = Path(__file__).resolve().parent
    root = Path(args.packages_root).resolve()

    checks: list[list[str]] = [
        [sys.executable, str(scripts_dir / "check_dependencies.py"), "--packages-root", str(root)],
        [sys.executable, str(scripts_dir / "check_semver.py")],
        [
            sys.executable,
            str(scripts_dir / "check_versions.py"),
            "--packages-root",
            str(root),
            *(["--live-pub"] if args.live_pub else []),
            *(["--require-tags"] if args.require_tags else []),
        ],
        [sys.executable, str(scripts_dir / "check_api_snapshots.py"), "--packages-root", str(root)],
    ]
    for cmd in checks:
        if not run_step(cmd, scripts_dir.parent):
            return 1

    if args.bounds:
        for name, is_flutter in PUBLISHABLE_PACKAGES:
            print(f"\n=== Lower & upper bound verification: {name} ===")
            if not run_worktree_bounds(root / name, is_flutter):
                print(f"FAIL bound verification for {name}", file=sys.stderr)
                return 1
            print(f"PASS bound verification for {name}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
