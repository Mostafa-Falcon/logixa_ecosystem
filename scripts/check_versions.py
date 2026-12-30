#!/usr/bin/env python3
"""Checks version consistency across pubspec.yaml, CHANGELOG, README, Git tags, and pub.dev."""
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


def readme_install_version(pkg_dir: Path, package: str) -> str:
    path = pkg_dir / "README.md"
    if not path.exists():
        return ""
    m = re.search(
        rf"{re.escape(package)}:\s*\^([0-9]+\.[0-9]+\.[0-9]+)",
        read_text(path),
    )
    return m.group(1) if m else ""


def current_git_branch(pkg_dir: Path) -> str:
    proc = subprocess.run(
        ["git", "-C", str(pkg_dir), "rev-parse", "--abbrev-ref", "HEAD"],
        capture_output=True,
        text=True,
    )
    return proc.stdout.strip() if proc.returncode == 0 else ""


def tag_points_to_head(pkg_dir: Path, version: str) -> bool | None:
    head = subprocess.run(
        ["git", "-C", str(pkg_dir), "rev-parse", "HEAD"],
        capture_output=True,
        text=True,
    )
    tag = subprocess.run(
        ["git", "-C", str(pkg_dir), "rev-list", "-n", "1", f"v{version}"],
        capture_output=True,
        text=True,
    )
    if head.returncode != 0:
        return None
    if tag.returncode != 0 or not tag.stdout.strip():
        return False
    return tag.stdout.strip() == head.stdout.strip()


def query_pub_dev(package: str) -> str | None:
    url = f"https://pub.dev/api/packages/{package}"
    try:
        with urllib.request.urlopen(url, timeout=10) as resp:
            payload = json.loads(resp.read().decode("utf-8"))
            return str(payload.get("latest", {}).get("version", "")) or None
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError):
        return None


# --- Semantic version constraint checks -------------------------------------
#
# The ecosystem pins `pkg: ^X.Y.Z` and must only advertise versions that
# pub.dev can actually serve. A plain numeric comparison (`(1, 5, 0) > (1, 4,
# 1)`) is wrong in two directions: it treats `1.10.0` as older than `1.9.0`
# and it cannot tell a pre-release (`1.5.0-dev.1`) from a stable release.
#
# What we need is: "does the caret constraint declared in the ecosystem
# pubspec match the version currently published on pub.dev?" The constraint
# is satisfied by a published version when the published version lies inside
# the caret interval [floor, ceiling). That is exactly `PubSemVer.allows`.

_SEMVER_RE = re.compile(
    r"^(?P<major>0|[1-9]\d*)\.(?P<minor>0|[1-9]\d*)\.(?P<patch>0|[1-9]\d*)"
    r"(?:-(?P<pre>[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?"
    r"(?:\+(?P<build>[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$"
)


class PubSemVer:
    """A strict SemVer 2.0.0 version with the ordering rules pub uses."""

    __slots__ = ("major", "minor", "patch", "pre")

    def __init__(self, major: int, minor: int, patch: int, pre: tuple[str, ...] = ()):
        self.major = major
        self.minor = minor
        self.patch = patch
        self.pre = pre

    @classmethod
    def try_parse(cls, raw: str) -> "PubSemVer | None":
        match = _SEMVER_RE.match(raw.strip())
        if not match:
            return None
        pre = tuple(match.group("pre").split(".")) if match.group("pre") else ()
        return cls(int(match.group("major")), int(match.group("minor")), int(match.group("patch")), pre)

    @property
    def is_prerelease(self) -> bool:
        return bool(self.pre)

    def _compare_pre(self, other: "PubSemVer") -> int:
        # A version without a pre-release has higher precedence than one with.
        if not self.pre and not other.pre:
            return 0
        if not self.pre:
            return 1
        if not other.pre:
            return -1
        for a, b in zip(self.pre, other.pre):
            a_num, b_num = a.isdigit(), b.isdigit()
            if a_num and b_num:
                if int(a) != int(b):
                    return -1 if int(a) < int(b) else 1
            elif a_num != b_num:
                # Numeric identifiers always have lower precedence than
                # alphanumeric ones (SemVer 2.0.0 §11.4.4).
                return -1 if a_num else 1
            elif a != b:
                return -1 if a < b else 1
        if len(self.pre) != len(other.pre):
            return -1 if len(self.pre) < len(other.pre) else 1
        return 0

    def compare(self, other: "PubSemVer") -> int:
        for a, b in ((self.major, other.major), (self.minor, other.minor), (self.patch, other.patch)):
            if a != b:
                return -1 if a < b else 1
        return self._compare_pre(other)

    def __lt__(self, other: "PubSemVer") -> bool:
        return self.compare(other) < 0

    def __le__(self, other: "PubSemVer") -> bool:
        return self.compare(other) <= 0

    def __eq__(self, other: object) -> bool:
        return isinstance(other, PubSemVer) and self.compare(other) == 0

    def __hash__(self) -> int:
        return hash((self.major, self.minor, self.patch, self.pre))

    def __str__(self) -> str:
        text = f"{self.major}.{self.minor}.{self.patch}"
        if self.pre:
            text += "-" + ".".join(self.pre)
        return text


class CaretRange:
    """`^X.Y.Z` -> [X.Y.Z, next breaking version)."""

    def __init__(self, minimum: PubSemVer):
        self.minimum = minimum

    @classmethod
    def parse(cls, raw: str) -> "CaretRange | None":
        text = raw.strip()
        if not text.startswith("^"):
            return None
        minimum = PubSemVer.try_parse(text[1:])
        if minimum is None:
            return None
        return cls(minimum)

    @property
    def ceiling(self) -> PubSemVer:
        m = self.minimum
        if m.major > 0:
            return PubSemVer(m.major + 1, 0, 0)
        if m.minor > 0:
            return PubSemVer(0, m.minor + 1, 0)
        return PubSemVer(0, 0, m.patch + 1)

    def allows(self, version: PubSemVer) -> bool:
        """Whether [version] satisfies the caret constraint."""
        # Pre-releases are only matched when the lower bound opts into the same
        # [major, minor, patch] tuple, mirroring pub's pre-release rule.
        if version.is_prerelease:
            same_tuple = (version.major, version.minor, version.patch) == (
                self.minimum.major,
                self.minimum.minor,
                self.minimum.patch,
            )
            if not (self.minimum.is_prerelease and same_tuple):
                return False
        return self.minimum <= version < self.ceiling


def pin_allows(pin: str, published: str) -> bool | None:
    """Whether the ecosystem pin [pin] (e.g. `^1.4.0`) allows [published].

    Returns `None` when either side is not a caret constraint / SemVer, so the
    caller can report the unparseable value instead of guessing.
    """
    caret = CaretRange.parse(pin)
    version = PubSemVer.try_parse(published)
    if caret is None or version is None:
        return None
    return caret.allows(version)



def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--packages-root",
        default=str(Path(__file__).resolve().parents[2]),
    )
    parser.add_argument(
        "--live-pub",
        action="store_true",
        help="Query pub.dev live API (fails if unreachable) and verify ecosystem pins.",
    )
    parser.add_argument(
        "--require-tags",
        action="store_true",
        help="Fail unless git tag v<version> exists and points to HEAD for each repo.",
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

        if pkg != "logixa_ecosystem":
            readme_ver = readme_install_version(pkg_dir, pkg)
            if readme_ver != ver:
                failures.append(
                    f"{pkg}: README install snippet {readme_ver!r} != pubspec {ver!r}"
                )

        if args.require_tags and pkg != "logixa_ecosystem":
            tag_ok = tag_points_to_head(pkg_dir, ver)
            if tag_ok is False:
                failures.append(
                    f"{pkg}: git tag v{ver} missing or does not point to HEAD"
                )

        status_note = f"local={ver} branch={branch or 'n/a'} changelog={clog}"
        if args.live_pub and pkg != "logixa_ecosystem":
            pub_ver = query_pub_dev(pkg)
            if pub_ver is None:
                failures.append(
                    f"{pkg}: failed to verify live version from pub.dev API"
                )
            else:
                status_note += f" pub.dev={pub_ver}"
                m_pin = re.search(
                    rf"^\s+{re.escape(pkg)}:\s*(\S+)",
                    eco_pubspec,
                    re.MULTILINE,
                )
                if not m_pin:
                    # `logixa_cli` is a developer tool that the suite does not
                    # depend on, so the ecosystem does not pin it.
                    if pkg == "logixa_cli":
                        status_note += " (not pinned: developer tool)"
                    else:
                        failures.append(
                            f"logixa_ecosystem does not pin {pkg} in pubspec.yaml"
                        )
                else:
                    pin = m_pin.group(1)
                    allowed = pin_allows(pin, pub_ver)
                    if allowed is None:
                        failures.append(
                            f"logixa_ecosystem pins {pkg}: {pin!r}, which is not "
                            f"a caret constraint on a SemVer version (live "
                            f"pub.dev {pub_ver})"
                        )
                    elif not allowed:
                        failures.append(
                            f"logixa_ecosystem pins {pkg}: {pin}, which does "
                            f"not allow live pub.dev {pub_ver}"
                        )
        print(f"  {pkg.ljust(22)} {status_note}")

    if failures:
        print("\nVersion audit failures:", file=sys.stderr)
        for item in failures:
            print(f"  - {item}", file=sys.stderr)
        return 1
    print("\nOK: version, README, and branch consistency verified.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
