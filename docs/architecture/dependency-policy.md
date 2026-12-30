# Dependency & SDK Floor Policy

## Core Rules

1. **Zero Cross-Package Runtime Dependencies:** Published runtime libraries may only depend on Dart/Flutter SDK libraries and vetted external runtime packages (e.g. `meta`, `args`, `sqflite`).
2. **Core Isolation:** Libraries supporting Flutter (`logixa_state`, and future Flutter adapters in `logixa_router`) keep core primitives in a Flutter-free `core.dart` entrypoint guarded by automated AST/import purity tests.
3. **Minimal Justified SDK Floor:** Never bump `environment.sdk` or `environment.flutter` solely to chase a newer linter version unless a transitive dependency (`google_fonts: ^9.0.0` in `logixa_design_system`) or required API forces that floor.
4. **Verified Floor & Ceiling Testing:** Every library must verify both `dart pub downgrade` (lower bound) and `dart pub upgrade` (upper bound) cleanly in isolated worktrees/CI before release.
5. **`publish_to: none` Exceptions:** Only `logixa_ecosystem` holds dependencies on all published runtime libraries so integration tests and release certification run against real resolved graphs.
