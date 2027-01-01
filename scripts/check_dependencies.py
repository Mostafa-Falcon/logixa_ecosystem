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
# The CLI is the one allowed consumer: it dogfoods `logixa_logger` for
# structured command logging. Every other runtime package stays free of
# cross-package dependencies.
SIBLING_ALLOWED = {"logixa_cli": {"logixa_logger"}}


def strip_string_literals(source: str) -> str:
    """Blank out string literals so template text is not mistaken for code.

    Generator templates embed Flutter/sibling imports as plain text; only real
    import directives should count. Line breaks are preserved.
    """
    out: list[str] = []
    i = 0
    n = len(source)
    while i < n:
        ch = source[i]
        is_raw = ch == "r" and i + 1 < n and source[i + 1] in ("'", '"')
        q_idx = i + 1 if is_raw else i
        quote = source[q_idx] if q_idx < n else ""
        if quote not in ("'", '"'):
            out.append(ch)
            i += 1
            continue
        triple = (
            q_idx + 2 < n
            and source[q_idx + 1] == quote
            and source[q_idx + 2] == quote
        )
        delim = quote * 3 if triple else quote
        j = q_idx + len(delim)
        while j < n:
            if not is_raw and source[j] == "\\":
                j += 2
                continue
            if source.startswith(delim, j):
                j += len(delim)
                break
            j += 1
        for k in range(i, min(j, n)):
            out.append("\n" if source[k] == "\n" else " ")
        i = j
    return "".join(out)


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
            allowed = SIBLING_ALLOWED.get(pkg, set())
            cross = [
                d
                for d in deps
                if d.startswith("logixa_") and d != pkg and d not in allowed
            ]
            if cross:
                errors.append(f"{pkg}: forbidden Logixa runtime deps: {cross}")
        elif publish_to != "none":
            errors.append(f"{pkg}: cross-dependent suite must set publish_to: none")

        if pkg in PURE_DART and "flutter" in deps:
            errors.append(f"{pkg}: pure-Dart package declares flutter dependency")

        # Verify no lib/*.dart file imports sibling logixa_* libraries
        lib_dir = pkg_dir / "lib"
        if pkg not in CROSS_ALLOWED and lib_dir.is_dir():
            allowed = SIBLING_ALLOWED.get(pkg, set())
            for dart_file in lib_dir.rglob("*.dart"):
                src = dart_file.read_text(encoding="utf-8", errors="replace")
                code = strip_string_literals(src)
                for imp in re.findall(r"package:(logixa_[a-z0-9_]+)/", code):
                    if imp != pkg and imp not in allowed:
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
