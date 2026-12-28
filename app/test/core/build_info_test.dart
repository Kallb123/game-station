// What the settings footer says about the running build, and — the part worth
// having — that the script which stamps a build still agrees with the code that
// reads the stamp.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zibo_games/core/build_info.dart';

void main() {
  group('label', () {
    test('names the version and when it was built', () {
      const info = BuildInfo(
        version: '0.1.0+1',
        timestamp: '2026-08-15T13:07:41Z',
      );

      expect(info.isDevelopment, isFalse);
      expect(info.label, 'Version 0.1.0+1 · built 15 Aug 2026, 13:07 UTC');
    });

    test('reports the build time in UTC whatever zone it was stamped in', () {
      // The same instant as above, written from a machine two hours ahead. A
      // footer that read differently depending on where the build was cut would
      // be no use for telling two builds apart.
      const info = BuildInfo(
        version: '0.1.0+1',
        timestamp: '2026-08-15T15:07:41+02:00',
      );

      expect(info.label, 'Version 0.1.0+1 · built 15 Aug 2026, 13:07 UTC');
    });

    test('falls back to the version alone when the stamp does not parse', () {
      const info = BuildInfo(version: '0.1.0+1', timestamp: 'yesterday-ish');

      expect(info.builtAt, isNull);
      expect(info.label, 'Version 0.1.0+1');
    });

    test(
      'says so rather than inventing a version when nothing was stamped',
      () {
        const info = BuildInfo(version: '', timestamp: '');

        expect(info.isDevelopment, isTrue);
        expect(info.label, developmentLabel);
      },
    );
  });

  group('flavour', () {
    test('adds the home marker to every label form of a private build', () {
      const stamped = BuildInfo(
        version: '0.1.0+1',
        timestamp: '2026-08-15T13:07:41Z',
        flavor: 'private',
      );
      const versionOnly = BuildInfo(
        version: '0.1.0+1',
        timestamp: 'yesterday-ish',
        flavor: 'private',
      );
      const unstamped = BuildInfo(
        version: '',
        timestamp: '',
        flavor: 'private',
      );

      expect(stamped.isHomeBuild, isTrue);
      expect(
        stamped.label,
        'Version 0.1.0+1 · built 15 Aug 2026, 13:07 UTC · home build',
      );
      expect(versionOnly.label, 'Version 0.1.0+1 · home build');
      expect(unstamped.label, '$developmentLabel · home build');
    });

    test('says nothing extra for a store build or no flavour', () {
      for (final flavor in <String?>['store', null]) {
        final info = BuildInfo(
          version: '0.1.0+1',
          timestamp: '2026-08-15T13:07:41Z',
          flavor: flavor,
        );

        expect(info.isHomeBuild, isFalse);
        expect(info.label, isNot(contains('home build')));
      }
    });

    test('is absent under flutter test, so tests run as a non-home build', () {
      expect(BuildInfo.current.flavor, isNull);
    });
  });

  // The guard. `build_info.dart` reads two defines by name and the shell script
  // writes two defines by name, and nothing but this test connects the two
  // strings: rename one and every build goes on succeeding while quietly
  // shipping "Development build" to the release page. That is the failure mode
  // AGENTS.md wants a test for, so the test runs the real script and reads the
  // real flags rather than asserting the names against a copy of themselves.
  group('tool/build_defines.sh', () {
    late Map<String, String> defines;

    // `flutter test` runs from app/, so the script is one level up.
    ProcessResult run({String buildNumber = ''}) => Process.runSync(
      'bash',
      <String>['../tool/build_defines.sh'],
      environment: <String, String>{'BUILD_NUMBER': buildNumber},
    );

    setUpAll(() {
      final result = run();
      expect(result.exitCode, 0, reason: 'the script failed: ${result.stderr}');

      defines = <String, String>{};
      for (final flag in (result.stdout as String).trim().split(' ')) {
        // Split on the first `=` after the flag name: a value may contain one,
        // and nothing rules that out.
        final body = flag
            .replaceFirst('--dart-define=', '')
            .replaceFirst('--', '');
        final separator = body.indexOf('=');
        expect(separator, greaterThan(0), reason: 'unparseable flag: $flag');
        defines[body.substring(0, separator)] = body.substring(separator + 1);
      }
    });

    test('emits the defines build_info.dart reads', () {
      expect(
        defines.keys,
        containsAll(<String>[versionDefine, buildTimeDefine]),
      );
    });

    test('stamps a build that reports a version and a build time', () {
      final info = BuildInfo(
        version: defines[versionDefine]!,
        timestamp: defines[buildTimeDefine]!,
      );

      expect(info.isDevelopment, isFalse);
      expect(info.builtAt, isNotNull);
      expect(info.label, startsWith('Version '));
      expect(info.label, contains(' UTC'));
    });

    test('gives the version pubspec has, then the build number', () {
      final pubspec = File('pubspec.yaml').readAsLinesSync();
      final version = pubspec
          .firstWhere((line) => line.startsWith('version:'))
          .substring('version:'.length)
          .trim();

      final expected = '${version.split('+').first}.${defines['build-number']}';
      expect(defines['build-name'], expected);
      expect(defines[versionDefine], expected);
    });

    // The number has to rise with every build, or a store refuses the APK. It
    // is checked against the clock rather than against a second run, which
    // would land in the same minute.
    test('takes the build number from the clock', () {
      final minutes = DateTime.now()
          .toUtc()
          .difference(DateTime.utc(2026, 12, 27))
          .inMinutes;

      expect(int.parse(defines['build-number']!), closeTo(minutes, 5));
    });

    test('uses BUILD_NUMBER when it is set, so two flavours can share it', () {
      expect(run(buildNumber: '4321').stdout, contains('--build-number=4321 '));
    });

    test('refuses a BUILD_NUMBER that is not a number', () {
      expect(run(buildNumber: 'abc').exitCode, isNot(0));
    });
    // Windows has no bash, and this checks a script only the CI runners and
    // developer machines run. Skipped rather than rewritten in Dart: what is
    // being checked is the shell script itself.
  }, skip: Platform.isWindows ? 'needs bash' : null);
}
