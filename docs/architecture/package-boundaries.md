# Logixa Package Boundaries

Every **published runtime package** under Logixa Digital Systems follows strict architectural isolation:

| Package | Responsibility | Allowed Runtime Logixa Dependencies |
| :--- | :--- | :--- |
| `logixa_design_system` | UI tokens, theming runtime, accessible adaptive widgets, ERP tables & charts | **None** |
| `logixa_state` | Scoped signals, BLoC reducer, queries, async commands, history & CLDR i18n | **None** |
| `logixa_db_sync` | Offline-first SQLite/Supabase sync engine, durable queue, conflict & echo handling | **None** |
| `logixa_math` | Pure-Dart numerical, financial, HR/payroll, ERP inventory & WGS-84 geodesic math | **None** |
| `logixa_logger` | Non-blocking, privacy-redacting structured logging & ring/file/remote sinks | **None** |
| `logixa_router` | Deterministic route matching, typed parameters, stack engine, guards & nested shells | **None** |
| `logixa_cli` | Developer CLI, environment `doctor`, `check`, `graph`, compatibility validation | **None** |
| `logixa_ecosystem` | Internal (`publish_to: none`) integration & release certification suite | **All runtime packages (by design)** |

## Prohibited Coupling

- `logixa_router` must never import or require `logixa_state` or `logixa_design_system`.
- `logixa_state` must never include navigation routing or UI theme components.
- `logixa_design_system` must expose callbacks/controllers and never bind to a single router or state library.
- Cross-package telemetry stays callback-driven at the host application or `logixa_ecosystem` adapter boundary.
