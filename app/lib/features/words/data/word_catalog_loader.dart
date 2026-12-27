// Reads the word bank out of the asset bundle (`PLAN-phase-11-words.md` §4.2).
//
// `load` never throws, as `QuizCatalogLoader.load` does not (`AGENTS.md`): a
// bad pack is logged and skipped, and the content test is what makes that a CI
// failure long before a device sees it. Nothing calls this until the screens
// arrive (§6, PR 3).

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../model/word_catalog.dart';
import '../model/word_pack.dart';

/// Where the packs every build carries live.
const String wordsAssetDirectory = 'assets/words/store';

/// Loads the bank once; construct with a fake [AssetBundle] in tests.
class WordCatalogLoader {
  /// Creates a loader. [bundle] defaults to [rootBundle].
  WordCatalogLoader({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;

  /// The topics in the index's order, leaving out whatever cannot be read.
  Future<WordCatalog> load() async {
    final ids = await _read('index', parseWordIndex);
    if (ids == null) return WordCatalog.empty();
    final topics = <WordTopic>[];
    for (final id in ids) {
      final topic = await _read(id, (text) => parseWordPack(text, topicId: id));
      if (topic != null) topics.add(topic);
    }
    return WordCatalog(topics: topics);
  }

  Future<T?> _read<T>(String name, T Function(String text) parse) async {
    final path = '$wordsAssetDirectory/$name.json';
    try {
      return parse(await _bundle.loadString(path));
    } catch (e) {
      // Everything, not only `Exception`: a missing asset is a `FlutterError`.
      debugPrint('Words: skipped $path: $e');
      return null;
    }
  }
}
