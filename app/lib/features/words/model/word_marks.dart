// Marking a guess (`PLAN-phase-11-words.md` §4.1).

/// What one letter of a guess says about the hidden word.
///
/// Ordered worst to best: a key on the letter pad shows the best mark its
/// letter has earned, so [index] is compared (`WordSession.keyMarks`).
enum LetterMark {
  /// Not in the word, or no more of them than are already marked.
  absent,

  /// In the word, in a different place.
  elsewhere,

  /// In the word, in this place.
  correct,
}

/// Marks each letter of [guess] against [target]; both lowercase, same length.
///
/// Two passes, because one gets repeated letters wrong: a letter in the right
/// place must claim its place before an earlier copy is told it is elsewhere.
/// `geese` against `eagle` marks only its first and last `e`.
List<LetterMark> markGuess(String target, String guess) {
  if (guess.length != target.length) {
    throw ArgumentError.value(guess, 'guess', 'must be as long as the target');
  }
  final marks = List.filled(guess.length, LetterMark.absent);
  final unclaimed = <String, int>{};
  for (var i = 0; i < target.length; i++) {
    if (guess[i] == target[i]) {
      marks[i] = LetterMark.correct;
    } else {
      unclaimed[target[i]] = (unclaimed[target[i]] ?? 0) + 1;
    }
  }
  for (var i = 0; i < guess.length; i++) {
    if (marks[i] == LetterMark.correct) continue;
    final left = unclaimed[guess[i]] ?? 0;
    if (left > 0) {
      marks[i] = LetterMark.elsewhere;
      unclaimed[guess[i]] = left - 1;
    }
  }
  return marks;
}
