// The word game's device test (`PLAN-phase-11-words.md` §6, PR 3): a topic
// chosen on the menu, one word found and one missed on the real keys, and the
// place and count read back out of a real file.
//
// **CI does not run it**, for the reason `sudoku_smoke_test.dart` gives, and
// `AGENTS.md` says how to run it by hand. What runs on every commit is
// `test/features/words/`, over an in-memory store. What is left here is what
// that has to fake:
//
// - The topics really come out of the installed app's asset bundle, through
//   `WordCatalogLoader` as `main.dart` calls it, and so does the list of real
//   words, whose size only a device's own bundle and clock can judge.
// - Every letter is tapped on keys laid out at the device's own size, pixel
//   ratio and text size.
// - `path_provider` really answers, and the place really goes through a file.
//
// The word order is seeded from the clock, so the words differ every run. The
// test works each one out from the place in `save.json`, as the screen does.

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
import 'package:zibo_games/features/puzzles/puzzles_menu_screen.dart';
import 'package:zibo_games/features/words/data/providers.dart';
import 'package:zibo_games/features/words/data/word_catalog_loader.dart';
import 'package:zibo_games/features/words/model/word_catalog.dart';
import 'package:zibo_games/features/words/model/word_picker.dart';
import 'package:zibo_games/features/words/model/word_session.dart';
import 'package:zibo_games/features/words/ui/words_style.dart';

/// The topic this test plays, at the length a new profile starts with.
const String smokeTopicId = 'animals';
const WordBand smokeBand = WordBand.short;

/// The directory this test's save lives in, inside the one the app would use.
///
/// Its own rather than the app's, so the test starts from a known save however
/// many times it has been run before. It does not make a run safe on a child's
/// tablet: `flutter test` uninstalls the app afterwards (`AGENTS.md`).
const String smokeSaveDirectory = 'integration_test_words_save';

/// How long a change is given to reach the disk.
const Duration writeTimeout = Duration(seconds: 10);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a word is found, another missed, and the place is saved', (
    tester,
  ) async {
    final directory = await _saveDirectory();
    final catalog = await WordCatalogLoader().load();
    await _launch(tester, FileSaveStore(directory), catalog);
    final topic = catalog.topics.where((t) => t.id == smokeTopicId).firstOrNull;
    expect(topic, isNotNull, reason: 'the topics loaded from the bundle');
    final words = topic!.wordsIn(smokeBand);

    await tester.tap(find.text(puzzlesMenuTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.text(wordsMenuTitle));
    await tester.pumpAndSettle();
    await _scrollToAndTap(tester, find.text(topic.name));

    // Written as the first word is shown, before anything is typed.
    final first = await _expectSaved(directory, (p) => true, what: 'the place');
    expect(first.next, 0);
    final found = wordAt(words, first);

    // Refused by the list read from the bundle, and no guess is used: the
    // letters are still there to erase.
    await _guess(tester, 'z' * found.length);
    expect(find.text(unknownWordMessage), findsOneWidget);
    for (var i = 0; i < found.length; i++) {
      await tester.tap(find.byKey(const ValueKey('wordKey-erase')));
      await tester.pump();
    }

    await _guess(tester, _realWord(found.length));
    expect(find.text(unknownWordMessage), findsNothing);
    await _guess(tester, found);
    expect(find.text(wordFoundMessage), findsOneWidget);

    // Read while the panel is up: the screen promises the word is written
    // before it appears, so that a force-quit there loses nothing.
    final second = await _expectSaved(
      directory,
      (p) => p.next == 1,
      what: 'the found word',
    );
    expect(second.found, 1);
    expect(second.seed, first.seed);

    await _scrollToAndTap(tester, find.text(nextWordLabel));
    final missed = wordAt(words, second);
    for (var i = 0; i < maxGuesses; i++) {
      await _guess(tester, _realWord(missed.length));
    }
    expect(find.text(wordWasMessage(missed)), findsOneWidget);
    final third = await _expectSaved(
      directory,
      (p) => p.next == 2,
      what: 'the missed word',
    );
    expect(third.found, 1, reason: 'a miss counts for nothing');

    await _scrollToAndTap(tester, find.text(backToWordsLabel));
    await tester.scrollUntilVisible(
      find.text(wordsFoundLabel(1)),
      100,
      scrollable: find.byType(Scrollable).first,
    );
  });
}

/// A word of [length] letters in the list and in no topic.
String _realWord(int length) => length == 3 ? 'the' : 'then';

/// Taps [word] in on the letter keys, which never scroll, and checks it.
Future<void> _guess(WidgetTester tester, String word) async {
  for (final letter in word.split('')) {
    await tester.tap(find.byKey(ValueKey('wordKey-$letter')));
    await tester.pump();
  }
  await tester.tap(find.text(checkLabel));
  await tester.pumpAndSettle();
}

/// Where this run's save goes: a directory of its own inside the one
/// `path_provider` resolves, emptied first so the app starts from a fresh save.
///
/// On the host with `-d flutter-tester` nothing resolves and it is a temp
/// directory: one fixed path, so two runs at once overwrite each other's save.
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
  WordCatalog catalog,
) async {
  final loaded = await store.load();
  final container = ProviderContainer(
    overrides: [
      saveStoreProvider.overrideWithValue(store),
      initialSaveProvider.overrideWithValue(loaded),
      wordCatalogProvider.overrideWithValue(catalog),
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

Future<void> _scrollToAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Waits until the topic's place in `save.json` satisfies [test], and returns
/// it. A poll rather than a read, because the write is debounced.
Future<WordTopicProgress> _expectSaved(
  Directory directory,
  bool Function(WordTopicProgress) test, {
  required String what,
}) async {
  final deadline = DateTime.now().add(writeTimeout);

  var place = _savedPlace(directory);
  while (place == null || !test(place)) {
    if (DateTime.now().isAfter(deadline)) {
      fail(
        '$what was not in save.json after ${writeTimeout.inSeconds}s; it holds '
        '${place == null ? 'nothing' : 'next ${place.next}, found ${place.found}'}',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    place = _savedPlace(directory);
  }
  return place;
}

/// The topic's place as `save.json` holds it. Read directly rather than
/// through a [FileSaveStore], which deletes a temp file as it loads, and here
/// that file may be a write still running.
WordTopicProgress? _savedPlace(Directory directory) {
  final file = File('${directory.path}/$saveFileName');
  if (!file.existsSync()) return null;
  return decodeSave(
    file.readAsStringSync(),
  ).activeProfile.words.topics[WordsProgress.topicKey(smokeTopicId, smokeBand)];
}
