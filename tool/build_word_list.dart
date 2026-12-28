// Builds the word game's list of real words (`PLAN-phase-11-words.md` §4.7).
//
// The source is the British "large" word list of SCOWL, as Debian packages it.
// It is not committed: it is 1.6 MB, and this keeps about a sixth of it. To
// rebuild, from the repository root:
//
//   apt-get download wbritish-large          # 2020.12.07 made the current list
//   dpkg -x wbritish-large_*.deb /tmp/words
//   dart tool/build_word_list.dart /tmp/words/usr/share/dict/british-english-large
//
// It writes `app/assets/words/dictionary/en_gb.txt`: the plain lowercase words of 3
// to 7 letters, less `tool/word_list_exclusions.txt`, plus
// `tool/word_list_additions.txt`. The licence beside it is the package's own `usr/share/doc/wbritish-large/copyright`; copy it over again
// if the version changes.
//
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';

const String exclusionsPath = 'tool/word_list_exclusions.txt';
const String additionsPath = 'tool/word_list_additions.txt';
const String outputPath = 'app/assets/words/dictionary/en_gb.txt';

/// The lengths a pack may hold (`word_catalog.dart`), so the only ones a row
/// can be.
final RegExp playable = RegExp(r'^[a-z]{3,7}$');

void main(List<String> args) {
  if (args.length != 1) {
    print('usage: dart tool/build_word_list.dart <british-english-large>');
    exitCode = 64;
    return;
  }

  final words = File(
    args.single,
  ).readAsLinesSync(encoding: utf8).where(playable.hasMatch).toSet();
  final excluded = _readList(exclusionsPath);
  final added = _readList(additionsPath);

  // A misspelt exclusion would leave the word it meant in the app.
  final unknown = excluded.difference(words);
  if (unknown.isNotEmpty) {
    print(
      'Not in the source list, so excluding nothing: ${unknown.join(', ')}',
    );
    exitCode = 1;
    return;
  }

  final wrong = [
    for (final word in added)
      if (!playable.hasMatch(word) || words.contains(word)) word,
  ];
  if (wrong.isNotEmpty) {
    print('Not 3 to 7 letters, or already listed: ${wrong.join(', ')}');
    exitCode = 1;
    return;
  }

  final kept = {...words.difference(excluded), ...added}.toList()..sort();
  File(outputPath)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync('${kept.join('\n')}\n');
  print(
    '${kept.length} words: ${excluded.length} excluded, ${added.length} added. '
    'Wrote $outputPath',
  );
}

/// The words in a list file, whose blank and `#` lines are for its reader.
Set<String> _readList(String path) => File(path)
    .readAsLinesSync()
    .where((line) => line.isNotEmpty && !line.startsWith('#'))
    .toSet();
