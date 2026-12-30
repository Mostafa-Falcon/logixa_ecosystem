#!/usr/bin/env python3
"""Verifies runtime dependency isolation and pure-Dart constraints."""
from __future__ import annotations

import argparse
import re
import sys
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
PURE_DART = {"logixa_math", "logixa_logger", "logixa_router", "logixa_cli"}
CROSS_ALLOWED = {"logixa_ecosystem"}


def parse_dependencies(pubspec: Path) -> tuple[dict[str, str], str]:
    text = pubspec.read_text(encoding="utf-8", errors="replace")
    publish_to = ""
    m_pub = re.search(r"^publish_to:\s*(\S+)", text, re.MULTILINE)
    if m_pub:
        publish_to = m_pub.group(1)

    deps: dict[str, str] = {}
    in_deps = False
    for line in text.splitlines():
        if re.match(r"^dependencies:\s*$", line):
            in_deps = True
            continue
        if re.match(r"^[A-Za-z_][A-Za-z0-9_]*:", line):
            in_deps = False
            continue
        if in_deps:
            m = re.match(r"^\s{2}([A-Za-z_][A-Za-z0-9_]*):\s*(.*)$", line)
            if m:
                deps[m.group(1)] = m.group(2).strip()
    return deps, publish_to


def check_packages(root: Path) -> list[str]:
    errors: list[str] = []
    for pkg in PACKAGES:
        pkg_dir = root / pkg
        pubspec = pkg_dir / "pubspec.yaml"
        if not pubspec.exists():
            errors.append(f"{pkg}: missing pubspec.yaml")
            continue

        deps, publish_to = parse_dependencies(pubspec)
        if pkg not in CROSS_ALLOWED:
            cross = [d for d in deps if d.startswith("logixa_") and d != pkg]
            if cross:
                errors.append(f"{pkg}: forbidden Logixa runtime deps: {cross}")
        elif publish_to != "none":
            errors.append(f"{pkg}: cross-dependent suite must set publish_to: none")

        if pkg in PURE_DART and "flutter" in deps:
            errors.append(f"{pkg}: pure-Dart package declares flutter dependency")

        # Verify no lib/*.dart file imports sibling logixa_* libraries
        lib_dir = pkg_dir / "lib"
        if pkg not in CROSS_ALLOWED and lib_dir.is_dir():
            for dart_file in lib_dir.rglob("*.dart"):
                src = dart_file.read_text(encoding="utf-8", errors="replace")
                for imp in re.findall(r"package:(logixa_[a-z0-9_]+)/", src):
                    if imp != pkg:
                        errors.append(
                            f"{pkg}/{dart_file.relative_to(pkg_dir)} imports sibling package:{imp}/"
                        )
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--packages-root",
        default=str(Path(__file__).resolve().parents[2]),
    )
    args = parser.parse_args()
    errors = check_packages(Path(args.packages_root).resolve())
    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1
    print(f"OK: dependency isolation verified across {len(PACKAGES)} packages.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
