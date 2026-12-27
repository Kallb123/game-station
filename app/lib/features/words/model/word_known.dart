// Whether a row is a word (`PLAN-phase-11-words.md` §4.7).

import 'word_catalog.dart';

/// Whether [word] may be guessed: it is in [list], or it is a word of any topic
/// in [catalog], so that a hidden word can never be refused however the two
/// drift apart. With no [list], because it has not loaded or cannot be read,
/// every row may be guessed.
bool isKnownWord(
  String word, {
  required Set<String>? list,
  required WordCatalog catalog,
}) =>
    list == null ||
    list.contains(word) ||
    catalog.topics.any((topic) => topic.words.contains(word));
