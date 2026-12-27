// The order words are played in (`PLAN-phase-11-words.md` §4.3).

import 'package:flutter_test/flutter_test.dart';
import 'package:zibo_games/core/game_rng.dart';
import 'package:zibo_games/core/storage/save_data.dart';
import 'package:zibo_games/features/words/model/word_catalog.dart';
import 'package:zibo_games/features/words/model/word_picker.dart';

final _animals = WordTopic(
  id: 'animals',
  name: 'Animals',
  icon: 'pets',
  words: const [
    'pig', 'cat', 'dog', 'cow', 'hen', 'fox', 'bear', 'frog', 'duck', 'goat', //
    'tiger',
  ],
);

WordTopic _topic(String id, {int words = 10}) => WordTopic(
  id: id,
  name: id,
  icon: 'pets',
  words: _animals.words.take(words).toList(),
);

void main() {
  final words = _animals.wordsIn(WordBand.short);

  test('a band holds its lengths, sorted', () {
    expect(words, [
      'bear', 'cat', 'cow', 'dog', 'duck', 'fox', 'frog', 'goat', 'hen', //
      'pig',
    ]);
    expect(_animals.wordsIn(WordBand.medium), ['tiger']);
    expect(
      [
        for (var n = minWordLength; n <= maxWordLength; n++) 'a' * n,
      ].map((word) => WordBand.values.where((band) => band.holds(word)).length),
      everyElement(1),
    );
  });

  test('a topic is offered at ten words, not nine', () {
    final catalog = WordCatalog(
      topics: [_topic('nine', words: 9), _topic('ten')],
    );
    expect(catalog.offeredIn(WordBand.short).map((t) => t.id), ['ten']);
    expect(catalog.offeredIn(WordBand.medium), isEmpty);
  });

  test('every word is played once before any repeats, and never twice '
      'running', () {
    // 200 seeds of ten words: the reseed opens with the word just played about
    // one time in ten, so the pass-over is exercised many times.
    var passedOver = 0;
    for (var seed = 0; seed < 200; seed++) {
      final rng = GameRng(seed);
      var place = currentPlace(words, null, rng);
      final played = <String>[];
      for (var i = 0; i < words.length; i++) {
        // Through storage each time, as a restart between words would.
        place = currentPlace(words, place, rng);
        played.add(wordAt(words, place));
        place = placeAfter(words, place, rng, found: i.isEven);
      }
      expect(played.toSet(), words.toSet());
      expect(place.found, 5);
      if (place.next == 1) passedOver++;
      expect(wordAt(words, place), isNot(played.last));
    }
    expect(passedOver, greaterThan(0));
  });

  test('the same place is the same word, so leaving a word keeps it', () {
    final place = currentPlace(words, null, GameRng(1));
    final later = currentPlace(words, place, GameRng(99));
    expect(later, place);
    expect(wordAt(words, later), wordAt(words, place));
  });

  test('a changed word count restarts the order under the same seed', () {
    const stored = WordTopicProgress(seed: 5, next: 7, pool: 12, found: 6);
    expect(
      currentPlace(words, stored, GameRng(1)),
      const WordTopicProgress(seed: 5, next: 0, pool: 10, found: 6),
    );
  });

  test('a place outside the order restarts it', () {
    for (final next in [-1, 10, 400]) {
      expect(
        currentPlace(
          words,
          WordTopicProgress(seed: 5, next: next, pool: 10),
          GameRng(1),
        ).next,
        0,
      );
    }
  });

  group('surprise me', () {
    final catalog = WordCatalog(
      topics: [_topic('a'), _topic('b'), _topic('c'), _topic('few', words: 9)],
    );

    Set<String?> drawn(WordCatalog from, String? last) => {
      for (var seed = 0; seed < 60; seed++)
        surpriseTopic(
          from,
          WordBand.short,
          GameRng(seed),
          lastTopicId: last,
        )?.id,
    };

    test('draws every offered topic and no other', () {
      expect(drawn(catalog, null), {'a', 'b', 'c'});
    });

    test('passes over the topic just played', () {
      expect(drawn(catalog, 'b'), {'a', 'c'});
    });

    test('repeats a topic when it is the only one', () {
      expect(drawn(WordCatalog(topics: [_topic('a')]), 'a'), {'a'});
    });

    test('is null when nothing is offered', () {
      expect(drawn(WordCatalog.empty(), null), {null});
    });
  });
}
