// One word being guessed (`PLAN-phase-11-words.md` §4.4). Plain Dart: the play
// screen owns rebuilding, so a whole game runs in a plain `test()`.

import 'word_marks.dart';

/// Guesses a child gets at one word.
const int maxGuesses = 6;

/// A checked row: what was guessed and how each letter was marked.
class WordGuess {
  /// Creates a row; [marks] has one entry per letter of [word].
  WordGuess(this.word, List<LetterMark> marks)
    : marks = List.unmodifiable(marks);

  /// The guess, lowercase.
  final String word;

  /// One mark per letter.
  final List<LetterMark> marks;
}

/// The rows guessed so far, the row being typed, and whether it is over.
class WordSession {
  /// Starts guessing [target], a lowercase word.
  WordSession(this.target);

  /// The hidden word.
  final String target;

  final List<WordGuess> _guesses = [];
  String _entry = '';

  /// The checked rows, first to last.
  List<WordGuess> get guesses => List.unmodifiable(_guesses);

  /// The letters typed into the current row.
  String get entry => _entry;

  /// Whether the word was guessed.
  bool get isFound => _guesses.isNotEmpty && _guesses.last.word == target;

  /// Whether there is nothing left to guess: found, or out of guesses.
  bool get isOver => isFound || _guesses.length >= maxGuesses;

  /// Whether the row is full, so *Check* does something.
  bool get canCheck => !isOver && _entry.length == target.length;

  /// Adds [letter], one lowercase a to z. Ignored when the row is full or the
  /// word is over, as a tap past the end of a row should be.
  void type(String letter) {
    assert(RegExp(r'^[a-z]$').hasMatch(letter), 'one letter a to z: $letter');
    if (isOver || _entry.length >= target.length) return;
    _entry += letter;
  }

  /// Removes the last typed letter, if there is one.
  void erase() {
    if (_entry.isNotEmpty) _entry = _entry.substring(0, _entry.length - 1);
  }

  /// Marks the row and starts the next, or returns null if it is not full.
  WordGuess? check() {
    if (!canCheck) return null;
    final guess = WordGuess(_entry, markGuess(target, _entry));
    _guesses.add(guess);
    _entry = '';
    return guess;
  }

  /// The best mark each guessed letter has earned. A letter not in the map has
  /// not been tried.
  Map<String, LetterMark> get keyMarks {
    final best = <String, LetterMark>{};
    for (final guess in _guesses) {
      for (var i = 0; i < guess.word.length; i++) {
        final letter = guess.word[i];
        final mark = guess.marks[i];
        final held = best[letter];
        if (held == null || mark.index > held.index) best[letter] = mark;
      }
    }
    return best;
  }
}
