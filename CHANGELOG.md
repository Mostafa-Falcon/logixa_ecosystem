# Changelog

All notable changes to `logixa_ecosystem` are documented here.

## 1.0.0

- **Integration guide and verification suite.** Proves that
  `logixa_design_system`, `logixa_state`, `logixa_db_sync`, `logixa_math`,
  `logixa_router` and `logixa_logger` can be adopted standalone or combined,
  without mandatory coupling between them.
- **Telemetry adapters.** `logixa_ecosystem` is the only place where the
  libraries are wired together: it bridges `logixa_math`, `logixa_db_sync`,
  and `logixa_state` event hooks into `logixa_logger`'s `LogPipeline` through
  opt-in adapters (no library imports another).

### Added

- Cross-package integration tests that execute the exact snippets published
  in the README across all possible combinations (standalone, two-package,
  four-package, five-package scenarios).
- Strict static analysis configuration aligned with the rest of the Logixa
  packages (`very_good_analysis` + strict casts/raw-types/inference).
- **Audit hardening:** aligned consumer snippets with verified pub.dev releases;
  added explicit ecosystem exception wording, strict dependency-isolation and
  public API contract tests, compatibility matrices, release/quality policy
  docs, and automation scripts (`check_versions`, `check_dependencies`,
  `check_api_snapshots`, `verify_releases`).
