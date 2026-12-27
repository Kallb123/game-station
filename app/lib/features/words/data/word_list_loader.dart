// Reads the list of real words out of the asset bundle
// (`PLAN-phase-11-words.md` §4.7).

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Built by `tool/build_word_list.dart`: one lowercase word a line.
const String wordListAsset = 'assets/words/dictionary/en_gb.txt';

/// Loads the list; construct with a fake [AssetBundle] in tests.
class WordListLoader {
  /// Creates a loader. [bundle] defaults to [rootBundle].
  WordListLoader({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;

  /// The words, or null if they cannot be read. Never throws, as
  /// `WordCatalogLoader.load` does not: without a list the game accepts every
  /// row, which is better than refusing every one.
  Future<Set<String>?> load() async {
    try {
      // Not `loadString`, which starts an isolate for a file this size and
      // caches a second copy of it for as long as the app runs.
      final bytes = await _bundle.load(wordListAsset);
      final words = const LineSplitter()
          .convert(ascii.decode(Uint8List.sublistView(bytes)))
          .where((line) => line.isNotEmpty)
          .toSet();
      return words.isEmpty ? null : words;
    } catch (e) {
      // Everything, not only `Exception`: a missing asset is a `FlutterError`.
      debugPrint('Words: accepting any row, no $wordListAsset: $e');
      return null;
    }
  }
}
