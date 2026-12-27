// Parsing and validating a topic pack or the index
// (`PLAN-phase-11-words.md` §4.2).
//
// One validator for the loader, which skips a bad pack, and the content test,
// which fails CI on one, for the reason `quiz_pack.dart` gives: a rule only
// one of them knew would let a bad pack through the other. It collects every
// problem rather than stopping at the first.

import 'dart:convert';

import 'word_catalog.dart';

/// A pack or index that cannot be used, with every reason found.
class WordFormatException implements Exception {
  /// Creates an exception; [problems] must not be empty.
  WordFormatException(List<String> problems)
    : problems = List.unmodifiable(problems);

  /// Human-readable problems, one per line of a test failure.
  final List<String> problems;

  @override
  String toString() => 'WordFormatException: ${problems.join('; ')}';
}

final RegExp _topicIdShape = RegExp(r'^[a-z-]+$');
final RegExp _wordShape = RegExp('^[a-z]{$minWordLength,$maxWordLength}\$');

/// Parses `index.json` into topic ids in menu order; throws
/// [WordFormatException] if it is unusable.
List<String> parseWordIndex(String json) {
  final problems = <String>[];
  final root = _decode(json, problems);
  final topics = _strings(root, 'topics', problems);
  _checkRepeats(topics, 'topic', problems);
  if (problems.isNotEmpty) throw WordFormatException(problems);
  return topics;
}

/// Parses one pack; throws [WordFormatException] listing every problem.
///
/// [topicId] is the file name without `.json`, and the pack's `id` must equal
/// it, so a copied pack cannot silently shadow another.
WordTopic parseWordPack(String json, {required String topicId}) {
  final problems = <String>[];
  final root = _decode(json, problems);
  final id = _string(root, 'id', problems);
  final name = _string(root, 'name', problems);
  final icon = _string(root, 'icon', problems);
  final words = _strings(root, 'words', problems);

  if (id.isNotEmpty && id != topicId) {
    problems.add('id "$id" does not match file name "$topicId"');
  }
  if (id.isNotEmpty && !_topicIdShape.hasMatch(id)) {
    problems.add('id "$id" does not match ${_topicIdShape.pattern}');
  }
  for (final word in words) {
    if (!_wordShape.hasMatch(word)) {
      problems.add('word "$word" does not match ${_wordShape.pattern}');
    }
  }
  _checkRepeats(words, 'word', problems);

  if (problems.isNotEmpty) throw WordFormatException(problems);
  return WordTopic(id: id, name: name, icon: icon, words: words);
}

/// The top-level object. Unlike the field readers this throws at once when
/// there is no object, because every later problem would only repeat that one.
Map<String, Object?> _decode(String json, List<String> problems) {
  final Object? root;
  try {
    root = jsonDecode(json);
  } on FormatException catch (e) {
    throw WordFormatException(['not valid JSON: ${e.message}']);
  }
  if (root is! Map<String, Object?>) {
    throw WordFormatException(['top level must be a JSON object']);
  }
  final format = root['format'];
  if (format != wordPackFormat) {
    problems.add('unsupported format $format, expected $wordPackFormat');
  }
  return root;
}

/// The non-blank string at [key], or `''` with a problem recorded.
String _string(Map<String, Object?> root, String key, List<String> problems) {
  final value = root[key];
  if (value is String && value.trim().isNotEmpty) return value;
  problems.add('field "$key" must be a string with text in it');
  return '';
}

/// The list of strings at [key], or an empty one with a problem recorded.
List<String> _strings(
  Map<String, Object?> root,
  String key,
  List<String> problems,
) {
  final value = root[key];
  if (value is List<Object?> && value.every((item) => item is String)) {
    return value.cast<String>();
  }
  problems.add('field "$key" must be a list of strings');
  return const [];
}

void _checkRepeats(List<String> items, String kind, List<String> problems) {
  final seen = <String>{};
  for (final item in items) {
    if (!seen.add(item)) problems.add('duplicate $kind "$item"');
  }
}
