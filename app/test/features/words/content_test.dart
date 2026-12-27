// The content test (`PLAN-phase-11-words.md` §4.2): the real bank is sound, and
// every rule that says so is shown to fail against a bank broken in one way
// (`AGENTS.md`: a guard needs its own test).
//
// Whether a word suits a child is not something a test can judge; the owner
// reads the lists (§4.3).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'word_bank_check.dart';

const _tenWords = [
  'cat', 'dog', 'cow', 'pig', 'hen', 'fox', 'bear', 'frog', 'duck', 'goat', //
];

String _index({Object? topics = const ['demo'], Object? format = 1}) =>
    jsonEncode({'format': format, 'topics': topics});

String _pack([Map<String, Object?> changes = const {}]) => jsonEncode({
  'format': 1,
  'id': 'demo',
  'name': 'Demo',
  'icon': 'pets',
  'words': _tenWords,
  ...changes,
});

/// Files that replace or join a sound bank, and the one problem that results.
final _broken = <String, (Map<String, String?>, String)>{
  'a file that is not JSON': ({'notes.txt': 'hi'}, 'notes.txt: not a .json'),
  'a pack the index does not list': (
    {
      'other.json': _pack({'id': 'other'}),
    },
    'other.json: not listed',
  ),
  'an index entry with no file': (
    {
      'index.json': _index(topics: ['demo', 'ghost']),
    },
    'ghost.json: listed in index.json but',
  ),
  'no index': ({'index.json': null}, 'index.json: missing'),
  'a topic listed twice': (
    {
      'index.json': _index(topics: ['demo', 'demo']),
    },
    'index.json: duplicate topic "demo"',
  ),
  'an index of another format': (
    {'index.json': _index(format: 2)},
    'index.json: unsupported format 2',
  ),
  'an index with no topics list': (
    {'index.json': _index(topics: null)},
    'field "topics" must be a list of strings',
  ),
  'a pack that does not parse': (
    {'demo.json': '{"format": 1,'},
    'demo.json: not valid JSON',
  ),
  'a pack that is not an object': (
    {'demo.json': '[]'},
    'top level must be a JSON object',
  ),
  'a pack of another format': (
    {
      'demo.json': _pack({'format': 2}),
    },
    'unsupported format 2',
  ),
  'a missing field': (
    {
      'demo.json': _pack({'name': null}),
    },
    'field "name" must be a string with text in it',
  ),
  'a word that is not a string': (
    {
      'demo.json': _pack({
        'words': [..._tenWords, 7],
      }),
    },
    'field "words" must be a list of strings',
  ),
  'an unknown icon': (
    {
      'demo.json': _pack({'icon': 'dragon'}),
    },
    'unknown icon "dragon"',
  ),
  'an id that is not the file name': (
    {
      'demo.json': _pack({'id': 'other'}),
    },
    'id "other" does not match file name "demo"',
  ),
  'an id of the wrong shape': (
    {
      'index.json': _index(topics: ['Demo_1']),
      'demo.json': null,
      'Demo_1.json': _pack({'id': 'Demo_1'}),
    },
    'id "Demo_1" does not match ^',
  ),
  for (final word in ['Lion', 'ox', 'elephant', 'ice cream', 'café'])
    'the word "$word"': (
      {
        'demo.json': _pack({
          'words': [..._tenWords, word],
        }),
      },
      'word "$word" does not match ^',
    ),
  'a word listed twice': (
    {
      'demo.json': _pack({
        'words': [..._tenWords, 'cat'],
      }),
    },
    'duplicate word "cat"',
  ),
  'nine words in every length': (
    {
      'demo.json': _pack({'words': _tenWords.sublist(1)}),
    },
    'no length has 10 words',
  ),
};

void main() {
  final realBank = Directory('assets/words/store');

  test('the real bank has no problems', () {
    final problems = checkWordBank(realBank);
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('prints the coverage table', () {
    // ignore: avoid_print
    print('\n${wordCoverageTable(readWordBank(realBank))}');
  });

  group('each rule reports a bank broken in that way, and nothing else', () {
    late Directory bank;

    setUp(() => bank = Directory.systemTemp.createTempSync('words_bank'));
    tearDown(() => bank.deleteSync(recursive: true));

    List<String> check(Map<String, String?> changes) {
      final files = {'index.json': _index(), 'demo.json': _pack(), ...changes};
      for (final MapEntry(key: name, value: text) in files.entries) {
        if (text != null) File('${bank.path}/$name').writeAsStringSync(text);
      }
      return checkWordBank(bank);
    }

    test('the unbroken bank reports nothing', () {
      expect(check(const {}), isEmpty);
    });

    for (final MapEntry(key: name, value: (changes, problem))
        in _broken.entries) {
      test(name, () {
        expect(check(changes), [contains(problem)]);
      });
    }
  });
}
