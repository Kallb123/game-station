// Marking (`PLAN-phase-11-words.md` §4.1), repeated letters above all: a wrong
// mark misleads the child about the word they are solving.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zibo_games/features/words/model/word_marks.dart';

import 'word_bank_check.dart';

/// `C` correct, `e` elsewhere, `.` absent.
String _marks(String target, String guess) => [
  for (final mark in markGuess(target, guess))
    switch (mark) {
      LetterMark.correct => 'C',
      LetterMark.elsewhere => 'e',
      LetterMark.absent => '.',
    },
].join();

void main() {
  test('marks right place, wrong place and not in the word', () {
    expect(_marks('tiger', 'tiger'), 'CCCCC');
    expect(_marks('frog', 'goat'), 'ee..');
    expect(_marks('cat', 'pig'), '...');
  });

  test('a repeated letter is marked no more often than the word has it', () {
    expect(_marks('apple', 'paper'), 'eeCe.');
    expect(_marks('eagle', 'geese'), 'ee..C');
    // The right place claims the only `e` before the earlier one is looked at.
    expect(_marks('table', 'eerie'), '....C');
    // Two in the word, one guessed.
    expect(_marks('kettle', 'planet'), '.e..ee');
  });

  test('refuses a guess of another length', () {
    expect(() => markGuess('cat', 'goat'), throwsArgumentError);
  });

  test('coloured letters match the shared letters for every pair of words', () {
    // For any pair, each letter is coloured exactly as often as both words
    // have it, whatever order the passes run in.
    final words = <String>{
      for (final topic in readWordBank(Directory('assets/words/store')).topics)
        ...topic.words,
    }.toList();
    var pairs = 0;
    for (final target in words) {
      for (final guess in words) {
        if (guess.length != target.length) continue;
        pairs++;
        final marks = markGuess(target, guess);
        final coloured = <String, int>{};
        for (var i = 0; i < guess.length; i++) {
          if ((marks[i] == LetterMark.correct) != (guess[i] == target[i])) {
            fail('$guess against $target: place $i');
          }
          if (marks[i] != LetterMark.absent) {
            coloured[guess[i]] = (coloured[guess[i]] ?? 0) + 1;
          }
        }
        for (final letter in guess.split('').toSet()) {
          final inTarget = letter.allMatches(target).length;
          final inGuess = letter.allMatches(guess).length;
          final shared = inTarget < inGuess ? inTarget : inGuess;
          if ((coloured[letter] ?? 0) != shared) {
            fail('$guess against $target: "$letter"');
          }
        }
      }
    }
    expect(pairs, greaterThan(10000));
  });
}
