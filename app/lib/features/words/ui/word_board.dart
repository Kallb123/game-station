// The six rows of guesses (`PLAN-phase-11-words.md` §4.4).

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/ui/tokens.dart';
import '../model/word_session.dart';
import 'words_style.dart';

/// Draws [session] as a grid of square cells, as large as its box allows.
class WordBoard extends StatelessWidget {
  const WordBoard({required this.session, super.key});

  final WordSession session;

  @override
  Widget build(BuildContext context) {
    final length = session.target.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = [
          (constraints.maxWidth - (length - 1) * AppWordSizes.gap) / length,
          (constraints.maxHeight - (maxGuesses - 1) * AppWordSizes.gap) /
              maxGuesses,
          AppWordSizes.cellMax,
        ].reduce(math.min);
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppWordSizes.gap,
            children: [
              for (var row = 0; row < maxGuesses; row++) _row(row, cell),
            ],
          ),
        );
      },
    );
  }

  Widget _row(int row, double cell) {
    final guesses = session.guesses;
    final checked = row < guesses.length ? guesses[row] : null;
    final current = row == guesses.length && !session.isOver;
    final letters = checked?.word ?? (current ? session.entry : '');
    final length = session.target.length;

    // One sentence a row rather than a stop per cell: thirty empty boxes are
    // thirty swipes between the board and the keys.
    final spoken = checked != null
        ? [
            for (var i = 0; i < length; i++)
              spokenMark(letters[i], checked.marks[i]),
          ].join('. ')
        : current
        ? [
            for (var i = 0; i < length; i++)
              i < letters.length ? letters[i].toUpperCase() : 'empty',
          ].join(', ')
        : 'empty';

    return Semantics(
      key: ValueKey('wordRow$row'),
      container: true,
      excludeSemantics: true,
      // Read out as it is marked, without the child having to find the row.
      liveRegion: checked != null && row == guesses.length - 1,
      label: 'Guess ${row + 1}: $spoken',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppWordSizes.gap,
        children: [
          for (var i = 0; i < length; i++)
            SizedBox.square(
              dimension: cell,
              child: LetterTile(
                letter: i < letters.length ? letters[i] : '',
                mark: checked?.marks[i],
              ),
            ),
        ],
      ),
    );
  }
}
