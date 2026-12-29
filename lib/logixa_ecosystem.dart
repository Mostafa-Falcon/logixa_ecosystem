// Cross-package telemetry adapters for the Logixa ecosystem.
//
// These adapters are the *only* place where libraries are wired together:
// `logixa_math`, `logixa_db_sync` and `logixa_state` expose opt-in event
// hooks and never import `logixa_logger`. Host applications attach the
// adapters once at startup and every library starts reporting to the same
// `LogPipeline`.
library;

import 'package:logixa_db_sync/logixa_db_sync.dart';
import 'package:logixa_logger/logixa_logger.dart';
import 'package:logixa_math/logixa_math.dart';

/// Routes [LxMathTelemetry] events into a [LogixaLogger].
class LxMathTelemetryAdapter {
  /// Creates an adapter writing to [logger].
  LxMathTelemetryAdapter(this.logger, {this.minLevel = LogLevel.info});

  /// Destination module logger (typically `pipeline.module('math')`).
  final LogixaLogger logger;

  /// Events below this severity are ignored.
  final LogLevel minLevel;

  /// Handles one [LxMathEvent] and forwards it to [logger].
  void call(LxMathEvent event) {
    final level = _levelFor(event);
    if (!level.meets(minLevel)) return;
    logger.log(
      level,
      event.name,
      context: event.toStructuredMap(),
      error: event.error,
    );
  }

  /// Installs this adapter as the global [LxMathTelemetry.onEvent] sink.
  void attach() => LxMathTelemetry.onEvent = call;

  /// Removes this adapter if it is still the active sink.
  void detach() {
    if (LxMathTelemetry.onEvent == call) {
      LxMathTelemetry.onEvent = null;
    }
  }

  LogLevel _levelFor(LxMathEvent event) {
    if (event.error != null) return LogLevel.error;
    final elapsed = event.elapsedUs;
    if (elapsed != null && elapsed > 16000) return LogLevel.warn;
    return LogLevel.info;
  }
}

/// Routes [SyncTelemetry] events into a [LogixaLogger].
class LxSyncTelemetryAdapter {
  /// Creates an adapter writing to [logger].
  LxSyncTelemetryAdapter(this.logger, {this.minLevel = LogLevel.info});

  /// Destination module logger (typically `pipeline.module('sync')`).
  final LogixaLogger logger;

  /// Events below this severity are ignored.
  final LogLevel minLevel;

  /// Handles one [LxSyncEvent] and forwards it to [logger].
  void call(LxSyncEvent event) {
    final level = _levelFor(event);
    if (!level.meets(minLevel)) return;
    logger.log(
      level,
      event.name,
      context: event.toStructuredMap(),
      error: event.error,
    );
  }

  /// Installs this adapter as the global [SyncTelemetry.onEvent] sink.
  void attach() => SyncTelemetry.onEvent = call;

  /// Removes this adapter if it is still the active sink.
  void detach() {
    if (SyncTelemetry.onEvent == call) {
      SyncTelemetry.onEvent = null;
    }
  }

  LogLevel _levelFor(LxSyncEvent event) => switch (event.kind) {
    LxSyncEventKind.failed => LogLevel.error,
    LxSyncEventKind.cancelled => LogLevel.warn,
    LxSyncEventKind.conflict => LogLevel.warn,
    LxSyncEventKind.started || LxSyncEventKind.completed => LogLevel.info,
    LxSyncEventKind.lifecycle => LogLevel.debug,
  };
}
