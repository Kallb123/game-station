// Which sounds each audio setting lets through.

import 'package:flutter_test/flutter_test.dart';
import 'package:zibo_games/core/audio/motif.dart';
import 'package:zibo_games/core/storage/save_data.dart';

void main() {
  Set<Motif> heard(AppSettings settings) =>
      Motif.values.where((m) => m.isAllowedBy(settings)).toSet();

  test('everything plays by default', () {
    expect(heard(const AppSettings()), Motif.values.toSet());
  });

  test('tap sounds off silences placing and erasing, and nothing else', () {
    expect(
      Motif.values.toSet().difference(
        heard(const AppSettings(tapSounds: false)),
      ),
      {Motif.sudokuPlace, Motif.sudokuErase},
    );
  });

  test('sounds off silences everything, whatever tap sounds says', () {
    expect(heard(const AppSettings(sound: false)), isEmpty);
    expect(heard(const AppSettings(sound: false, tapSounds: false)), isEmpty);
  });
}
