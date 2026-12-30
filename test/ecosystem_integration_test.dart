// Verifies the integration recipes published in README.md.
//
// Each test corresponds to one "Combined adoption" section and exercises the
// exact API calls shown in the guide. If a package changes shape, this suite
// fails before the documentation does.
import 'dart:async';

// Flutter 3.47+ deprecates package:flutter/material.dart in favor of the
// material_ui package. logixa_design_system still returns the Flutter-era
// ThemeData/MaterialApp types, so the suite keeps using the legacy import and
// silences the deprecation at the import instead of pulling in material_ui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logixa_db_sync/logixa_db_sync.dart';
import 'package:logixa_design_system/logixa_design_system.dart';
import 'package:logixa_ecosystem/logixa_ecosystem.dart';
import 'package:logixa_logger/logixa_logger.dart';
import 'package:logixa_math/logixa_math.dart';
import 'package:logixa_router/logixa_router.dart';
import 'package:logixa_state/logixa_state.dart';

void main() {
  group('standalone adoption', () {
    test('logixa_math works in pure Dart', () {
      final schedule = Finance.amortizationSchedule(100000, 0.06 / 12, 12);
      expect(schedule, isNotEmpty);
    });

    test('logixa_logger works standalone', () {
      final pipeline = LogPipeline(sinks: [ConsoleLogSink()]);
      final log = pipeline.module('app');
      log.info('started');
      expect(pipeline.stats.accepted, greaterThan(0));
    });

    test('logixa_state works standalone', () {
      final store = _CounterStore();
      expect(store.count.value, 0);
      store.increment();
      expect(store.count.value, 1);
      store.dispose();
    });

    test(
      'logixa_router resolves routes standalone and feeds logixa_logger',
      () async {
        final memory = MemoryLogSink(capacity: 50);
        final pipeline = LogPipeline(sinks: [memory]);
        final navLog = pipeline.module('router');

        final matcher = LxRouteMatcher(
          routes: const [
            LxRoute(name: 'home', path: '/'),
            LxRoute(name: 'order-details', path: '/orders/:orderId'),
          ],
        );

        final match = matcher.match('/orders/409?view=items');
        expect(match?.route.name, 'order-details');
        expect(match?.pathParameters['orderId'], '409');
        expect(match?.queryParameters['view'], 'items');

        navLog.info(
          'route.matched',
          context: <String, Object?>{
            'route': match!.route.name,
            'orderId': match.pathParameters['orderId'],
          },
        );
        await pipeline.flush();
        expect(memory.records.single.context['route'], 'order-details');
        await pipeline.dispose();
      },
    );

    test(
      'logixa_router resolves routes standalone and feeds logixa_logger',
      () async {
        final memory = MemoryLogSink(capacity: 50);
        final pipeline = LogPipeline(sinks: [memory]);
        final navLog = pipeline.module('router');

        final matcher = LxRouteMatcher(
          routes: const [
            LxRoute(name: 'home', path: '/'),
            LxRoute(name: 'order-details', path: '/orders/:orderId'),
          ],
        );

        final match = matcher.match('/orders/409?view=items');
        expect(match?.route.name, 'order-details');
        expect(match?.pathParameters['orderId'], '409');
        expect(match?.queryParameters['view'], 'items');

        navLog.info(
          'route.matched',
          context: <String, Object?>{
            'route': match!.route.name,
            'orderId': match.pathParameters['orderId'],
          },
        );
        await pipeline.flush();
        expect(memory.records.single.context['route'], 'order-details');
        await pipeline.dispose();
      },
    );

    test('logixa_design_system works standalone', () {
      final controller = LxThemeController();
      expect(controller.themeData, isA<ThemeData>());
    });
  });

  group('combined adoption', () {
    test('logixa_state -> logixa_logger (audit trail)', () async {
      final memory = MemoryLogSink(capacity: 100);
      // `minLevel` defaults to `info`; the audit bridge logs at `debug`.
      final pipeline = LogPipeline(minLevel: LogLevel.debug, sinks: [memory]);
      final log = pipeline.module('state');

      LxStateEngine.observer = LxCallbackStateObserver((
        event,
        data, {
        error,
        stackTrace,
      }) {
        if (error != null) {
          log.error(event, context: data, error: error, stackTrace: stackTrace);
        } else {
          log.debug(event, context: data);
        }
      });

      final store = _CounterStore();
      store.increment();
      store.dispose();

      // The pipeline drains records in microtasks.
      await pipeline.flush();

      expect(memory.records, isNotEmpty);
      expect(memory.records.map((r) => r.module), contains('state'));

      LxStateEngine.observer = null;
    });

    test('logixa_db_sync -> logixa_logger (sync telemetry)', () {
      final memory = MemoryLogSink(capacity: 100);
      final pipeline = LogPipeline(sinks: [memory]);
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

      expect(config.tables, containsAll(<String>['tasks', 'orders']));
      expect(config.logger, isNotNull);
    });

    test('logixa_db_sync -> logixa_logger (zone correlation)', () async {
      final memory = MemoryLogSink(capacity: 100);
      final pipeline = LogPipeline(sinks: [memory]);
      final log = pipeline.moduleForZone('sync');

      await runZoned(
        () async => log.info('sync request'),
        zoneValues: {'lx.cid': 'req-42'},
      );

      await pipeline.flush();
      expect(memory.records.first.correlationId, 'req-42');
    });

    test('logixa_state -> logixa_db_sync (reactive sync status)', () async {
      final controller = _FakeSyncController();
      final store = _SyncStore(controller);

      expect(store.status.value, 'idle');

      controller.emit(SyncEventType.syncCompleted, message: 'done');
      await Future<void>.delayed(Duration.zero);

      expect(store.status.value, 'syncCompleted');

      store.dispose();
      // The listener must be detached after dispose so the controller does
      // not retain the disposed store.
      expect(controller.hasListener, isFalse);
    });

    testWidgets('LxScope disposes SyncStore and cancels its subscription', (
      tester,
    ) async {
      final controller = _FakeSyncController();
      var showScope = true;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return MaterialApp(
              home: Column(
                children: [
                  if (showScope)
                    LxScope<_SyncStore>(
                      create: (_) => _SyncStore(controller),
                      child: Builder(
                        builder: (innerContext) {
                          final store = innerContext.readLx<_SyncStore>();
                          return LxWatch((_) => Text(store.status.value));
                        },
                      ),
                    ),
                  TextButton(
                    onPressed: () => setState(() => showScope = false),
                    child: const Text('Unmount'),
                  ),
                ],
              ),
            );
          },
        ),
      );

      expect(controller.hasListener, isTrue);

      await tester.tap(find.text('Unmount'));
      await tester.pumpAndSettle();

      // LxScope disposes the store when the subtree unmounts, and the
      // onTeardown hook cancels the stream subscription.
      expect(controller.hasListener, isFalse);
    });

    test('logixa_math inside a logixa_state store', () {
      final store = _CartStore();

      store.lines.value = const [
        _CartLine(quantity: 10, unitCost: 100),
        _CartLine(quantity: 5, unitCost: 200),
      ];

      // Weighted average cost = (10*100 + 5*200) / 15 = 2000 / 15.
      expect(store.subtotal.value, closeTo(2000 / 15, 1e-9));

      // Margin = (subtotal + 500 - subtotal) / (subtotal + 500).
      expect(
        store.margin.value,
        closeTo(500 / (store.subtotal.value + 500), 1e-9),
      );

      store.dispose();
    });

    testWidgets('logixa_design_system with a logixa_state store', (
      tester,
    ) async {
      final store = _TaskStore();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LxWatch(
              (context) => LxEnterpriseTable<_Task>(
                columns: const <LxTableColumn<_Task>>[
                  LxTableColumn<_Task>(
                    key: 'title',
                    label: 'Task',
                    cellBuilder: _titleCell,
                  ),
                ],
                items: store.tasks.value,
                onRowTap: store.select,
              ),
            ),
          ),
        ),
      );

      expect(store.tasks.value, hasLength(2));

      await tester.tap(find.text('Ship order'));
      await tester.pump();

      expect(store.selected.value?.title, 'Ship order');
      store.dispose();
    });

    test(
      'five-package scenario: money -> logger -> design system -> sync store',
      () async {
        final sink = MemoryLogSink();
        final pipeline = LogPipeline(minLevel: LogLevel.debug, sinks: [sink]);
        final log = pipeline.module('invoice');

        // 1. Math: exact invoice total with VAT.
        final net = Money.parse('99.99');
        final gross = net.addTax(0.15);
        expect(gross.toDecimalString(), '114.99');

        // 2. Logger: record the business event.
        log.info(
          'invoice computed',
          context: <String, Object?>{'gross': gross.toDecimalString()},
        );
        await pipeline.flush();

        // 3. State: reactive line items feed the computed total.
        final store = _CartStore();
        store.lines.value = const [_CartLine(quantity: 1, unitCost: 99.99)];
        expect(store.subtotal.value, closeTo(99.99, 1e-9));
        store.dispose();

        // 4. DB sync: a SyncEvent reaches the reactive status store.
        final controller = _FakeSyncController();
        final syncStore = _SyncStore(controller);
        controller.emit(SyncEventType.syncCompleted, message: 'pushed');
        await Future<void>.delayed(Duration.zero);
        expect(syncStore.status.value, 'syncCompleted');
        syncStore.dispose();

        // 5. Design system: theme tokens are available for the UI that will
        // render the total (the Money value itself is the display string).
        final theme = LxThemeController();
        expect(theme.themeData, isA<ThemeData>());
        expect(gross.toDecimalString(), '114.99');
        theme.dispose();
        expect(
          sink.records.map((r) => r.message),
          contains('invoice computed'),
        );
        await pipeline.dispose();
      },
    );

    testWidgets(
      'four-package scenario: money -> logger -> state -> design system',
      (WidgetTester tester) async {
        final sink = MemoryLogSink();
        final pipeline = LogPipeline(minLevel: LogLevel.debug, sinks: [sink]);
        final log = pipeline.module('invoice');

        // 1. Math: exact invoice total with VAT. `addTax` returns the
        // tax-inclusive amount (net + tax), so 99.99 * 1.15 = 114.99.
        final net = Money.parse('99.99');
        final gross = net.addTax(0.15);
        expect(gross.toDecimalString(), '114.99');
        // `extractTax` splits a tax-INCLUSIVE amount: the VAT inside 114.99
        // at 15% is 114.99 - 114.99/1.15 = 15.00.
        expect(gross.extractTax(0.15).toDecimalString(), '15.00');

        // 2. Logger: record the business event.
        log.info(
          'invoice computed',
          context: <String, Object?>{'gross': gross.toDecimalString()},
        );
        await pipeline.flush();

        // 3. State: reactive line items feed the computed total.
        final store = _CartStore();
        store.lines.value = const [_CartLine(quantity: 1, unitCost: 99.99)];
        expect(store.subtotal.value, closeTo(99.99, 1e-9));
        store.dispose();

        // 5. Design system: the total renders inside the table.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LxEnterpriseTable<Money>(
                columns: <LxTableColumn<Money>>[
                  LxTableColumn<Money>(
                    key: 'total',
                    label: 'Total',
                    cellBuilder: (context, item) =>
                        Text(item.toDecimalString()),
                  ),
                ],
                items: <Money>[gross],
              ),
            ),
          ),
        );
        // `pumpAndSettle` lets the table's entrance/row animations finish so
        // the test never ends with pending frames.
        await tester.pumpAndSettle();
        expect(find.text('114.99'), findsOneWidget);
        expect(
          sink.records.map((r) => r.message),
          contains('invoice computed'),
        );
        // Dispose inside the test body: the test binding fails the test when
        // a pending timer (or async sink work) is still alive after the body.
        await tester.runAsync(pipeline.dispose);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    test('end-to-end: LxStore session + LxRouter guard + LxSyncTelemetryAdapter -> LogPipeline', () async {
      final sink = MemoryLogSink(capacity: 50);
      final pipeline = LogPipeline(minLevel: LogLevel.debug, sinks: [sink]);

      // 1. Telemetry adapter bridges SyncTelemetry into LogPipeline without
      // coupling logixa_db_sync to logixa_logger.
      final syncAdapter = LxSyncTelemetryAdapter(pipeline.module('sync'))
        ..attach();
      addTearDown(() async {
        syncAdapter.detach();
        await pipeline.dispose();
      });

      SyncTelemetry.emit(
        LxSyncEvent(
          kind: LxSyncEventKind.failed,
          name: 'LxDBSync.pushFailed',
          timestamp: DateTime.now().toUtc(),
          tableName: 'invoices',
          error: const SyncError('timeout for token=secret_abc_123'),
        ),
      );

      // 2. Reactive session store governs guarded route transitions.
      final authStore = _SessionStore();
      addTearDown(authStore.dispose);
      final navLog = pipeline.module('nav');

      final router = LxRouter(
        initialLocation: '/home',
        routes: [
          const LxRoute(name: 'home', path: '/home'),
          LxRoute(
            name: 'billing',
            path: '/billing',
            guards: [
              LxGuardCallback((ctx) {
                if (!authStore.signedIn.value) {
                  navLog.warn(
                    'nav.blocked',
                    context: <String, Object?>{'to': ctx.location},
                  );
                  return const LxGuardResult.reject(reason: 'auth-required');
                }
                return const LxGuardResult.allow();
              }),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      // Unauthenticated navigation stays on home.
      final denied = await router.push<String>('/billing');
      expect(denied, isNull);
      expect(router.current?.match.route.name, 'home');

      // Sign in via reactive store and retry navigation.
      authStore.signedIn.value = true;
      final accepted = await router.go('/billing');
      expect(accepted.isCommitted, isTrue);
      expect(router.current?.match.route.name, 'billing');

      await pipeline.flush();
      final syncRecord = sink.records.firstWhere((r) => r.module == 'sync');
      expect(syncRecord.level, LogLevel.error);
      expect(syncRecord.error.toString(), isNot(contains('secret_abc_123')));
      expect(
        sink.records.any(
          (r) => r.module == 'nav' && r.message == 'nav.blocked',
        ),
        isTrue,
      );
    });
  });
}

class _SessionStore extends LxStore {
  late final LxSignal<bool> signedIn = signal<bool>(false, debugLabel: 'auth');
}

class _CounterStore extends LxStore {
  late final LxSignal<int> count = signal<int>(0, debugLabel: 'counter.count');

  void increment() => count.update((int v) => v + 1);
}

class _CartLine {
  const _CartLine({required this.quantity, required this.unitCost});

  final double quantity;
  final double unitCost;
}

class _CartStore extends LxStore {
  late final LxSignal<List<_CartLine>> lines = signal<List<_CartLine>>(
    <_CartLine>[],
  );

  late final LxComputed<double> subtotal = computed<double>(
    () => Inventory.weightedAverageCost([
      for (final line in lines.value)
        {'quantity': line.quantity, 'unitCost': line.unitCost},
    ]),
    debugLabel: 'cart.subtotal',
  );

  late final LxComputed<double> margin = computed<double>(
    () => Finance.margin(subtotal.value + 500, subtotal.value),
    debugLabel: 'cart.margin',
  );
}

class _Task {
  const _Task(this.title);

  final String title;
}

Widget _titleCell(BuildContext context, _Task item) => Text(item.title);

class _TaskStore extends LxStore {
  late final LxSignal<List<_Task>> tasks = signal<List<_Task>>(const <_Task>[
    _Task('Ship order'),
    _Task('Invoice #42'),
  ], debugLabel: 'tasks');

  late final LxSignal<_Task?> selected = signal<_Task?>(
    null,
    debugLabel: 'selected',
  );

  // `onRowTap` expects a method tear-off, so this stays a method.
  // ignore: use_setters_to_change_properties
  void select(_Task task) => selected.value = task;
}

class _SyncStore extends LxStore {
  _SyncStore(this.controller) {
    // Tie the subscription to the store's lifecycle so it is cancelled on
    // dispose instead of leaking the controller's listener list.
    _subscription = controller.events.listen((event) {
      status.value = event.type.name;
    });
  }

  final _FakeSyncController controller;
  late final StreamSubscription<SyncEvent> _subscription;

  late final LxSignal<String> status = signal<String>(
    'idle',
    debugLabel: 'sync.status',
  );

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}

class _FakeSyncController {
  final StreamController<SyncEvent> _controller =
      StreamController<SyncEvent>.broadcast();

  Stream<SyncEvent> get events => _controller.stream;

  /// Whether a subscriber is still attached to the broadcast stream.
  bool get hasListener => _controller.hasListener;

  void emit(SyncEventType type, {String? message}) {
    _controller.add(
      SyncEvent(type: type, timestamp: DateTime.now(), message: message),
    );
  }
}
