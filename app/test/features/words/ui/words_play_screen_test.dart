// Guessing a word on screen (`PLAN-phase-11-words.md` §4.3-§4.5).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zibo_games/core/audio/motif.dart';
import 'package:zibo_games/core/storage/save_data.dart';
import 'package:zibo_games/core/ui/big_button.dart';
import 'package:zibo_games/core/ui/confetti.dart';
import 'package:zibo_games/features/words/model/word_catalog.dart';
import 'package:zibo_games/features/words/model/word_marks.dart';
import 'package:zibo_games/features/words/model/word_session.dart';
import 'package:zibo_games/features/words/ui/word_board.dart';
import 'package:zibo_games/features/words/ui/words_menu_screen.dart';
import 'package:zibo_games/features/words/ui/words_play_screen.dart';
import 'package:zibo_games/features/words/ui/words_style.dart';
import 'package:zibo_games/routes.dart';

import '../../../core/audio/recording_audio.dart';
import 'words_harness.dart';

const _animals = WordsPlayArgs.topic(WordBand.medium, 'animals');

WordSession _session(WidgetTester tester) =>
    tester.widget<WordBoard>(find.byType(WordBoard)).session;

String _rowLabel(WidgetTester tester, int row) =>
    tester.getSemantics(find.byKey(ValueKey('wordRow$row'))).label;

void main() {
  testWidgets('a word is played to You found it!', (tester) async {
    final container = await openWords(
      tester,
      route: AppRoutes.wordsPlay,
      args: _animals,
    );
    final target = targetOf(container, 'animals', WordBand.medium);

    await guess(tester, wrongFor(target));
    expect(find.text(wordFoundMessage), findsNothing);
    await typeWord(tester, target);
    await tester.tap(find.text(checkLabel));
    await tester.pump();

    expect(find.text(wordFoundMessage), findsOneWidget);
    expect(find.byType(Confetti), findsOneWidget);
    expect(find.byType(WordBoard), findsOneWidget, reason: 'it stays in view');
    final place = wordsOf(container).topics['animals:medium']!;
    expect(place.found, 1);
    expect(place.next, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('six wrong guesses end at The word was', (tester) async {
    final container = await openWords(
      tester,
      route: AppRoutes.wordsPlay,
      args: _animals,
    );
    final target = targetOf(container, 'animals', WordBand.medium);

    for (var i = 0; i < maxGuesses; i++) {
      expect(find.text(wordWasMessage(target)), findsNothing);
      await guess(tester, wrongFor(target));
    }

    expect(find.text(wordWasMessage(target)), findsOneWidget);
    expect(find.byType(Confetti), findsNothing);
    final place = wordsOf(container).topics['animals:medium']!;
    expect(place.found, 0);
    expect(place.next, 1, reason: 'the word is used up all the same');
  });

  testWidgets('Next word starts the next, and Back to Words leaves', (
    tester,
  ) async {
    final container = await openWords(tester);
    await tester.tap(find.text('Animals'));
    await tester.pumpAndSettle();
    final first = targetOf(container, 'animals', WordBand.short);
    await guess(tester, first);

    await tester.tap(find.text(nextWordLabel));
    await tester.pumpAndSettle();
    final second = targetOf(container, 'animals', WordBand.short);
    expect(second, isNot(first));
    expect(_session(tester).target, second);
    expect(_session(tester).guesses, isEmpty);

    await guess(tester, second);
    await tester.tap(find.text(backToWordsLabel));
    await tester.pumpAndSettle();
    expect(find.byType(WordsMenuScreen), findsOneWidget);
    expect(find.text('Found 2'), findsOneWidget);
  });

  testWidgets('leaving part-way keeps the word for next time', (tester) async {
    final container = await openWords(tester);
    await tester.tap(find.text('Animals'));
    await tester.pumpAndSettle();
    final target = _session(tester).target;
    await guess(tester, wrongFor(target));

    // Nothing is lost, so nothing is asked.
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(WordsMenuScreen), findsOneWidget);
    expect(wordsOf(container).topics['animals:short']!.next, 0);

    await tester.tap(find.text('Animals'));
    await tester.pumpAndSettle();
    expect(_session(tester).target, target);
    expect(_session(tester).guesses, isEmpty);
  });

  group('a surprise word', () {
    // Which topic the picker chose, from the only place that was written.
    WordTopic topicPlayed(WordsProgress words) => wordBank.topics.firstWhere(
      (t) => words.topics.keys.single == '${t.id}:short',
    );

    testWidgets('names its topic throughout with the hint on', (tester) async {
      final container = await openWords(
        tester,
        route: AppRoutes.wordsPlay,
        args: const WordsPlayArgs.surprise(WordBand.short),
      );
      final topic = topicPlayed(wordsOf(container));

      expect(find.text(topic.name), findsOneWidget);
      expect(find.text(surpriseWordLabel), findsNothing);
      await guess(tester, targetOf(container, topic.id, WordBand.short));
      expect(find.text(topic.name), findsOneWidget);
      expect(find.text(wordTopicRevealLabel(topic.name)), findsNothing);
    });

    testWidgets('hides it until the end with the hint off', (tester) async {
      final handle = tester.ensureSemantics();
      final container = await openWords(
        tester,
        route: AppRoutes.wordsPlay,
        args: const WordsPlayArgs.surprise(WordBand.short),
        words: const WordsProgress(surpriseHint: false),
      );
      final topic = topicPlayed(wordsOf(container));
      final named = RegExp(RegExp.escape(topic.name), caseSensitive: false);

      expect(find.text(surpriseWordLabel), findsOneWidget);
      expect(find.textContaining(named), findsNothing);
      expect(find.bySemanticsLabel(named), findsNothing);
      expect(find.byIcon(wordTopicIcon(topic.icon)), findsNothing);

      await guess(tester, targetOf(container, topic.id, WordBand.short));
      expect(find.text(wordTopicRevealLabel(topic.name)), findsOneWidget);
      handle.dispose();
    });

    testWidgets('is followed by one from another topic', (tester) async {
      final container = await openWords(
        tester,
        route: AppRoutes.wordsPlay,
        args: const WordsPlayArgs.surprise(WordBand.short),
      );
      final first = topicPlayed(wordsOf(container));
      await guess(tester, _session(tester).target);

      await tester.tap(find.text(nextWordLabel));
      await tester.pumpAndSettle();

      expect(find.text(first.name), findsNothing);
      expect(wordsOf(container).topics, hasLength(2));
      // The new place is still in the repository's debounce.
      await tester.pump(const Duration(seconds: 1));
    });
  });

  testWidgets('a mark has a badge and is spoken, on the row and the key', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await openWords(tester, route: AppRoutes.wordsPlay, args: _animals);
    final target = _session(tester).target;
    // The first letter in place, then the second one place late, then filler.
    final row = '${target[0]}z${target[1]}zz';
    expect(target[1] == target[2] || target[0] == target[1], isFalse);

    expect(_rowLabel(tester, 0), 'Guess 1: empty, empty, empty, empty, empty');
    await typeWord(tester, row);
    await tester.tap(find.text(checkLabel));
    await tester.pumpAndSettle();

    final right = '${target[0].toUpperCase()}, right place';
    final wrong = '${target[1].toUpperCase()}, wrong place';
    const absent = 'Z, not in the word';
    expect(
      _rowLabel(tester, 0),
      'Guess 1: $right. $absent. $wrong. $absent. $absent',
    );
    for (final (letter, label) in [
      (target[0], right),
      (target[1], wrong),
      ('z', absent),
    ]) {
      expect(
        tester.getSemantics(find.byKey(ValueKey('wordKey-$letter'))),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
    }
    // One on the board and one on the key.
    expect(find.byIcon(markBadge(LetterMark.elsewhere)!), findsNWidgets(2));
    // And the one on *Check*.
    expect(find.byIcon(markBadge(LetterMark.correct)!), findsNWidgets(3));

    // A letter that is not in the word can still be tried again.
    await typeWord(tester, 'z');
    expect(_session(tester).entry, 'z');
    handle.dispose();
  });

  testWidgets('Check waits for a full row, and Erase takes a letter back', (
    tester,
  ) async {
    await openWords(tester, route: AppRoutes.wordsPlay, args: _animals);
    VoidCallback? check() =>
        tester.widget<BigButton>(find.byType(BigButton)).onPressed;

    await typeWord(tester, 'abcd');
    expect(check(), isNull);
    await typeWord(tester, 'e');
    expect(check(), isNotNull);
    await tester.tap(find.byKey(const ValueKey('wordKey-erase')));
    await tester.pump();
    expect(_session(tester).entry, 'abcd');
    expect(check(), isNull);
  });

  testWidgets('sounds: letters, erasing, new right places and the word', (
    tester,
  ) async {
    final audio = RecordingAudio();
    await openWords(
      tester,
      route: AppRoutes.wordsPlay,
      args: _animals,
      audio: audio,
    );
    final target = _session(tester).target;
    final oneRight = '${target[0]}zzzz';

    List<Motif> heard() {
      final motifs = [...audio.played]
        ..removeWhere((m) => m == Motif.sudokuPlace);
      audio.played.clear();
      return motifs;
    }

    await typeWord(tester, 'ab');
    expect(audio.played, [Motif.sudokuPlace, Motif.sudokuPlace]);
    await tester.tap(find.byKey(const ValueKey('wordKey-erase')));
    await tester.tap(find.byKey(const ValueKey('wordKey-erase')));
    // Nothing left to erase, so nothing to hear.
    await tester.tap(find.byKey(const ValueKey('wordKey-erase')));
    expect(heard(), [Motif.sudokuErase, Motif.sudokuErase]);

    await guess(tester, oneRight);
    expect(heard(), [Motif.sudokuCorrect]);
    await guess(tester, oneRight);
    expect(heard(), isEmpty, reason: 'the same place again is not news');
    await guess(tester, wrongFor(target));
    expect(heard(), isEmpty, reason: 'a wrong guess is silent');
    await guess(tester, target);
    expect(heard(), [Motif.sudokuComplete]);
  });

  testWidgets('with tap sounds off, only how a guess went is heard', (
    tester,
  ) async {
    final audio = RecordingAudio()
      ..applySettings(const AppSettings(tapSounds: false));
    await openWords(
      tester,
      route: AppRoutes.wordsPlay,
      args: _animals,
      audio: audio,
    );
    final target = _session(tester).target;

    await typeWord(tester, 'ab');
    await tester.tap(find.byKey(const ValueKey('wordKey-erase')));
    await tester.tap(find.byKey(const ValueKey('wordKey-erase')));
    expect(audio.played, isEmpty);

    await guess(tester, '${target[0]}zzzz');
    await guess(tester, target);
    expect(audio.played, [Motif.sudokuCorrect, Motif.sudokuComplete]);
  });

  testWidgets('a whole word can be played from the keyboard', (tester) async {
    await openWords(tester, route: AppRoutes.wordsPlay, args: _animals);
    final target = _session(tester).target;

    Future<void> press(String letters) async {
      for (final letter in letters.split('')) {
        await tester.sendKeyEvent(LogicalKeyboardKey(letter.codeUnitAt(0)));
      }
    }

    await press('zzzz');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(_session(tester).guesses, isEmpty, reason: 'the row is not full');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(_session(tester).entry, 'zzz');
    await press('zz');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(_session(tester).guesses, hasLength(1));

    await press(target);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text(wordFoundMessage), findsOneWidget);
  });

  testWidgets('typing still works after a button that had the focus is gone', (
    tester,
  ) async {
    await openWords(tester, route: AppRoutes.wordsPlay, args: _animals);
    await typeWord(tester, 'zzzzz');
    Focus.of(tester.element(find.text(checkLabel))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_session(tester).guesses, hasLength(1));

    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    expect(_session(tester).entry, 'b');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);

    await guess(tester, _session(tester).target);
    Focus.of(tester.element(find.text(nextWordLabel))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_session(tester).guesses, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    expect(_session(tester).entry, 'c');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a turn of the tablet keeps the rows already guessed', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 960);
    addTearDown(tester.view.reset);
    await openWords(tester, route: AppRoutes.wordsPlay, args: _animals);
    await guess(tester, 'zzzzz');
    await typeWord(tester, 'ab');

    tester.view.physicalSize = const Size(960, 600);
    await tester.pumpAndSettle();

    expect(_session(tester).guesses, hasLength(1));
    expect(_session(tester).entry, 'ab');
  });

  group('a row that is not a word', () {
    testWidgets('is refused, keeps its letters and uses no guess', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final container = await openWords(
        tester,
        route: AppRoutes.wordsPlay,
        args: _animals,
        wordList: {'house'},
      );

      await guess(tester, 'zzzzz');

      expect(find.text(unknownWordMessage), findsOneWidget);
      expect(
        tester.getSemantics(find.text(unknownWordMessage)),
        isSemantics(isLiveRegion: true, label: unknownWordMessage),
      );
      expect(find.text(checkLabel).hitTestable(), findsNothing);
      expect(_session(tester).entry, 'zzzzz');
      expect(_session(tester).guesses, isEmpty);

      // Asking again says the same.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(_session(tester).guesses, isEmpty);

      // All six guesses are still there.
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.byKey(const ValueKey('wordKey-erase')));
        await tester.pump();
        expect(find.text(unknownWordMessage), findsNothing);
      }
      for (var i = 0; i < maxGuesses; i++) {
        expect(_session(tester).isOver, isFalse);
        await guess(tester, 'house');
      }
      expect(_session(tester).guesses, hasLength(maxGuesses));
      expect(wordsOf(container).topics['animals:medium']!.next, 1);
      handle.dispose();
    });

    testWidgets('is never the hidden word, listed or not', (tester) async {
      final container = await openWords(
        tester,
        route: AppRoutes.wordsPlay,
        args: _animals,
        wordList: {'house'},
      );

      await guess(tester, targetOf(container, 'animals', WordBand.medium));

      expect(find.text(wordFoundMessage), findsOneWidget);
    });

    testWidgets('is accepted when there is no list', (tester) async {
      await openWords(tester, route: AppRoutes.wordsPlay, args: _animals);

      await guess(tester, 'zzzzz');

      expect(_session(tester).guesses, hasLength(1));
    });
  });

  testWidgets('a topic that is no longer offered gets a gentle line', (
    tester,
  ) async {
    await openWords(
      tester,
      route: AppRoutes.wordsPlay,
      args: const WordsPlayArgs.topic(WordBand.short, 'gone'),
    );

    expect(find.text(noTopicsMessage), findsOneWidget);
    await tester.tap(find.text(backToWordsLabel));
    await tester.pumpAndSettle();
    expect(find.byType(WordsPlayScreen), findsNothing);
  });
}
