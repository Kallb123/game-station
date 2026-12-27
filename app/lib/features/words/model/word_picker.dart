// Which word comes next (`PLAN-phase-11-words.md` §4.3).
//
// A topic's words in one band are shuffled by a stored seed and played in that
// order, so nothing repeats until all of them have been seen, and the save
// holds three integers rather than any word.

import '../../../core/game_rng.dart';
import 'word_catalog.dart';

/// A place in one topic and band's shuffled order: the seed that gives the
/// order, the index of the word being played, and how many words the order was
/// built over.
typedef WordPlace = ({int seed, int next, int pool});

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
WordPlace currentPlace(List<String> words, WordPlace? stored, GameRng rng) {
  if (words.isEmpty) throw ArgumentError.value(words, 'words', 'is empty');
  if (stored == null) {
    return (seed: rng.nextUint32(), next: 0, pool: words.length);
  }
  final fits =
      stored.pool == words.length &&
      stored.next >= 0 &&
      stored.next < words.length;
  return (seed: stored.seed, next: fits ? stored.next : 0, pool: words.length);
}

/// The word at [place], which must have come from [currentPlace] or
/// [placeAfter] over the same [words] (`WordTopic.wordsIn`).
String wordAt(List<String> words, WordPlace place) =>
    _order(words, place.seed)[place.next];

/// The place after the word at [place] is finished, found or not.
///
/// Past the end of an order a new seed is drawn. If the new order opens with
/// the word just played, that word is passed over and loses its turn, which it
/// has just had: the fix has to survive a restart, and only the seed and the
/// index are saved.
WordPlace placeAfter(List<String> words, WordPlace place, GameRng rng) {
  if (place.next + 1 < words.length) {
    return (seed: place.seed, next: place.next + 1, pool: words.length);
  }
  final played = wordAt(words, place);
  final seed = rng.nextUint32();
  final repeats = words.length > 1 && _order(words, seed).first == played;
  return (seed: seed, next: repeats ? 1 : 0, pool: words.length);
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
