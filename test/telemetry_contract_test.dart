// Contract tests for the event payloads the ecosystem telemetry hooks emit.
//
// `LxMathEvent.toStructuredMap()` and `LxSyncEvent.toStructuredMap()` are
// forwarded verbatim into `LogRecord.context`, so their key names are part of
// the observable contract for dashboards and alerting rules.
import 'package:flutter_test/flutter_test.dart';
import 'package:logixa_db_sync/logixa_db_sync.dart';
import 'package:logixa_math/logixa_math.dart';

void main() {
  group('LxMathEvent structured payload', () {
    test('includes event type, operation, timestamp and context', () {
      final event = LxMathEvent(
        operation: LxMathOperation.matrixMultiply,
        name: 'LxMath.matrixMultiply',
        timestamp: DateTime.utc(2026, 1, 1),
        elapsedUs: 250,
        context: const <String, Object?>{'dims': '2x2*2'},
      );

      final map = event.toStructuredMap();

      expect(map['eventType'], 'LxMath.matrixMultiply');
      expect(map['operation'], 'matrixMultiply');
      expect(map['timestamp'], '2026-01-01T00:00:00.000Z');
      expect(map['elapsedUs'], 250);
      expect(map['dims'], '2x2*2');
    });

    test('omits elapsedUs when the operation was not measured', () {
      final event = LxMathEvent(
        operation: LxMathOperation.other,
        name: 'LxMath.other',
        timestamp: DateTime.utc(2026, 1, 1),
      );
      expect(event.toStructuredMap().containsKey('elapsedUs'), isFalse);
    });

    test('reports the error string when the operation failed', () {
      final event = LxMathEvent(
        operation: LxMathOperation.fft,
        name: 'LxMath.fft',
        timestamp: DateTime.utc(2026, 1, 1),
        error: StateError('boom'),
      );
      expect(event.toStructuredMap()['error'], contains('boom'));
    });
  });

  group('LxSyncEvent structured payload', () {
    test('includes event name, kind and table name', () {
      final event = LxSyncEvent(
        kind: LxSyncEventKind.completed,
        name: 'LxDBSync.syncCompleted',
        timestamp: DateTime.utc(2026, 1, 1),
        tableName: 'notes',
        context: const <String, Object?>{'uploaded': 3},
      );

      final map = event.toStructuredMap();

      expect(map['eventType'], 'LxDBSync.syncCompleted');
      expect(map['kind'], 'completed');
      expect(map['tableName'], 'notes');
      expect(map['uploaded'], 3);
    });

    test('maps every SyncEventType to a stable telemetry name', () {
      final names = <String>{};
      for (final type in SyncEventType.values) {
        final mapped = SyncTelemetry.fromSyncEvent(
          SyncEvent(type: type, timestamp: DateTime.utc(2026, 1, 1)),
        );
        expect(mapped.name, startsWith('LxDBSync.'));
        expect(names.add(mapped.name), isTrue, reason: 'duplicate $type');
      }
      expect(names, hasLength(SyncEventType.values.length));
    });

    test('failed syncs keep the structured error code and message', () {
      final raw = SyncEvent(
        type: SyncEventType.syncFailed,
        timestamp: DateTime.utc(2026, 1, 1),
        error: const SyncError('offline', code: SyncErrorCode.network),
      );
      final mapped = SyncTelemetry.fromSyncEvent(raw);
      expect(mapped.kind, LxSyncEventKind.failed);
      expect(mapped.error, isNotNull);
      final map = mapped.toStructuredMap();
      expect(map['errorCode'], 'network');
      expect(map['errorMessage'], 'offline');
    });
  });
}
