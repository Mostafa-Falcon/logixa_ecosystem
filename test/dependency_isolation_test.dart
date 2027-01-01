import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Ecosystem dependency isolation', () {
    const runtimePackages = <String>[
      'logixa_design_system',
      'logixa_state',
      'logixa_db_sync',
      'logixa_math',
      'logixa_logger',
      'logixa_router',
      'logixa_cli',
    ];

    const pureDartPackages = <String>[
      'logixa_math',
      'logixa_logger',
      'logixa_router',
      'logixa_cli',
    ];

    // The CLI is the one allowed consumer: it dogfoods `logixa_logger` for
    // structured command logging. Every other runtime package stays free of
    // cross-package dependencies.
    const allowedDependencies = <String, Set<String>>{
      'logixa_cli': <String>{'logixa_logger'},
    };

    test(
      'sibling runtime packages declare zero cross-package dependencies',
      () {
        final root = Directory.current.parent;
        final missing = <String>[];
        for (final pkg in runtimePackages) {
          final pubspec = File('${root.path}/$pkg/pubspec.yaml');
          if (!pubspec.existsSync()) {
            missing.add(pkg);
            continue;
          }
          final text = pubspec.readAsStringSync();
          final allowed = allowedDependencies[pkg] ?? const <String>{};
          for (final other in runtimePackages) {
            if (other == pkg || allowed.contains(other)) continue;
            expect(
              RegExp('^\\s+$other:', multiLine: true).hasMatch(text),
              isFalse,
              reason: '$pkg must not depend on $other',
            );
          }
        }
        expect(
          missing,
          isEmpty,
          reason: 'Expected sibling packages under $root',
        );
      },
    );

    test('pure-Dart runtime packages contain zero package:flutter imports', () {
      final root = Directory.current.parent;
      // Only real directives count: a `package:flutter/...` line inside a
      // generator template string (the CLI emits Flutter code as text) is not
      // an import of the Flutter SDK by the package itself. String literals
      // are blanked out first so only top-level code is inspected.
      final directive = RegExp(
        r'''^\s*(?:import|export)\s+['"]package:flutter/''',
        multiLine: true,
      );
      for (final pkg in pureDartPackages) {
        final libDir = Directory('${root.path}/$pkg/lib');
        if (!libDir.existsSync()) continue;
        for (final entity in libDir.listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          final source = _stripStringLiterals(entity.readAsStringSync());
          expect(
            directive.hasMatch(source),
            isFalse,
            reason: '${entity.path} must remain Flutter-free',
          );
        }
      }
    });
  });
}

/// Replaces every string literal in [source] with spaces, preserving line
/// breaks so line-anchored directive regexes still work. Handles raw,
/// single-quoted, double-quoted and triple-quoted literals.
String _stripStringLiterals(String source) {
  final out = StringBuffer();
  var i = 0;
  final length = source.length;
  while (i < length) {
    final char = source[i];
    // Raw string prefix: r'...' or r"..."
    final isRaw =
        char == 'r' &&
        i + 1 < length &&
        (source[i + 1] == "'" || source[i + 1] == '"');
    final quoteStart = isRaw ? i + 1 : i;
    final quote = quoteStart < length ? source[quoteStart] : '';
    if (quote != "'" && quote != '"') {
      out.write(char);
      i++;
      continue;
    }
    final triple =
        quoteStart + 2 < length &&
        source[quoteStart + 1] == quote &&
        source[quoteStart + 2] == quote;
    final delimiter = triple ? quote * 3 : quote;
    var j = quoteStart + delimiter.length;
    while (j < length) {
      if (!isRaw && source[j] == r'\') {
        j += 2;
        continue;
      }
      if (source.startsWith(delimiter, j)) {
        j += delimiter.length;
        break;
      }
      j++;
    }
    // Preserve newlines inside the literal so line numbers stay aligned.
    for (var k = i; k < j && k < length; k++) {
      out.write(source[k] == '\n' ? '\n' : ' ');
    }
    i = j;
  }
  return out.toString();
}
