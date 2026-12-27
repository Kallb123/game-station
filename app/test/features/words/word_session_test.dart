// One word from first letter to last guess (`PLAN-phase-11-words.md` §4.4).

import 'package:flutter_test/flutter_test.dart';
import 'package:zibo_games/features/words/model/word_marks.dart';
import 'package:zibo_games/features/words/model/word_session.dart';

void _type(WordSession session, String word) =>
    word.split('').forEach(session.type);

void main() {
  test('finding the word ends it', () {
    final session = WordSession('frog');
    _type(session, 'goat');
    expect(session.check()!.word, 'goat');
    expect(session.isOver, isFalse);
    expect(session.entry, isEmpty);

    _type(session, 'frog');
    expect(session.check()!.marks, everyElement(LetterMark.correct));
    expect(session.isFound, isTrue);
    expect(session.isOver, isTrue);

    session.type('a');
    expect(session.entry, isEmpty);
  });

  test('six guesses end it, unfound', () {
    final session = WordSession('cat');
    for (var i = 0; i < maxGuesses; i++) {
      expect(session.isOver, isFalse);
      _type(session, 'dog');
      expect(session.check(), isNotNull);
    }
    expect(session.isOver, isTrue);
    expect(session.isFound, isFalse);
    expect(session.guesses, hasLength(6));
  });

  test('the sixth guess can still find it', () {
    final session = WordSession('cat');
    for (final word in ['dog', 'dog', 'dog', 'dog', 'dog', 'cat']) {
      _type(session, word);
      session.check();
    }
    expect(session.isFound, isTrue);
  });

  test('a short row cannot be checked and a full one takes no more', () {
    final session = WordSession('cat');
    _type(session, 'do');
    expect(session.canCheck, isFalse);
    expect(session.check(), isNull);
    expect(session.guesses, isEmpty);
    expect(session.entry, 'do');

    _type(session, 'gs');
    expect(session.entry, 'dog');
    expect(session.canCheck, isTrue);
  });

  test('erase takes the last letter, and nothing from an empty row', () {
    final session = WordSession('cat');
    session.erase();
    _type(session, 'do');
    session.erase();
    expect(session.entry, 'd');
  });

  test('a key keeps the best mark its letter has earned', () {
    final session = WordSession('eagle');
    _type(session, 'geese');
    session.check();
    // One `e` is elsewhere, two absent and one correct: correct wins.
    expect(session.keyMarks, {
      'g': LetterMark.elsewhere,
      'e': LetterMark.correct,
      's': LetterMark.absent,
    });

    // A later, worse mark does not take it back.
    _type(session, 'tepee');
    session.check();
    expect(session.keyMarks['e'], LetterMark.correct);
    expect(session.keyMarks['t'], LetterMark.absent);
    expect(session.keyMarks.containsKey('z'), isFalse);
  });
}
