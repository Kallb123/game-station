// The 26 letters and *Erase* (`PLAN-phase-11-words.md` §4.4).

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/ui/tokens.dart';
import '../model/word_marks.dart';
import 'words_style.dart';

/// Alphabetical, because that is the order a young child knows, in rows short
/// enough that a key on a phone can be hit.
const List<String> letterKeyRows = ['abcdefg', 'hijklmn', 'opqrstu', 'vwxyz'];

const int _columns = 7;

/// How tall the keys are when each is [keyHeight] tall.
double letterKeysHeight(double keyHeight) =>
    letterKeyRows.length * keyHeight +
    (letterKeyRows.length - 1) * AppWordSizes.gap;

/// The letter keys, each [keyHeight] tall and as wide as the box allows.
class LetterKeys extends StatelessWidget {
  const LetterKeys({
    required this.keyHeight,
    required this.marks,
    required this.onLetter,
    required this.onErase,
    super.key,
  });

  final double keyHeight;

  /// The best mark each tried letter has earned (`WordSession.keyMarks`).
  final Map<String, LetterMark> marks;
  final ValueChanged<String> onLetter;
  final VoidCallback onErase;

  @override
  Widget build(BuildContext context) {
    const gap = AppWordSizes.gap;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(
          (constraints.maxWidth - (_columns - 1) * gap) / _columns,
          AppWordSizes.keyMaxWidth,
        );
        return Center(
          heightFactor: 1,
          child: SizedBox(
            width: _columns * width + (_columns - 1) * gap,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: gap,
              children: [
                for (final row in letterKeyRows)
                  SizedBox(
                    height: keyHeight,
                    child: Row(
                      spacing: gap,
                      children: [
                        for (final letter in row.split(''))
                          SizedBox(
                            width: width,
                            height: keyHeight,
                            child: _letter(letter),
                          ),
                        // Two keys wide, so the last row ends level.
                        if (row.length < _columns)
                          Expanded(
                            child: SizedBox(
                              height: keyHeight,
                              child: _erase(context),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _letter(String letter) {
    final mark = marks[letter];
    return _Key(
      key: ValueKey('wordKey-$letter'),
      label: mark == null ? letter.toUpperCase() : spokenMark(letter, mark),
      // Still usable after an absent mark: a key that ignores taps looks
      // broken (§4.4).
      onTap: () => onLetter(letter),
      child: LetterTile(letter: letter, mark: mark),
    );
  }

  Widget _erase(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return _Key(
      key: const ValueKey('wordKey-erase'),
      label: eraseLabel,
      onTap: onErase,
      child: Ink(
        decoration: BoxDecoration(
          color: colors.secondaryContainer,
          borderRadius: BorderRadius.circular(AppSpacing.sm),
        ),
        child: Center(
          child: Icon(
            Icons.backspace_outlined,
            size: AppIconSizes.large,
            color: colors.onSecondaryContainer,
          ),
        ),
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.label,
    required this.onTap,
    required this.child,
    super.key,
  });

  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    excludeSemantics: true,
    label: label,
    onTap: onTap,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppSpacing.sm),
      child: child,
    ),
  );
}
