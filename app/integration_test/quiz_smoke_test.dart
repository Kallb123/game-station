// The quiz's device test (`PLAN-phase-10-quiz.md` §6, PR 13): a title ticked on
// the shelf, a whole *Quiz me* round played from the real question bank, and
// its score read back out of a real file.
//
// **CI does not run it**, for the reason `sudoku_smoke_test.dart` gives: there
// is no emulator in the workflow, an emulator job is `PLAN.md` §9's open
// question, and `AGENTS.md` says how to run this by hand. What runs on every
// commit is `test/features/quiz/`, which carries the same criteria over a
// fixture catalog and an in-memory store — so what is left here is exactly what
// those have to fake:
//
// - The bank really comes out of the installed app's asset bundle, through
//   `QuizCatalogLoader` as `main.dart` calls it. On Android what is in that
//   bundle depends on the flavour (§4.9), so the title played is a store one,
//   which both flavours carry.
// - Every answer is brought on screen and tapped at the device's own size,
//   pixel ratio and text size, over questions nobody chose for their length.
// - `path_provider` really answers, and the tick and the score really go
//   through a file: the directory the platform hands back, a temp file, an
//   `fsync` and a rename.
//
// The round's seed is the clock, so its questions differ every run. The test
// therefore looks each one up in the bank by the text on screen, and takes the
// right answer from there rather than from the round's own `answerIndex`.
//
// `flutter test` builds in debug, where the loader keeps questions nobody has
// checked yet. This says nothing about which titles a release build offers:
// that is `store_bank_test.dart`'s.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:zibo_games/app.dart';
import 'package:zibo_games/core/storage/providers.dart';
import 'package:zibo_games/core/storage/save_codec.dart';
import 'package:zibo_games/core/storage/save_data.dart';
import 'package:zibo_games/core/storage/save_store.dart';
import 'package:zibo_games/features/arcade/arcade_menu_screen.dart';
import 'package:zibo_games/features/quiz/data/providers.dart';
import 'package:zibo_games/features/quiz/data/quiz_catalog_loader.dart';
import 'package:zibo_games/features/quiz/model/quiz_catalog.dart';
import 'package:zibo_games/features/quiz/model/quiz_round.dart';
import 'package:zibo_games/features/quiz/ui/quiz_style.dart';

/// The title this test ticks. A store title, so every build carries it, and in
/// the shelf's first collection, so it is on the page a child lands on.
const String smokeTitleId = 'beatrix-potter.peter-rabbit';

/// The score the round is played to: one question is got wrong first, so that
/// a save holding a full score, or a count of questions solved, fails.
const int smokeScore = quizRoundLength - 1;

/// The directory this test's save lives in, inside the one the app would use.
///
/// Its own rather than the app's, so the test starts from a known save however
/// many times it has been run before. It does not make a run safe on a child's
/// tablet: `flutter test` uninstalls the app afterwards (`AGENTS.md`).
const String smokeSaveDirectory = 'integration_test_quiz_save';

/// How long the round-end card is given to appear.
const Duration cardTimeout = Duration(seconds: 15);

/// How long a change is given to reach the disk.
const Duration writeTimeout = Duration(seconds: 10);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a ticked title is played through and the score is saved', (
    tester,
  ) async {
    final directory = await _saveDirectory();
    final catalog = await QuizCatalogLoader().load();
    await _launch(tester, FileSaveStore(directory), catalog);

    final title = catalog.titleById(smokeTitleId);
    expect(title, isNotNull, reason: 'the bank loaded from the asset bundle');

    await tester.tap(find.text('Arcade'));
    await tester.pumpAndSettle();
    await _scrollToAndTap(tester, find.text(playQuizLabel));

    await _tickOnShelf(tester, title!);
    final ticked = await _expectSaved(
      directory,
      (quiz) => quiz.known.isNotEmpty,
      what: 'the tick',
    );
    expect(ticked.known, {smokeTitleId});
    expect(
      ticked.mixed.rounds,
      0,
      reason: 'the run starts with nothing played',
    );

    await _scrollToAndTap(tester, find.text(quizMeLabel));
    await _playRound(tester, title);

    // Read while the card is still up, with nothing left or backgrounded: the
    // screen promises the round is written before the card appears
    // (`quiz_play_screen.dart`), so that a force-quit there loses nothing.
    final saved = await _expectSaved(
      directory,
      (quiz) => quiz.mixed.rounds > 0,
      what: 'the finished round',
    );
    expect(saved.mixed.rounds, 1);
    expect(saved.mixed.best, smokeScore);
    expect(saved.known, {smokeTitleId}, reason: 'the round kept the tick');
    expect(saved.titles.keys, [
      smokeTitleId,
    ], reason: 'only the ticked title was asked about');
    expect(
      saved.titles[smokeTitleId]!.next,
      quizRoundLength,
      reason: 'the next round starts after the questions this one asked',
    );

    // And the same score where the child next sees it.
    await _scrollToAndTap(tester, find.text(backToQuizLabel));
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(quizBestLabel(smokeScore)),
      100,
      scrollable: find.byType(Scrollable).first,
    );
  });
}

/// Where this run's save goes: a directory of its own inside the one
/// `path_provider` resolves, emptied first so the app starts from a fresh save.
///
/// Resolving it is itself part of the test — a plugin call is one of the things
/// only a device can answer. On the host with `-d flutter-tester` it is the
/// desktop's own directory or, where none resolves, a temp one: either way one
/// fixed path, so two runs on one machine at once overwrite each other's save.
Future<Directory> _saveDirectory() async {
  Directory parent;
  try {
    parent = await getApplicationSupportDirectory();
  } on Exception {
    parent = Directory.systemTemp;
  }

  final directory = Directory('${parent.path}/$smokeSaveDirectory');
  if (directory.existsSync()) directory.deleteSync(recursive: true);
  await directory.create(recursive: true);
  addTearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
  return directory;
}

/// Starts the app over [store] and [catalog], the way `main.dart` starts it.
Future<void> _launch(
  WidgetTester tester,
  SaveStore store,
  QuizCatalog catalog,
) async {
  final loaded = await store.load();
  final container = ProviderContainer(
    overrides: [
      saveStoreProvider.overrideWithValue(store),
      initialSaveProvider.overrideWithValue(loaded),
      quizCatalogProvider.overrideWithValue(catalog),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const ZiboGamesApp(),
    ),
  );
  await tester.pumpAndSettle();
}

/// From the Quiz menu to the shelf, a tick on [title], and back.
Future<void> _tickOnShelf(WidgetTester tester, QuizTitle title) async {
  await _scrollToAndTap(tester, find.text(myShelfLabel));

  // The shelf builds its rows lazily, so a tile below the fold does not exist
  // until it is scrolled to.
  await tester.scrollUntilVisible(
    find.text(title.name),
    100,
    scrollable: find.byType(Scrollable).first,
  );
  await _scrollToAndTap(tester, find.text(title.name));
  expect(find.byIcon(Icons.check_box), findsOneWidget);

  await tester.tap(find.byTooltip('Back'));
  await tester.pumpAndSettle();
}

/// Plays every question of a round drawn from [title] and leaves the round-end
/// card showing [smokeScore].
///
/// The first question gets a wrong try before its right one; the rest are
/// right first time.
Future<void> _playRound(WidgetTester tester, QuizTitle title) async {
  final asked = <String>{};
  for (var i = 0; i < quizRoundLength; i++) {
    expect(find.text('${i + 1} / $quizRoundLength'), findsOneWidget);

    final question = _shownQuestion(tester, title);
    expect(asked.add(question.id), isTrue, reason: 'no question repeats');

    if (i == 0) {
      // Two of the three wrong answers are on show; either will do.
      final wrong = question.wrong.firstWhere(
        (w) => find.text(w).evaluate().isNotEmpty,
      );
      await _scrollToAndTap(tester, find.text(wrong));
      expect(find.text(notThisOneNote), findsOneWidget);
    }
    await _scrollToAndTap(tester, find.text(question.a));

    final last = i == quizRoundLength - 1;
    final onward = find.text(last ? finishLabel : nextLabel);
    await tester.ensureVisible(onward);
    await tester.pumpAndSettle();
    await tester.tap(onward);
    // Not settled after the last: the card arrives with confetti, and what
    // follows waits for the card rather than for the confetti to land.
    if (!last) await tester.pumpAndSettle();
  }

  await _pumpUntil(
    tester,
    find.text(quizScoreLabel(smokeScore)),
    timeout: cardTimeout,
    what: 'the round-end card with ${quizScoreLabel(smokeScore)}',
  );
}

/// The question on screen, found in [title] by its text.
///
/// A question from any other title fails here, which is the promise that a
/// mixed round asks only about what was ticked
/// (`PLAN-phase-10-quiz.md` §1).
QuizQuestion _shownQuestion(WidgetTester tester, QuizTitle title) {
  final shown = [
    for (final question in title.questions)
      if (find.text(question.q).evaluate().isNotEmpty) question,
  ];
  expect(shown, hasLength(1), reason: 'one question of ${title.id} is shown');
  return shown.single;
}

/// Taps [finder] after scrolling it on screen: on a short window, or at a large
/// text size, any of these can start below the fold.
Future<void> _scrollToAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Waits until the quiz block in `save.json` satisfies [test], and returns it.
///
/// A poll rather than a read, because the write is debounced and then queued
/// behind whatever was already in flight (`progress_repository.dart`).
Future<QuizProgress> _expectSaved(
  Directory directory,
  bool Function(QuizProgress) test, {
  required String what,
}) async {
  final deadline = DateTime.now().add(writeTimeout);

  var quiz = _savedQuiz(directory);
  while (quiz == null || !test(quiz)) {
    if (DateTime.now().isAfter(deadline)) {
      fail(
        '$what was not in save.json after ${writeTimeout.inSeconds}s; it holds '
        '${quiz == null ? 'nothing' : 'ticks ${quiz.known.toList()} and ${quiz.mixed.rounds} mixed rounds'}',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    quiz = _savedQuiz(directory);
  }
  return quiz;
}

/// The active profile's quiz block as `save.json` holds it, or null while there
/// is no file.
///
/// Read directly rather than through a [FileSaveStore], which deletes a leftover
/// `save.json.tmp` as it loads — harmless at launch, and a file deleted out from
/// under a write that is still running here.
QuizProgress? _savedQuiz(Directory directory) {
  final file = File('${directory.path}/$saveFileName');
  if (!file.existsSync()) return null;

  // Whole or absent, never half: the store writes a temp file and renames it
  // over this one (`save_store.dart`).
  return decodeSave(file.readAsStringSync()).activeProfile.quiz;
}

/// Pumps until [finder] matches something, or fails saying what never arrived.
Future<void> _pumpUntil(
  WidgetTester tester,
  Finder finder, {
  required Duration timeout,
  required String what,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) {
      fail('$what did not appear within ${timeout.inSeconds}s');
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
}
