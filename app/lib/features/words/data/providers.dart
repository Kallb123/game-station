// Where the word game's screens find the topics.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../model/word_catalog.dart';

/// The loaded topics. `main.dart` overrides this with what
/// `WordCatalogLoader` read; empty by default, so a test or a failed load
/// shows no Words card rather than throwing.
final Provider<WordCatalog> wordCatalogProvider = Provider<WordCatalog>(
  (ref) => WordCatalog.empty(),
);
