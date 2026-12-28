// The bundled list of real words, and what may be guessed with it
// (`PLAN-phase-11-words.md` §4.7).

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zibo_games/features/words/data/word_list_loader.dart';
import 'package:zibo_games/features/words/model/word_catalog.dart';
import 'package:zibo_games/features/words/model/word_known.dart';

import 'word_bank_check.dart';

class _FakeBundle extends CachingAssetBundle {
  _FakeBundle(this.text);

  final String? text;

  @override
  Future<ByteData> load(String key) async {
    if (text == null) throw FlutterError('Unable to load asset: $key');
    return ByteData.sublistView(Uint8List.fromList(text!.codeUnits));
  }
}

List<String> _lines(String path) => [
  for (final line in File(path).readAsLinesSync())
    if (line.isNotEmpty && !line.startsWith('#')) line,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the bundled list', () {
    late Set<String> list;
    setUpAll(() async => list = (await WordListLoader().load())!);

    test('is lowercase words of 3 to 7 letters, sorted, none twice', () {
      final lines = _lines(wordListAsset);
      expect(lines.where((w) => !RegExp(r'^[a-z]{3,7}$').hasMatch(w)), isEmpty);
      expect(lines, [...lines.toSet()]..sort());
      expect(list, lines.toSet());
    });

    // The twelve that chose the large list over the standard one, then a few
    // from play.
    for (final word in [
      'loo', 'poo', 'cagoule', 'wellies', 'telly', 'nappy', //
      'mummy', 'daddy', 'colour', 'jumper', 'lolly', 'yucky',
      'nana', 'dino', 'onesie',
    ]) {
      test('has $word', () => expect(list, contains(word)));
    }

    test('has none of the excluded words, and all of the added ones', () {
      final excluded = _lines('../tool/word_list_exclusions.txt').toSet();
      expect(excluded, isNotEmpty);
      expect(list.intersection(excluded), isEmpty);
      expect(list, containsAll(_lines('../tool/word_list_additions.txt')));
    });

    test('carries its licence into the app', () async {
      final notice = await rootBundle.loadString(
        'assets/words/dictionary/LICENSE.txt',
      );
      expect(notice, contains('Copyright 2000-2011 by Kevin Atkinson'));
      expect(
        File('assets/LICENSE-ASSETS.md').readAsStringSync(),
        contains('`words/dictionary/en_gb.txt`'),
      );
    });

    test('every topic word can be guessed, and an excluded one cannot', () {
      final bank = readWordBank(Directory('assets/words/store'));
      for (final word in bank.topics.expand((t) => t.words)) {
        expect(
          isKnownWord(word, list: list, catalog: bank),
          isTrue,
          reason: word,
        );
      }
      for (final word in _lines('../tool/word_list_exclusions.txt')) {
        expect(
          isKnownWord(word, list: list, catalog: bank),
          isFalse,
          reason: word,
        );
      }
    });
  });

  test('a topic word missing from the list is still a word', () {
    final catalog = WordCatalog(
      topics: [
        WordTopic(id: 'x', name: 'X', icon: 'pets', words: const ['zorb']),
      ],
    );
    bool known(String word, Set<String>? list) =>
        isKnownWord(word, list: list, catalog: catalog);

    expect(known('zorb', const {'cat'}), isTrue);
    expect(known('zzzz', const {'cat'}), isFalse);
    expect(known('zzzz', null), isTrue, reason: 'no list, so no refusing');
  });

  for (final (what, text) in [('missing', null), ('empty', '\n')]) {
    test('a $what file is no list rather than an error', () async {
      expect(await WordListLoader(bundle: _FakeBundle(text)).load(), isNull);
    });
  }
}
