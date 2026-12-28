// Every key and *Check* on screen, in the windows of `PLAN-phase-11-words.md`
// §4.4, at 100 % and 200 % text, with the longest words. The sizes asserted
// here are the ones the plan's table quotes.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zibo_games/core/storage/save_data.dart';
import 'package:zibo_games/core/ui/big_button.dart';
import 'package:zibo_games/core/ui/tokens.dart';
import 'package:zibo_games/features/words/model/word_catalog.dart';
import 'package:zibo_games/features/words/model/word_session.dart';
import 'package:zibo_games/features/words/ui/letter_keys.dart';
import 'package:zibo_games/features/words/ui/words_play_screen.dart';
import 'package:zibo_games/features/words/ui/words_style.dart';
import 'package:zibo_games/routes.dart';

import '../../../roboto.dart';
import 'words_harness.dart';

/// Ten seven-letter words, under the longest topic name the pack rules make
/// likely, so that whichever is drawn is the widest row.
final _widest = WordCatalog(
  topics: [
    WordTopic(
      id: 'widest',
      name: 'Getting about',
      icon: 'directions_bus',
      words: [for (final c in 'abcdefghij'.split('')) 'giraff$c'],
    ),
  ],
);

/// Each window, with the letter key and board cell it gives at 100 % text.
final _windows = {
  const Size(360, 760): (key: const Size(43, 56), cell: 43),
  const Size(360, 640): (key: const Size(43, 56), cell: 34),
  const Size(600, 960): (key: const Size(77, 72), cell: 76),
  const Size(960, 528): (key: const Size(62, 72), cell: 62),
  const Size(640, 360): (key: const Size(38, 62), cell: 38),
};

void main() {
  setUpAll(loadRoboto);

  for (final MapEntry(key: window, value: expected) in _windows.entries) {
    for (final textScale in [1.0, 2.0]) {
      testWidgets('${window.width.round()}x${window.height.round()} at '
          '${(textScale * 100).round()}% text', (tester) async {
        tester.view.physicalSize = window;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await openWords(
          tester,
          route: AppRoutes.wordsPlay,
          args: const WordsPlayArgs.topic(WordBand.long, 'widest'),
          catalog: _widest,
          wordList: {'example'},
        );

        void onScreen(Finder finder, String what) {
          final rect = tester.getRect(finder);
          expect(
            (Offset.zero & window).expandToInclude(rect),
            Offset.zero & window,
            reason: '$what is whole on screen, at $rect',
          );
        }

        final check = find.byType(BigButton);
        for (final id in [...letterKeyRows.join().split(''), 'erase']) {
          onScreen(find.byKey(ValueKey('wordKey-$id')), id);
        }
        onScreen(check, 'Check');
        expect(
          tester.getSize(check).height,
          greaterThanOrEqualTo(AppTapTargets.primary),
        );
        for (var row = 0; row < maxGuesses; row++) {
          onScreen(find.byKey(ValueKey('wordRow$row')), 'row $row');
        }
        expect(
          tester.getBottomLeft(find.byKey(const ValueKey('wordRow5'))).dy,
          lessThanOrEqualTo(
            window.width > window.height
                ? window.height
                : tester.getTopLeft(find.byType(LetterKeys)).dy,
          ),
        );

        final key = tester.getSize(find.byKey(const ValueKey('wordKey-a')));
        final cell = tester.getSize(find.byType(LetterTile).first).width;
        if (textScale == 1) {
          expect(key.width, closeTo(expected.key.width, 1), reason: '$key');
          expect(key.height, closeTo(expected.key.height, 1), reason: '$key');
          expect(cell, closeTo(expected.cell, 1));
        } else {
          // Large text may take a little from the board, never its use.
          expect(cell, greaterThan(28));
        }

        // The note that refuses a row takes *Check*'s place and moves nothing.
        final keyBefore = tester.getRect(
          find.byKey(const ValueKey('wordKey-a')),
        );
        final checkBefore = tester.getRect(check);
        await guess(tester, 'zzzzzzz');
        onScreen(find.text(unknownWordMessage), 'the note');
        expect(
          checkBefore.expandToInclude(
            tester.getRect(find.text(unknownWordMessage)),
          ),
          checkBefore,
        );
        expect(
          tester.getRect(find.byKey(const ValueKey('wordKey-a'))),
          keyBefore,
        );
        for (var i = 0; i < 7; i++) {
          await tester.tap(find.byKey(const ValueKey('wordKey-erase')));
        }
        await tester.pump();

        // The finishing panel, at its tallest. The board must not move, and
        // both ways on must be reachable.
        final before = tester.getRect(find.byKey(const ValueKey('wordRow0')));
        for (var i = 0; i < maxGuesses; i++) {
          await guess(tester, 'example');
        }
        expect(tester.takeException(), isNull);
        expect(tester.getRect(find.byKey(const ValueKey('wordRow0'))), before);
        onScreen(find.widgetWithText(BigButton, nextWordLabel), 'Next word');
        final back = find.widgetWithText(BigButton, backToWordsLabel);
        await tester.ensureVisible(back);
        await tester.pumpAndSettle();
        onScreen(back, 'Back to Words');
      });
    }
  }
}
