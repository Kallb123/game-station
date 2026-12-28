// Checks a bank directory on disk: every pack through the app's own validator,
// plus the rules only a directory can break (`PLAN-phase-11-words.md` §4.2).

import 'dart:io';

import 'package:zibo_games/core/storage/save_data.dart';
import 'package:zibo_games/features/words/model/word_catalog.dart';
import 'package:zibo_games/features/words/model/word_pack.dart';
import 'package:zibo_games/features/words/ui/words_style.dart';

/// The bank in [directory], for tests that need the real words. Throws on a
/// bad pack: the content test is where that is reported kindly.
WordCatalog readWordBank(Directory directory) => WordCatalog(
  topics: [
    for (final id in parseWordIndex(_read(directory, 'index')))
      parseWordPack(_read(directory, id), topicId: id),
  ],
);

String _read(Directory directory, String name) =>
    File('${directory.path}/$name.json').readAsStringSync();

/// Every problem in [directory], each starting with the file it is in.
List<String> checkWordBank(Directory directory) {
  final problems = <String>[];
  final files = <String>{};
  for (final entry in directory.listSync()) {
    final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    if (entry is! File || !name.endsWith('.json')) {
      problems.add('$name: not a .json file');
    } else {
      files.add(name.substring(0, name.length - '.json'.length));
    }
  }
  if (!files.remove('index')) return [...problems, 'index.json: missing'];

  final List<String> ids;
  try {
    ids = parseWordIndex(_read(directory, 'index'));
  } on WordFormatException catch (e) {
    return [...problems, for (final p in e.problems) 'index.json: $p'];
  }
  for (final id in files.difference(ids.toSet())) {
    problems.add('$id.json: not listed in index.json');
  }
  for (final id in ids) {
    if (!files.contains(id)) {
      problems.add('$id.json: listed in index.json but there is no such file');
      continue;
    }
    try {
      final topic = parseWordPack(_read(directory, id), topicId: id);
      if (!wordTopicIcons.containsKey(topic.icon)) {
        problems.add('$id.json: unknown icon "${topic.icon}"');
      }
      if (!WordBand.values.any(topic.isOfferedIn)) {
        problems.add('$id.json: no length has $minWordsPerBand words');
      }
    } on WordFormatException catch (e) {
      problems.addAll([for (final p in e.problems) '$id.json: $p']);
    }
  }
  return problems;
}

/// How many words each topic has in each band, for a content pull request.
String wordCoverageTable(WordCatalog catalog) {
  final rows = [
    ['topic', for (final band in WordBand.values) band.name],
    for (final topic in catalog.topics)
      [
        topic.id,
        for (final band in WordBand.values) '${topic.wordsIn(band).length}',
      ],
  ];
  return [
    for (final row in rows)
      [row.first.padRight(16), ...row.skip(1).map((c) => c.padLeft(8))].join(),
  ].join('\n');
}
