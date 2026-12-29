# Logixa Ecosystem Guide

<!-- LOGIXA:BADGES -->
[![Logixa Digital Systems](https://img.shields.io/badge/Logixa-Digital%20Systems-111827?logo=github)](https://logixa-ds.vercel.app/)
<!-- /LOGIXA:BADGES -->

How to adopt the five Logixa packages **standalone** or **combined** — with
zero mandatory coupling between them.

---

## The one rule: no package depends on another

Every Logixa package is published independently and declares **zero**
cross-package dependencies. That is a hard architectural rule, not an
accident:

| Package | Runtime dependencies | Depends on another Logixa package? |
| :--- | :--- | :--- |
| [`logixa_design_system`](https://pub.dev/packages/logixa_design_system) | `google_fonts` | No |
| [`logixa_state`](https://pub.dev/packages/logixa_state) | `flutter`, `meta` | No |
| [`logixa_db_sync`](https://pub.dev/packages/logixa_db_sync) | `collection`, `connectivity_plus`, `crypto`, `encrypt`, `flutter`, `meta`, `path`, `path_provider`, `sqflite`, `supabase_flutter` | No |
| [`logixa_math`](https://pub.dev/packages/logixa_math) | `meta` | No |
| [`logixa_logger`](https://pub.dev/packages/logixa_logger) | `meta` | No |

**Consequences:**

- You can add `logixa_math` to a pure-Dart CLI tool without pulling in Flutter.
- You can use `logixa_design_system` in an app that uses GetX, BLoC, Riverpod
  or nothing at all — it integrates through callbacks and `ThemeData.extensions`.
- Upgrading one package never forces an upgrade of another.
- A package you do not want never enters your dependency tree.

---

## Standalone adoption

Pick only what you need. Each snippet below is self-contained.

### Just the design system

```yaml
dependencies:
  logixa_design_system: ^1.3.8
```

```dart
import 'package:logixa_design_system/logixa_design_system.dart';

final themeController = LxThemeController();

MaterialApp(
  theme: themeController.themeData,
  home: const MyHomePage(),
);
```

### Just state management

```yaml
dependencies:
  logixa_state: ^1.3.1
```

```dart
import 'package:logixa_state/logixa_state.dart';

class CounterStore extends LxStore {
  late final count = signal<int>(0);
  void increment() => count.update((v) => v + 1);
}
```

### Just offline sync

```yaml
dependencies:
  logixa_db_sync: ^3.3.0
```

```dart
import 'package:logixa_db_sync/logixa_db_sync.dart';

final controller = SyncController(
  config: SyncConfig.forTables(const ['tasks']),
  localDb: localDb,
  remoteDb: SupabaseRemote(Supabase.instance.client),
  networkMonitor: NetworkMonitor(),
);
```

### Just math

```yaml
dependencies:
  logixa_math: ^1.3.1
```

```dart
import 'package:logixa_math/logixa_math.dart';

final total = Finance.amortizationSchedule(100000, 0.06 / 12, 12);
```

### Just logging

```yaml
dependencies:
  logixa_logger: ^1.2.1
```

```dart
import 'package:logixa_logger/logixa_logger.dart';

final pipeline = LogPipeline(sinks: [ConsoleLogSink()]);
final log = pipeline.module('app');
log.info('started');
```

---

## Combined adoption

When you adopt several packages, **the wiring lives in your app**, never
inside the libraries. Each integration below is a plain function call — no
base classes, no registration, no framework requirement.

### `logixa_state` → `logixa_logger` (audit trail)

`logixa_state` exposes a single global observer hook. Point it at a logger
module and every store lifecycle event becomes a structured log record.

```dart
import 'package:logixa_logger/logixa_logger.dart';
import 'package:logixa_state/logixa_state.dart';

void installStateLogging(LogixaLogger log) {
  LxStateEngine.observer = LxCallbackStateObserver(
    (event, data, {error, stackTrace}) {
      if (error != null) {
        log.error(
          event,
          context: data,
          error: error,
          stackTrace: stackTrace,
        );
      } else {
        log.debug(event, context: data);
      }
    },
  );
}
```

The observer receives four lifecycle events — `state.create`,
`state.change`, `state.error` and `state.dispose` — plus the structured
context map for each.

> **Gotcha:** `LogPipeline.minLevel` defaults to `LogLevel.info`, so the
> `log.debug` calls above are filtered out unless you lower the threshold:
>
> ```dart
> final pipeline = LogPipeline(minLevel: LogLevel.debug, sinks: [memory]);
> ```

### `logixa_db_sync` → `logixa_logger` (sync telemetry)

`logixa_db_sync` takes an optional `logger` callback receiving every
`SyncEvent`. Map it onto a logger module and keep the correlation id with
the request that produced it.

```dart
import 'package:logixa_db_sync/logixa_db_sync.dart';
import 'package:logixa_logger/logixa_logger.dart';

final log = pipeline.module('sync');

final config = SyncConfig.forTables(
  const ['tasks', 'orders'],
  logger: (SyncEvent event) {
    log.info(
      'sync.${event.type.name}',
      context: {
        if (event.tableName != null) 'table': event.tableName,
        if (event.message != null) 'message': event.message,
      },
    );
  },
);
```

For per-request correlation, wrap the call in a zone — `logixa_logger`
reads the correlation id from `Zone.current`:

```dart
final log = pipeline.moduleForZone('sync');

await runZoned(
  () => controller.sync(),
  zoneValues: {'lx.cid': requestId},
);
```

#### Unified telemetry hook (`SyncTelemetry`)

The `logger` callback is per-controller. For a single app-wide pipeline, hook
`SyncTelemetry.onEvent` once at startup: `logixa_db_sync` emits a
`LxSyncEvent` for every `SyncEventType` (with a stable `LxDBSync.<type>` name
and a `kind` of `started` / `completed` / `failed` / `cancelled` /
`conflict` / `lifecycle`). The library never imports `logixa_logger` — the
hook is a plain static field, and a throwing sink is isolated.

```dart
import 'package:logixa_db_sync/logixa_db_sync.dart';
import 'package:logixa_logger/logixa_logger.dart';

void installSyncTelemetry(LogixaLogger log) {
  final telemetry = LxTelemetryBridge(log);
  SyncTelemetry.onEvent = (event) {
    telemetry.emit(
      event.name,
      level: event.error != null ? LogLevel.error : LogLevel.info,
      context: event.toStructuredMap(),
      error: event.error,
    );
  };
}
```

`LxSyncEvent.toStructuredMap()` is the payload forwarded to
`LogRecord.context` (`eventType`, `kind`, `timestamp`, optional `tableName`
and `errorCode` / `errorMessage`). With `logixa_ecosystem`, the
`LxSyncTelemetryAdapter` does the same mapping and maps
`failed` → `error`, `cancelled` / `conflict` → `warn`, `lifecycle` →
`debug`.

### `logixa_state` → `logixa_db_sync` (reactive sync status)

`logixa_db_sync` exposes a typed event stream and a `healthReport()`. Lift
both into `logixa_state` signals so the UI reacts without polling.

```dart
import 'dart:async';

import 'package:logixa_db_sync/logixa_db_sync.dart';
import 'package:logixa_state/logixa_state.dart';

class SyncStore extends LxStore {
  SyncStore(this.controller) {
    // Tie the stream to the store lifecycle: onTeardown runs during dispose()
    // and cancels the subscription so the controller never retains the store.
    onTeardown(() => unawaited(_subscription.cancel()));
    _subscription = controller.eventStream.listen((event) {
      status.value = event.type.name;
    });
  }

  final SyncController controller;
  late final StreamSubscription<SyncEvent> _subscription;

  late final status = signal<String>('idle', debugLabel: 'sync.status');
  late final health = asyncSignal<SyncHealthReport>(
    loader: controller.healthReport,
    debugLabel: 'sync.health',
  );
}
```

> **Gotcha:** a bare `controller.eventStream.listen(...)` inside a store is a
> leak — the broadcast stream keeps the store alive after `dispose()`. Always
> store the `StreamSubscription` and cancel it from `onTeardown` (or
> `dispose`). The test suite asserts the listener is gone after dispose.

When the store is created inside `LxScope` / `LxProvider`, the scope calls
`dispose()` when the subtree unmounts, so the teardown above runs
automatically:

```dart
LxScope<SyncStore>(
  create: (_) => SyncStore(controller),
  child: const SyncPage(),
);
```

### `logixa_math` → `logixa_logger` (calculation telemetry)

`logixa_math` reports its heavy operations (`Matrix * Matrix`, `Matrix.solve`,
`Numeric.fft`) through `LxMathTelemetry.onEvent`. The hook is off by default
and allocates nothing until a sink is installed.

```dart
import 'package:logixa_logger/logixa_logger.dart';
import 'package:logixa_math/logixa_math.dart';

void installMathTelemetry(LogixaLogger log) {
  final telemetry = LxTelemetryBridge(log);
  LxMathTelemetry.onEvent = (event) {
    telemetry.emit(
      event.name,
      level: event.error != null ? LogLevel.error : LogLevel.info,
      context: event.toStructuredMap(),
      error: event.error,
    );
  };
}
```

Each `LxMathEvent` carries `operation`, `name` (for example
`LxMath.matrixMultiply`), `elapsedUs` and a `context` map (`dims`, `n`,
`signalLength`). With `logixa_ecosystem`, `LxMathTelemetryAdapter` raises
operations slower than 16 ms to `warn` and failures to `error`.

### `logixa_math` inside a `logixa_state` store

`logixa_math` is pure Dart with no Flutter dependency, so it drops into any
store or plain class.

```dart
import 'package:logixa_math/logixa_math.dart';
import 'package:logixa_state/logixa_state.dart';

class CartStore extends LxStore {
  late final lines = signal<List<CartLine>>(<CartLine>[]);

  // Weighted Average Cost across the stock batches behind the cart.
  late final subtotal = computed<double>(
    () => Inventory.weightedAverageCost(
          [
            for (final line in lines.value)
              {'quantity': line.quantity, 'unitCost': line.unitCost},
          ],
        ),
    debugLabel: 'cart.subtotal',
  );

  // Margin as a fraction of revenue.
  late final margin = computed<double>(
    () => Finance.margin(subtotal.value + 500, subtotal.value),
    debugLabel: 'cart.margin',
  );
}
```

### `logixa_design_system` with any state manager

The design system never imports a state package. Feed it plain values and
callbacks:

```dart
import 'package:logixa_design_system/logixa_design_system.dart';

LxEnterpriseTable<Task>(
  columns: columns,
  items: tasks,
  onRowTap: (task) => store.select(task),
);
```

With `logixa_state`, the bridge is one line — the store's signals are read
inside the widget's builder:

```dart
LxWatch(
  (context) => LxEnterpriseTable<Task>(
    columns: columns,
    items: store.tasks.value,
    onRowTap: store.select,
  ),
);
```

---

## Full-stack reference architecture

```
                    ┌──────────────────────────────┐
                    │       logixa_logger          │
                    │  redaction · sinks · zones   │
                    └──────────────▲───────────────┘
                                   │ telemetry hooks
                                   │ (observer / callback / onEvent)
        ┌──────────────────────────┼───────────────────────────┐
        │                          │                           │
┌───────┴────────┐      ┌──────────┴─────────┐      ┌──────────┴─────────┐
│ logixa_state   │      │  logixa_db_sync   │      │ logixa_math       │
│ signals · BLoC │─────▶│  SQLite ⇄ Supabase│      │ ERP · payroll     │
│ commands · i18n│      │  conflicts · queue│      │ finance · geodesy │
└───────▲────────┘      └────────────────────┘      └────────────────────┘
        │
┌───────┴────────┐
│logixa_design_  │
│system          │
│tokens · widgets│
└────────────────┘
```

Every arrow is an **optional** function call made by the host application.
Telemetry is zero-coupling: `logixa_state` (`LxStateEngine.observer`),
`logixa_db_sync` (`SyncTelemetry.onEvent` and `SyncConfig.logger`) and
`logixa_math` (`LxMathTelemetry.onEvent`) expose static hooks and never
import `logixa_logger`.

---

## Versioning policy

Each package versions independently under Semantic Versioning:

| Package | Current | Bump policy |
| :--- | :--- | :--- |
| `logixa_design_system` | 1.3.8 | Minor for new widgets/tokens, patch for fixes |
| `logixa_state` | 1.3.1 | Minor for new primitives, patch for fixes |
| `logixa_db_sync` | 3.3.0 | Minor for new adapters/events, patch for fixes |
| `logixa_math` | 1.3.1 | Minor for new algorithms, patch for fixes |
| `logixa_logger` | 1.2.1 | Minor for new sinks/formatters, patch for fixes |

Because there are no inter-package constraints, upgrading one package can
never break another.

---

<!-- LOGIXA:FOOTER -->
## License

MIT — see the [LICENSE](LICENSE) file.

## Credits

Developed by **Logixa Digital Systems** — Lead Architect:
Eng. Mostafa Mousa (أبو رحيم / Abu Raheem).

- **Official showcase**: [logixa-ds.vercel.app](https://logixa-ds.vercel.app/)
- **Sources**: [github.com/Mostafa-Falcon](https://github.com/Mostafa-Falcon)
- **Ecosystem guide**: this file — the single source of truth for wiring the
  five packages together (see [Standalone adoption](#standalone-adoption) and
  [Combined adoption](#combined-adoption)).
- **Release history**: see each package's own changelog — [design system](https://github.com/Mostafa-Falcon/logixa_design_system/blob/main/CHANGELOG.md),
  [state](https://github.com/Mostafa-Falcon/logixa_state/blob/main/CHANGELOG.md), [db sync](https://github.com/Mostafa-Falcon/logixa_db_sync/blob/main/CHANGELOG.md),
  [math](https://github.com/Mostafa-Falcon/logixa_math/blob/main/CHANGELOG.md), [logger](https://github.com/Mostafa-Falcon/logixa_logger/blob/main/CHANGELOG.md).

<!-- /LOGIXA:FOOTER -->
