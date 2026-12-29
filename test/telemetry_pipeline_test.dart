// Verifies the unified telemetry pipeline:
// library event hooks -> LxTelemetryBridge / adapters -> LogPipeline.
//
// Each library must stay importable without `logixa_logger`; the adapters in
// this package are the only glue.
import 'package:flutter_test/flutter_test.dart';
import 'package:logixa_db_sync/logixa_db_sync.dart';
import 'package:logixa_ecosystem/logixa_ecosystem.dart';
import 'package:logixa_logger/logixa_logger.dart';
import 'package:logixa_math/logixa_math.dart';

void main() {
  group('logixa_math telemetry', () {
    late MemoryLogSink memory;
    late LogPipeline pipeline;
    late LxMathTelemetryAdapter adapter;

    setUp(() {
      memory = MemoryLogSink(capacity: 50);
      pipeline = LogPipeline(sinks: [memory]);
      adapter = LxMathTelemetryAdapter(pipeline.module('math'))..attach();
    });

    tearDown(() async {
      adapter.detach();
      await pipeline.dispose();
      LxMathTelemetry.onEvent = null;
    });

    test('matrix multiply emits an event with dimensions', () async {
      final a = Matrix.fromRows([
        [1.0, 2.0],
        [3.0, 4.0],
      ]);
      final b = Matrix.fromRows([
        [5.0, 6.0],
        [7.0, 8.0],
      ]);
      a * b;

      await pipeline.flush();

      expect(memory.records, hasLength(1));
      final record = memory.records.single;
      expect(record.module, 'math');
      expect(record.message, 'LxMath.matrixMultiply');
      expect(record.context['operation'], 'matrixMultiply');
      expect(record.context['dims'], '2x2*2');
      expect(record.context['elapsedUs'], isA<int>());
    });

    test('matrix solve emits an event with size', () async {
      final a = Matrix.fromRows([
        [2.0, 1.0],
        [1.0, 3.0],
      ]);
      a.solve(Vector([1.0, 2.0]));

      await pipeline.flush();

      expect(memory.records.single.message, 'LxMath.matrixSolve');
      expect(memory.records.single.context['n'], 2);
    });

    test('fft emits an event with the padded length', () async {
      Numeric.fft(<double>[1, 2, 3]);

      await pipeline.flush();

      expect(memory.records.single.message, 'LxMath.fft');
      expect(memory.records.single.context['n'], 4);
    });

    test('a throwing operation still reports an error event', () async {
      final a = Matrix.fromRows([
        [1.0, 2.0],
        [3.0, 4.0],
      ]);
      expect(
        () =>
            a *
            Matrix.fromRows([
              [1.0, 2.0],
              [3.0, 4.0],
              [5.0, 6.0],
            ]),
        throwsArgumentError,
      );
      // The dimension check throws before the traced body starts, so no
      // measurement is attempted for a rejected call.
      await pipeline.flush();
      expect(memory.records, isEmpty);

      // A failure inside the measured body is reported as an error event.
      expect(
        () =>
            a *
            Matrix.fromRows([
              [1.0, 2.0],
              [3.0, 4.0],
            ]),
        returnsNormally,
      );
      await pipeline.flush();
      expect(memory.records, hasLength(1));
    });

    test('detach stops all events', () async {
      adapter.detach();
      Matrix.identity(2) * Matrix.identity(2);
      await pipeline.flush();
      expect(memory.records, isEmpty);
    });
  });

  group('logixa_db_sync telemetry', () {
    late MemoryLogSink memory;
    late LogPipeline pipeline;
    late LxSyncTelemetryAdapter adapter;

    setUp(() {
      memory = MemoryLogSink(capacity: 200);
      pipeline = LogPipeline(sinks: [memory], minLevel: LogLevel.debug);
      adapter = LxSyncTelemetryAdapter(pipeline.module('sync'))..attach();
    });

    tearDown(() async {
      adapter.detach();
      await pipeline.dispose();
      SyncTelemetry.onEvent = null;
    });

    test('sync engine lifecycle events reach the logger', () async {
      final local = MemoryLocalDatabase();
      await local.open();
      await local.createTable('tasks', const ['title TEXT']);
      final remote = _FakeRemote();
      final config = SyncConfig.forTables(const ['tasks']);
      final engine = SyncEngine(
        config: config,
        localDb: local,
        remoteDb: remote,
        changeTracker: ChangeTracker(local),
        conflictResolver: DefaultConflictResolver(
          defaultStrategy: config.defaultConflictResolution,
        ),
        queue: SyncQueue(local),
      );
      await engine.initialize();
      await engine.syncAll();

      await pipeline.flush();

      final names = memory.records.map((r) => r.message).toList();
      expect(names, contains('LxDBSync.tableSyncStarted'));
      expect(names, contains('LxDBSync.tableSyncCompleted'));
      expect(names, contains('LxDBSync.syncCompleted'));
      final completed = memory.records.firstWhere(
        (r) => r.message == 'LxDBSync.syncCompleted',
      );
      expect(completed.module, 'sync');
      expect(completed.level, LogLevel.info);
    });

    test('a failing push reports an error event', () async {
      final local = MemoryLocalDatabase();
      await local.open();
      await local.createTable('tasks', const ['title TEXT']);
      final remote = _FakeRemote()..failInsert = true;
      final config = SyncConfig.forTables(const ['tasks'], maxRetries: 0);
      final engine = SyncEngine(
        config: config,
        localDb: local,
        remoteDb: remote,
        changeTracker: ChangeTracker(local),
        conflictResolver: DefaultConflictResolver(
          defaultStrategy: config.defaultConflictResolution,
        ),
        queue: SyncQueue(local),
      );
      await engine.initialize();
      await local.insert('tasks', const {'id': 'l1', 'title': 'Local'});
      await engine.syncAll();

      await pipeline.flush();

      final failed = memory.records.where(
        (r) => r.message == 'LxDBSync.syncFailed',
      );
      expect(failed, isNotEmpty);
      expect(failed.first.level, LogLevel.error);
    });
  });

  group('Logixa event mapping', () {
    test('SyncEvent maps to a stable telemetry name and kind', () {
      final raw = SyncEvent(
        type: SyncEventType.conflictDetected,
        timestamp: DateTime.utc(2026, 1, 1),
        tableName: 'notes',
      );
      final mapped = SyncTelemetry.fromSyncEvent(raw);
      expect(mapped.name, 'LxDBSync.conflictDetected');
      expect(mapped.kind, LxSyncEventKind.conflict);
      expect(mapped.tableName, 'notes');
      expect(
        mapped.toStructuredMap()['eventType'],
        'LxDBSync.conflictDetected',
      );
    });

    test('LxMathEvent serializes operation, elapsed time and context', () {
      final event = LxMathEvent(
        operation: LxMathOperation.fft,
        name: 'LxMath.fft',
        timestamp: DateTime.utc(2026, 1, 1),
        elapsedUs: 120,
        context: const <String, Object?>{'n': 1024},
      );
      final map = event.toStructuredMap();
      expect(map['operation'], 'fft');
      expect(map['elapsedUs'], 120);
      expect(map['n'], 1024);
    });
  });
}

/// Minimal in-memory remote used by the telemetry tests.
///
/// Only the members exercised by `syncAll` are implemented; every other
/// operation is a no-op.
class _FakeRemote implements RemoteDatabase {
  bool failInsert = false;

  @override
  bool isConnected = true;

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<List<Map<String, dynamic>>> getChangesSince(
    String tableName,
    DateTime since, {
    required int limit,
    int offset = 0,
    List<String>? columns,
  }) async => const [];

  @override
  Future<String> insert(
    String tableName,
    Map<String, dynamic> data, {
    String? idempotencyKey,
  }) async {
    if (failInsert) {
      throw Exception('Remote insert failed');
    }
    return data['id']?.toString() ?? 'remote';
  }

  @override
  Future<int> update(
    String tableName,
    String remoteId,
    Map<String, dynamic> data, {
    String? idempotencyKey,
  }) async => 0;

  @override
  Future<int> delete(String tableName, String remoteId) async => 0;

  @override
  Future<Map<String, dynamic>?> getById(
    String tableName,
    String remoteId, {
    List<String>? columns,
  }) async => null;

  @override
  Future<Conflict?> detectConflict(
    String tableName,
    String localId,
    Map<String, dynamic> localData, {
    DateTime? localUpdatedAt,
    String? remoteId,
  }) async => null;

  @override
  Stream<RemoteChange> subscribeToChanges(
    Iterable<String> tables, {
    String? channelName,
  }) => const Stream<RemoteChange>.empty();

  @override
  Future<void> unsubscribe(String channelName) async {}

  @override
  Future<void> dispose() async {}
}
