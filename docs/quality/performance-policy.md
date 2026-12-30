# Performance Policy

Hot paths across Logixa libraries must be backed by repeatable `tool/benchmark.dart` runs rather than intuition:

- **`logixa_state`:** Fine-grained signals, glitch-free two-phase diamond propagation, zero rebuild leakage across siblings via `LxWatch` / `LxSelector`.
- **`logixa_router`:** Indexed first/two-literal bucket lookup + fast plain-path parsing (`O(1)` lookup on literal prefixes, zero allocation iterative fast path).
- **`logixa_logger`:** O(1) level gate before `LogRecord` allocation, bounded ring buffers (`MemoryLogSink`, `AsyncBufferedLogSink`, `BatchRemoteLogSink`), deterministic flush ordering without blocking UI isolates.
- **`logixa_math`:** Numerically stable one-pass or compensated formulations, pre-sized buffers, bracketed root finding without exponential blow-up.
- **`logixa_design_system`:** Virtualized tables (`LxVirtualTable`, `LxEnterpriseTable`) keeping widget builds proportional to viewport size rather than dataset length.
