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
          for (final other in runtimePackages) {
            if (other == pkg) continue;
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
      for (final pkg in pureDartPackages) {
        final libDir = Directory('${root.path}/$pkg/lib');
        if (!libDir.existsSync()) continue;
        for (final entity in libDir.listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          final source = entity.readAsStringSync();
          expect(
            source.contains('package:flutter/'),
            isFalse,
            reason: '${entity.path} must remain Flutter-free',
          );
        }
      }
    });
  });
}
