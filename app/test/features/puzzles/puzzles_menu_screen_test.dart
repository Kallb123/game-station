// The Puzzles menu: a card per game, each leading to its game's menu, and
// nothing else on the screen (PLAN-phase-9-tracks.md §4.14).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zibo_games/core/storage/save_store.dart';
import 'package:zibo_games/features/puzzles/puzzles_menu_screen.dart';
import 'package:zibo_games/features/sudoku/data/providers.dart';
import 'package:zibo_games/features/sudoku/ui/sudoku_menu_screen.dart';
import 'package:zibo_games/features/tracks/data/providers.dart';
import 'package:zibo_games/features/tracks/model/tracks_difficulties.dart';
import 'package:zibo_games/features/tracks/ui/tracks_menu_screen.dart';
import 'package:zibo_games/features/words/data/providers.dart';
import 'package:zibo_games/features/words/model/word_catalog.dart';
import 'package:zibo_games/features/words/ui/words_menu_screen.dart';
import 'package:zibo_games/features/words/ui/words_style.dart';

import '../../app_harness.dart';
import '../sudoku/puzzle_fixtures.dart';
import '../tracks/tracks_puzzle_fixtures.dart';
import '../words/word_bank_check.dart';

final WordCatalog _bank = readWordBank(Directory('assets/words/store'));

void main() {
  Future<void> openPuzzles(WidgetTester tester, {WordCatalog? words}) async {
    await pumpApp(
      tester,
      store: MemorySaveStore(initial: freshSave()),
      overrides: [
        puzzleSourceProvider.overrideWithValue(FakePuzzleSource()),
        tracksPuzzleSourceProvider.overrideWithValue(FakeTracksPuzzleSource()),
        if (words != null) wordCatalogProvider.overrideWithValue(words),
      ],
    );
    await tester.tap(find.text(puzzlesMenuTitle));
    await tester.pumpAndSettle();
  }

  testWidgets('it offers Sudoku and Tracks, each with a picture', (
    tester,
  ) async {
    await openPuzzles(tester);

    expect(find.text(sudokuMenuTitle), findsOneWidget);
    expect(find.text(tracksMenuTitle), findsOneWidget);
    expect(find.byIcon(puzzlesSudokuIcon), findsOneWidget);
    expect(find.byIcon(puzzlesTracksIcon), findsOneWidget);
    expect(find.byType(FilledButton), findsNWidgets(2));
  });

  testWidgets('Words joins them once a topic can be played', (tester) async {
    await openPuzzles(tester, words: _bank);

    expect(find.byType(FilledButton), findsNWidgets(3));
    expect(find.byIcon(puzzlesWordsIcon), findsOneWidget);

    await tester.tap(find.text(wordsMenuTitle));
    await tester.pumpAndSettle();
    expect(find.byType(WordsMenuScreen), findsOneWidget);
  });

  testWidgets('a topic too short to play brings no Words card', (tester) async {
    await openPuzzles(
      tester,
      words: WordCatalog(
        topics: [
          WordTopic(id: 'x', name: 'X', icon: 'pets', words: const ['cat']),
        ],
      ),
    );

    expect(find.text(wordsMenuTitle), findsNothing);
  });

  testWidgets('Sudoku opens the Sudoku menu', (tester) async {
    await openPuzzles(tester);

    await tester.tap(find.text(sudokuMenuTitle));
    await tester.pumpAndSettle();

    expect(find.byType(SudokuMenuScreen), findsOneWidget);
  });

  testWidgets('Tracks opens the Tracks menu', (tester) async {
    await openPuzzles(tester);

    await tester.tap(find.text(tracksMenuTitle));
    await tester.pumpAndSettle();

    expect(find.byType(TracksMenuScreen), findsOneWidget);
  });

  for (final entry in const {
    'portrait': Size(360, 640),
    'landscape': Size(640, 360),
  }.entries) {
    testWidgets('every card is visible in ${entry.key}', (tester) async {
      tester.view.physicalSize = entry.value;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await openPuzzles(tester, words: _bank);

      for (final label in const [
        sudokuMenuTitle,
        tracksMenuTitle,
        wordsMenuTitle,
      ]) {
        final rect = tester.getRect(find.text(label));
        expect(rect.isEmpty, isFalse);
        expect(
          Offset.zero & entry.value,
          predicate<Rect>((screen) => screen.overlaps(rect)),
          reason: '$label is on screen',
        );
      }
    });
  }
}
