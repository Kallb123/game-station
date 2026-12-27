// Shared setup for the word game's screen tests.
//
// Not a `_test.dart` file, so `flutter test` does not try to run it.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zibo_games/core/audio/app_audio.dart';
import 'package:zibo_games/core/clock.dart';
import 'package:zibo_games/core/haptics.dart';
import 'package:zibo_games/core/storage/providers.dart';
import 'package:zibo_games/core/storage/save_data.dart';
import 'package:zibo_games/core/storage/save_store.dart';
import 'package:zibo_games/features/words/data/providers.dart';
import 'package:zibo_games/features/words/model/word_catalog.dart';
import 'package:zibo_games/features/words/model/word_picker.dart';
import 'package:zibo_games/features/words/ui/words_play_screen.dart';
import 'package:zibo_games/features/words/ui/words_style.dart';
import 'package:zibo_games/routes.dart';

import '../../../app_harness.dart';
import '../word_bank_check.dart';

/// The shipped topics.
final WordCatalog wordBank = readWordBank(Directory('assets/words/store'));

/// Starts the app and pushes [route].
///
/// Every row is a legal guess unless [wordList] is given, so that most tests
/// can guess `zzzzz` and know what it earns.
Future<ProviderContainer> openWords(
  WidgetTester tester, {
  String route = AppRoutes.words,
  WordsPlayArgs? args,
  WordCatalog? catalog,
  WordsProgress words = const WordsProgress(),
  Set<String>? wordList,
  AppAudio audio = const SilentAudio(),
  AppHaptics haptics = const SilentHaptics(),
}) async {
  final save = freshSave();
  final container = await pumpApp(
    tester,
    store: MemorySaveStore(
      initial: save.copyWith(
        profiles: [
          for (final p in save.profiles)
            p.id == save.activeProfileId ? p.copyWith(words: words) : p,
        ],
      ),
    ),
    audio: audio,
    haptics: haptics,
    overrides: [
      nowProvider.overrideWithValue(testClock),
      wordCatalogProvider.overrideWithValue(catalog ?? wordBank),
      wordListProvider.overrideWith((ref) => wordList),
    ],
  );
  unawaited(
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushNamed(route, arguments: args),
  );
  await tester.pumpAndSettle();
  return container;
}

WordsProgress wordsOf(ProviderContainer container) =>
    container.read(progressRepositoryProvider).activeProfile.words;

/// The word [topicId] has the child guessing, worked out from the saved place
/// as the screen does.
String targetOf(ProviderContainer container, String topicId, WordBand band) {
  final topic = wordBank.topics.firstWhere((t) => t.id == topicId);
  return wordAt(
    topic.wordsIn(band),
    wordsOf(container).topics[WordsProgress.topicKey(topicId, band)]!,
  );
}

/// Taps [word] in on the letter keys.
Future<void> typeWord(WidgetTester tester, String word) async {
  for (final letter in word.split('')) {
    await tester.tap(find.byKey(ValueKey('wordKey-$letter')));
    await tester.pump();
  }
}

/// Taps [word] in and checks it. Settles: confetti ends on its own.
Future<void> guess(WidgetTester tester, String word) async {
  await typeWord(tester, word);
  await tester.tap(find.text(checkLabel));
  await tester.pumpAndSettle();
}

/// A row that cannot be the word: no word in the bank is one letter repeated.
String wrongFor(String target) => 'z' * target.length;
