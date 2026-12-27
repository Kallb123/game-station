// Real letter widths for tests that measure a layout.
//
// Not a `_test.dart` file, so `flutter test` does not try to run it.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

/// Roboto, the face Android draws the app in, loaded for the test. `flutter
/// test` otherwise draws everything in Ahem, whose glyphs are each one em wide:
/// about twice the width of real text, so a layout test in it says "does not
/// fit" about text that fits comfortably on a phone.
///
/// Read from the Flutter SDK's own `material_fonts` artifact rather than
/// committed here: the pinned SDK fixes the version, and CI's SDK has the same
/// files. A missing file fails the test rather than silently measuring Ahem.
Future<void> loadRoboto() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) fail('FLUTTER_ROOT is unset; run this under flutter test');
  final dir = '$root/bin/cache/artifacts/material_fonts';
  final loader = FontLoader('Roboto');
  // Medium because Material 3 draws button labels at w500.
  for (final name in ['Regular', 'Medium', 'Bold']) {
    final file = File('$dir/Roboto-$name.ttf');
    if (!file.existsSync()) fail('no ${file.path}');
    loader.addFont(
      file.readAsBytes().then((bytes) => ByteData.view(bytes.buffer)),
    );
  }
  await loader.load();
}
