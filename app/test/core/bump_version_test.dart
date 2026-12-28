// `tool/bump_version.sh` rewrites pubspec and the result is committed without
// anybody reading it, so what it writes, and what it refuses, is pinned here.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late File pubspec;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('bump_version');
    pubspec = File('${dir.path}/pubspec.yaml');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  // `flutter test` runs from app/, so the script is one level up.
  ProcessResult bump(String part) => Process.runSync('bash', <String>[
    '../tool/bump_version.sh',
    part,
    pubspec.path,
  ]);

  group('tool/bump_version.sh', () {
    test('moves the version and the code on by one, and nothing else', () {
      pubspec.writeAsStringSync(
        'name: a\n# why\nversion: 0.5.9+19\n\ndeps:\n  version: 1.0.0+1\n',
      );

      expect((bump('patch').stdout as String).trim(), '0.5.10+20');
      expect(
        pubspec.readAsStringSync(),
        'name: a\n# why\nversion: 0.5.10+20\n\ndeps:\n  version: 1.0.0+1\n',
      );
    });

    test('a minor or major bump resets what follows it, but not the code', () {
      pubspec.writeAsStringSync('version: 1.5.9+19\n');
      expect((bump('minor').stdout as String).trim(), '1.6.0+20');

      pubspec.writeAsStringSync('version: 1.5.9+19\n');
      expect((bump('major').stdout as String).trim(), '2.0.0+20');
    });

    test('refuses any other part, and leaves the file alone', () {
      pubspec.writeAsStringSync('version: 0.5.9+19\n');

      for (final part in <String>['', 'none', 'Minor']) {
        expect(bump(part).exitCode, isNot(0), reason: '"$part"');
      }
      expect(pubspec.readAsStringSync(), 'version: 0.5.9+19\n');
    });

    test('can read the version this app really has', () {
      File('pubspec.yaml').copySync(pubspec.path);

      expect(bump('patch').exitCode, 0);
    });

    test('refuses a version with no code, and leaves the file alone', () {
      pubspec.writeAsStringSync('version: 0.5.9\n');

      expect(bump('patch').exitCode, isNot(0));
      expect(pubspec.readAsStringSync(), 'version: 0.5.9\n');
    });
    // Windows has no bash, and only CI runners and developer machines run this.
  }, skip: Platform.isWindows ? 'needs bash' : null);
}
