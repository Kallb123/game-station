// Where the word game's screens find the topics.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../model/word_catalog.dart';
import 'word_list_loader.dart';

/// The loaded topics. `main.dart` overrides this with what
/// `WordCatalogLoader` read; empty by default, so a test or a failed load
/// shows no Words card rather than throwing.
final Provider<WordCatalog> wordCatalogProvider = Provider<WordCatalog>(
  (ref) => WordCatalog.empty(),
);

/// Every word a guess may be, or null if the list could not be read
/// (`PLAN-phase-11-words.md` §4.7).
///
/// Read when the play screen first watches it rather than at start-up: it is
/// the largest text file in the app, and only this game wants it. It is then
/// kept.
final FutureProvider<Set<String>?> wordListProvider =
    FutureProvider<Set<String>?>((ref) => WordListLoader().load());
