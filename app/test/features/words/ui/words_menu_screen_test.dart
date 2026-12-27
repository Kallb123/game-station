// The Words menu (`PLAN-phase-11-words.md` §4.5).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zibo_games/core/storage/save_data.dart';
import 'package:zibo_games/core/ui/big_button.dart';
import 'package:zibo_games/features/words/model/word_catalog.dart';
import 'package:zibo_games/features/words/ui/word_board.dart';
import 'package:zibo_games/features/words/ui/words_play_screen.dart';
import 'package:zibo_games/features/words/ui/words_style.dart';

import 'words_harness.dart';

void main() {
  testWidgets('a length is chosen, remembered and used for the next word', (
    tester,
  ) async {
    final container = await openWords(tester);
    expect(wordsOf(container).band, WordBand.short);

    await tester.tap(find.byKey(const ValueKey('wordBand-medium')));
    await tester.pumpAndSettle();
    expect(wordsOf(container).band, WordBand.medium);

    await tester.tap(find.text('Animals'));
    await tester.pumpAndSettle();
    final board = tester.widget<WordBoard>(find.byType(WordBoard));
    expect(board.session.target, hasLength(5));
  });

  testWidgets('the length buttons say their whole name and which is chosen', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await openWords(tester);

    expect(
      tester.getSemantics(find.byKey(const ValueKey('wordBand-short'))),
      isSemantics(label: '3 or 4 letters', isButton: true, isSelected: true),
    );
    expect(
      tester.getSemantics(find.byKey(const ValueKey('wordBand-medium'))),
      isSemantics(label: '5 letters', isButton: true, isSelected: false),
    );
    handle.dispose();
  });

  testWidgets('a topic shows how many of its words have been found', (
    tester,
  ) async {
    await openWords(
      tester,
      words: const WordsProgress(
        topics: {
          'animals:short': WordTopicProgress(
            seed: 1,
            next: 3,
            pool: 12,
            found: 7,
          ),
        },
      ),
    );

    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Animals'),
        matching: find.text('Found 7'),
      ),
      findsOneWidget,
    );
    expect(find.text('Found 7'), findsOneWidget);
  });

  testWidgets('the hint toggle is on at first and is remembered', (
    tester,
  ) async {
    final container = await openWords(tester);
    expect(wordsOf(container).surpriseHint, isTrue);

    await tester.tap(find.text(showTopicLabel));
    await tester.pumpAndSettle();

    expect(wordsOf(container).surpriseHint, isFalse);
  });

  testWidgets('Surprise me starts a word of the chosen length', (tester) async {
    await openWords(tester, words: const WordsProgress(band: WordBand.long));

    await tester.tap(find.text(surpriseMeLabel));
    await tester.pumpAndSettle();

    expect(find.byType(WordsPlayScreen), findsOneWidget);
    final board = tester.widget<WordBoard>(find.byType(WordBoard));
    expect(board.session.target.length, inInclusiveRange(6, 7));
  });

  testWidgets('a length with no topic says so and offers no surprise', (
    tester,
  ) async {
    await openWords(tester, catalog: WordCatalog.empty());

    expect(find.text(noTopicsMessage), findsOneWidget);
    final surprise = tester.widget<BigButton>(find.byType(BigButton));
    expect(surprise.onPressed, isNull);
  });
}
