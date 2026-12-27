// The word game's shared look and words (`PLAN-phase-11-words.md` §4.2, §4.4).

import 'package:flutter/material.dart';

import '../../../core/storage/save_data.dart' show WordBand;
import '../../../core/ui/theme.dart';
import '../../../core/ui/tokens.dart';
import '../model/word_marks.dart';

/// The game's name, on its menu and on the Puzzles card. In one place because
/// it may change; it must not become *Wordle*, which is a trademark (§1).
const String wordsMenuTitle = 'Words';

const String surpriseMeLabel = 'Surprise me';
const String showTopicLabel = 'Show the topic';
const String wordTopicsHeading = 'Topics';
const String noTopicsMessage = 'No words this long yet. Try another length.';

/// Shown where the topic would be, when a surprise hides it.
const String surpriseWordLabel = 'Surprise word';
const String checkLabel = 'Check';
const String eraseLabel = 'Erase';

/// Shown in *Check*'s place for a row that is not a word. The line break is
/// where it reads best, and keeps it to the two lines the space holds.
const String unknownWordMessage = "I don't know that word.\nTry another.";
const String wordFoundMessage = 'You found it!';
const String nextWordLabel = 'Next word';
const String backToWordsLabel = 'Back to Words';

String wordWasMessage(String word) => 'The word was ${word.toUpperCase()}';
String wordTopicRevealLabel(String topic) => 'Topic: $topic';
String wordsFoundLabel(int found) =>
    found == 0 ? 'None found yet' : 'Found $found';

/// The number part of a length button, over the word *letters*.
String wordBandNumbers(WordBand band) => band.minLength == band.maxLength
    ? '${band.minLength}'
    : '${band.minLength} or ${band.maxLength}';

/// What a length button is called.
String wordBandLabel(WordBand band) => '${wordBandNumbers(band)} letters';

/// The glyph each pack's `icon` names.
///
/// A `const` map because Flutter's icon tree-shaking refuses an `IconData`
/// built from data. The content test fails on a pack naming a key not here.
const Map<String, IconData> wordTopicIcons = {
  'accessibility_new': Icons.accessibility_new,
  'checkroom': Icons.checkroom,
  'directions_bus': Icons.directions_bus,
  'home': Icons.home,
  'park': Icons.park,
  'pets': Icons.pets,
  'restaurant': Icons.restaurant,
  'school': Icons.school,
};

/// The glyph for [name], or a plain one for a name this build does not know.
IconData wordTopicIcon(String name) => wordTopicIcons[name] ?? Icons.abc;

/// The badge that says a mark without its colour. An absent letter has none:
/// it is dimmed and loses the outline an untried one has.
IconData? markBadge(LetterMark mark) => switch (mark) {
  LetterMark.correct => Icons.check,
  LetterMark.elsewhere => Icons.swap_horiz,
  LetterMark.absent => null,
};

/// The fill and ink for [mark] in the brightness being drawn.
MarkColors markColors(BuildContext context, LetterMark mark) {
  final palette = AppPalette.of(Theme.of(context).brightness);
  return switch (mark) {
    LetterMark.correct => palette.markCorrect,
    LetterMark.elsewhere => palette.markElsewhere,
    LetterMark.absent => palette.markAbsent,
  };
}

/// [letter] and its [mark] as a screen reader says them.
String spokenMark(String letter, LetterMark mark) =>
    '${letter.toUpperCase()}, ${switch (mark) {
      LetterMark.correct => 'right place',
      LetterMark.elsewhere => 'wrong place',
      LetterMark.absent => 'not in the word',
    }}';

/// The Puzzles role colours for everything below it. The palette token is
/// still named `sudoku` (`puzzles_menu_screen.dart`).
class WordsTheme extends StatelessWidget {
  const WordsTheme({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: AppTheme.roleScheme(
          AppPalette.of(theme.brightness).sudoku,
          theme.brightness,
        ),
      ),
      child: child,
    );
  }
}

/// One letter in a box, with its mark if it has one: a cell of the board, and
/// the face of a letter key.
class LetterTile extends StatelessWidget {
  const LetterTile({required this.letter, required this.mark, super.key});

  /// The letter, lowercase, or empty.
  final String letter;

  /// Null until the letter has been checked.
  final LetterMark? mark;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final marked = mark == null ? null : markColors(context, mark!);
    final ink = marked?.ink ?? colors.onSurface;
    final badge = mark == null ? null : markBadge(mark!);
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        return Ink(
          decoration: BoxDecoration(
            color: marked?.fill ?? colors.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(AppSpacing.sm),
            // Only an unchecked letter is outlined, so a letter that is not in
            // the word differs from an untried one by more than its shade.
            border: marked == null
                ? Border.all(color: colors.outline, width: AppBorders.gridBox)
                : null,
          ),
          child: Stack(
            children: [
              Center(
                child: Text(
                  letter.toUpperCase(),
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: side * AppWordSizes.letterShare,
                    height: 1,
                    fontWeight: mark == LetterMark.absent
                        ? FontWeight.w400
                        : FontWeight.w700,
                    color: ink,
                  ),
                ),
              ),
              if (badge != null)
                Positioned(
                  top: 1,
                  right: 1,
                  child: Icon(
                    badge,
                    size: side * AppWordSizes.badgeShare,
                    color: ink,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
