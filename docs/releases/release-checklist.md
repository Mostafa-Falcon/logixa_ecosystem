# Release Certification Checklist

Before publishing tag `vX.Y.Z` of any Logixa package:

1. Merge work onto `main`; confirm `git status --short` is clean.
2. Verify `version` in `pubspec.yaml` matches top `## X.Y.Z` in `CHANGELOG.md`, install snippet in `README.md`, and header of `public_api.snapshot`.
3. Run `dart format --output=none --set-exit-if-changed .`.
4. Run `dart analyze --fatal-infos` (or `flutter analyze --fatal-infos`).
5. Run full test suite + benchmarks (for performance-sensitive packages).
6. Run `python3 scripts/check_api_snapshot.py`.
7. Run lower/upper dependency resolution checks (`pub downgrade` and `pub upgrade` in isolated CI/worktree).
8. Run `dart pub publish --dry-run` (must pass cleanly with 0 errors).
9. Tag `vX.Y.Z` on `main`, publish to `pub.dev`, verify `https://pub.dev/packages/<name>/versions/X.Y.Z`, then update `logixa_ecosystem` dependency matrix.
