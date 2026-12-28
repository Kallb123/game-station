// Which word comes next (`PLAN-phase-11-words.md` §4.3).
//
// A topic's words in one band are shuffled by a stored seed and played in that
// order, so nothing repeats until all of them have been seen, and the save
// holds a seed and counters rather than any word.

import '../../../core/game_rng.dart';
import '../../../core/storage/save_data.dart';
import 'word_catalog.dart';

List<String> _order(List<String> words, int seed) {
  final order = [...words];
  shuffleWith(order, GameRng(seed));
  return order;
}

/// Where to play from in [words], given the [stored] place if there is one.
///
/// A stored pool that differs from [words] keeps its seed and restarts:
/// words were added or removed. So does a `next` outside the order, which only
/// a damaged save can hold.
WordTopicProgress currentPlace(
  List<String> words,
  WordTopicProgress? stored,
  GameRng rng,
) {
  if (words.isEmpty) throw ArgumentError.value(words, 'words', 'is empty');
  if (stored == null) {
    return WordTopicProgress(
      seed: rng.nextUint32(),
      next: 0,
      pool: words.length,
    );
  }
  final fits =
      stored.pool == words.length &&
      stored.next >= 0 &&
      stored.next < words.length;
  return WordTopicProgress(
    seed: stored.seed,
    next: fits ? stored.next : 0,
    pool: words.length,
    found: stored.found,
  );
}

/// The word at [place], which must have come from [currentPlace] or
/// [placeAfter] over the same [words] (`WordTopic.wordsIn`).
String wordAt(List<String> words, WordTopicProgress place) =>
    _order(words, place.seed)[place.next];

/// The place after the word at [place] is finished, [found] or not.
///
/// Past the end of an order a new seed is drawn. If the new order opens with
/// the word just played, that word is passed over and loses its turn, which it
/// has just had: the fix has to survive a restart, and only the seed and the
/// index are saved.
WordTopicProgress placeAfter(
  List<String> words,
  WordTopicProgress place,
  GameRng rng, {
  required bool found,
}) {
  var seed = place.seed;
  var next = place.next + 1;
  if (next >= words.length) {
    final played = wordAt(words, place);
    seed = rng.nextUint32();
    next = words.length > 1 && _order(words, seed).first == played ? 1 : 0;
  }
  return WordTopicProgress(
    seed: seed,
    next: next,
    pool: words.length,
    found: place.found + (found ? 1 : 0),
  );
}

/// The topic *Surprise me* plays in [band]: any offered one, evenly, passing
/// over [lastTopicId] when there is another. Null when none is offered.
WordTopic? surpriseTopic(
  WordCatalog catalog,
  WordBand band,
  GameRng rng, {
  String? lastTopicId,
}) {
  final offered = catalog.offeredIn(band);
  if (offered.isEmpty) return null;
  final fresh = [
    for (final t in offered)
      if (t.id != lastTopicId) t,
  ];
  final from = fresh.isEmpty ? offered : fresh;
  return from[rng.nextInt(from.length)];
}
