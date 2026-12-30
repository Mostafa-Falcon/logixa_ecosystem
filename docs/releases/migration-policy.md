# Migration & Deprecation Policy

1. Any public symbol scheduled for removal in the next major release must carry `@Deprecated('Use <replacement> instead. Will be removed in X.0.0.')` for at least one minor release cycle.
2. Breaking changes must include a **Migration** section in `CHANGELOG.md` showing before/after code snippets.
3. Minimum SDK bumps (`environment.sdk` / `environment.flutter`) must be documented with the technical root cause (for example transitive constraints or required SDK APIs) and recorded in `compatibility/sdk_matrix.yaml`.
