// Flutter 3.47+ deprecates package:flutter/material.dart in favor of
// material_ui; keep the legacy import annotated until design_system migrates.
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
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Public API contracts across ecosystem packages', () {
    test(
      'all six runtime packages expose their canonical entrypoints cleanly',
      () {
        expect(Money.parse('10.00').toDecimalString(), '10.00');
        expect(
          LxRouteMatcher(
            routes: const [LxRoute(name: 'r', path: '/')],
          ).match('/'),
          isNotNull,
        );
        expect(MemoryLogSink(capacity: 4), isA<LogSink>());
        expect(LxSignal<int>(1).peek(), 1);
        expect(SyncConfig.forTables(const ['items']).tables, const ['items']);
        final theme = LxThemeController();
        expect(theme.themeData, isA<ThemeData>());
        theme.dispose();
      },
    );

    test(
      'telemetry adapter types instantiate without initializing singletons',
      () {
        final sink = MemoryLogSink(capacity: 10);
        final pipeline = LogPipeline(sinks: [sink]);
        final mathAdapter = LxMathTelemetryAdapter(pipeline.module('math'));
        final syncAdapter = LxSyncTelemetryAdapter(pipeline.module('sync'));
        expect(mathAdapter, isNotNull);
        expect(syncAdapter, isNotNull);
      },
    );
  });
}
