# Testing Strategy & Quality Gate

Coverage percentages alone do not guarantee production readiness. Every release requires:

1. **Formatting & Strict Static Analysis:** `dart format --output=none --set-exit-if-changed .` and `dart analyze --fatal-infos` (or `flutter analyze --fatal-infos`) across `lib/`, `test/`, `bin/`, and `example/`.
2. **Unit & Contract Tests:** Boundary values, invalid inputs (`NaN`, `Infinity`, empty/malformed URIs), error paths, and defensive immutability.
3. **Concurrency, Cancellation & Leak Stress Tests:** Concurrent async requests, stale response cancellation, multi-cycle mount/unmount disposal, queue flush under failure, and redirect loop guards.
4. **Dependency Range Verification:** Both `pub downgrade` (minimum constraints) and `pub upgrade` (latest constraints) executed in clean isolated environments/worktrees so lockfiles in active repos remain stable.
5. **Public API Snapshot Gate:** `scripts/check_api_snapshot.py` verifies zero unintended breaking removals or parameter regressions between Patch/Minor releases.
6. **Publish Dry Run:** `dart pub publish --dry-run` passes with zero package validation errors before tagging.
