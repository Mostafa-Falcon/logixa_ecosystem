# Semantic Versioning & Branch Policy

1. **`main` Is Single Source of Truth:** Released or candidate versions must live on `main` (never stranded on unmerged feature branches).
2. **Tag-to-Commit Parity:** Tag `vX.Y.Z` must point to the exact commit on `main` whose `pubspec.yaml`, `CHANGELOG.md`, `README.md`, and `public_api.snapshot` declare `X.Y.Z`.
3. **SemVer Discipline:**
   - **MAJOR (`X.0.0`):** Breaking public API changes, removed parameters/classes, or behavior changes that invalidate existing contracts.
   - **MINOR (`0.X.0`):** Backward-compatible capabilities (`public_api.snapshot` updated strictly additively).
   - **PATCH (`0.0.X`):** Bug fixes, security/redaction hardening, performance gains, and regression tests.
4. **Do Not Advertise Unpublished Releases:** `pubspec.yaml` examples and ecosystem dependency pins only target versions confirmed live on `pub.dev`.
