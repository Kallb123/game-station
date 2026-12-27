import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/audio/providers.dart';
import 'core/storage/providers.dart';
import 'core/storage/save_data.dart';
import 'core/ui/theme.dart';
import 'features/arcade/arcade_menu_screen.dart';
import 'features/arcade/invaders/invaders_screen.dart';
import 'features/arcade/snake/snake_screen.dart';
import 'features/draw/ui/draw_gallery_screen.dart';
import 'features/draw/ui/draw_sheet_screen.dart';
import 'features/home/home_screen.dart';
import 'features/profiles/profile_screen.dart';
import 'features/puzzles/puzzles_menu_screen.dart';
import 'features/quiz/ui/quiz_maths_screen.dart';
import 'features/quiz/ui/quiz_menu_screen.dart';
import 'features/quiz/ui/quiz_pick_screen.dart';
import 'features/quiz/ui/quiz_play_screen.dart';
import 'features/quiz/ui/quiz_shelf_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/sudoku/ui/sudoku_menu_screen.dart';
import 'features/sudoku/ui/sudoku_play_screen.dart';
import 'features/tracks/ui/tracks_menu_screen.dart';
import 'features/tracks/ui/tracks_play_screen.dart';
import 'features/transfer/ui/transfer_screen.dart';
import 'features/words/ui/words_menu_screen.dart';
import 'features/words/ui/words_play_screen.dart';
import 'routes.dart';

/// The application root.
///
/// A `Navigator` with an `onGenerateRoute` table rather than `go_router`
/// (PLAN-phase-1.md §3): the value of a routing package is deep linking and
/// browser URL sync, and an offline app with five screens gets neither.
///
/// It is stateful only to hold the [AppLifecycleListener] that flushes pending
/// writes when the app goes away. Without it, the last 500 ms of changes — the
/// debounce window in `progress_repository.dart` — die with the process.
class ZiboGamesApp extends ConsumerStatefulWidget {
  const ZiboGamesApp({super.key});

  @override
  ConsumerState<ZiboGamesApp> createState() => _ZiboGamesAppState();
}

class _ZiboGamesAppState extends ConsumerState<ZiboGamesApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      // `paused` is the last callback Android and iOS guarantee before a
      // process can be killed, and `detached` covers the desktop window closing
      // without an exit request. Audio stops with the same two: the one-shots
      // are all under a second, so what this really silences is a UFO warble
      // still going when a parent takes a phone call (`PLAN-phase-5.md` §4.2).
      onPause: _flushAndSilence,
      onDetach: _flushAndSilence,
      onExitRequested: _flushThenExit,
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);

    return MaterialApp(
      title: 'Zibo Games',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.day(),
      darkTheme: AppTheme.night(),
      themeMode: switch (settings.theme) {
        ThemeChoice.day => ThemeMode.light,
        ThemeChoice.night => ThemeMode.dark,
        ThemeChoice.system => ThemeMode.system,
      },
      initialRoute: AppRoutes.home,
      onGenerateRoute: _generateRoute,
      builder: (context, child) =>
          _ReducedMotion(stored: settings.reduceMotion, child: child!),
    );
  }

  /// Fire and forget: the platform is not waiting for us here, and a write that
  /// fails is recorded on the repository rather than thrown
  /// (`progress_repository.dart`).
  void _flushAndSilence() {
    unawaited(ref.read(progressRepositoryProvider).flush());
    ref.read(appAudioProvider).stopAll();
  }

  /// Desktop asks before it closes, so here the write can actually be waited
  /// for. [ProgressRepository.flush] never throws, so the answer is always
  /// "yes, exit" — refusing to close an app a parent is trying to shut down
  /// because a save failed would be worse than losing the save.
  Future<AppExitResponse> _flushThenExit() async {
    await ref.read(progressRepositoryProvider).flush();
    return AppExitResponse.exit;
  }
}

/// Adds the app's own reduced-motion setting to the device's.
///
/// PLAN-phase-1.md §4.1 asks for the **or** of the stored setting and
/// `MediaQuery.disableAnimations`. That or lives in what the widgets below read
/// rather than in a branch here, because only one of the two halves needs
/// anything doing:
///
/// - The device's half is already in the ambient `MediaQuery`, and Flutter
///   already acts on it: an `AnimationController` cuts its duration to a
///   twentieth when the platform asks for less motion. A child whose tablet is
///   set that way needs nothing from this app's switch.
/// - The stored half is what this adds, into the same `MediaQuery` flag — so a
///   phase-4 animation asks `MediaQuery.disableAnimationsOf(context)` once and
///   has the whole answer, instead of reading a setting and a platform flag and
///   remembering to or them.
///
/// It also takes the only animation phase 1 has — the slide from one screen to
/// the next — off the table, so the setting does something on the day it ships
/// rather than in phase 4.
class _ReducedMotion extends StatelessWidget {
  const _ReducedMotion({required this.stored, required this.child});

  /// The stored half of the decision, from the settings.
  final bool stored;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!stored) return child;

    return MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: Theme(
        data: Theme.of(
          context,
        ).copyWith(pageTransitionsTheme: _instantTransitions),
        child: child,
      ),
    );
  }
}

/// Screens that change without moving, on every platform.
///
/// Every target rather than the current one: the map is a fallback table, and a
/// platform missing from it keeps its sliding transition, which is the bug this
/// exists to prevent.
final PageTransitionsTheme _instantTransitions = PageTransitionsTheme(
  builders: <TargetPlatform, PageTransitionsBuilder>{
    for (final platform in TargetPlatform.values)
      platform: const _NoPageTransition(),
  },
);

/// A page transition that does not transition.
class _NoPageTransition extends PageTransitionsBuilder {
  const _NoPageTransition();

  @override
  Widget buildTransitions<T>(
    PageRoute<T>? route,
    BuildContext? context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

/// Builds the route for [settings], falling back to home for a name no screen
/// is registered under.
///
/// The assert is the real handling: an unknown name, or arguments of the wrong
/// shape, can only come from a typo in this repository, because nothing outside
/// the app can name a route. It fails loudly in debug and in tests, and in
/// release it puts the child on the home screen instead of on a grey error
/// page.
Route<void> _generateRoute(RouteSettings settings) {
  final screen = _screenFor(settings);
  assert(
    screen != null,
    'no screen is registered for route ${settings.name} with arguments '
    '${settings.arguments}',
  );

  return MaterialPageRoute<void>(
    builder: screen ?? (context) => const HomeScreen(),
    settings: settings,
  );
}

/// The screen behind each route, or null for one no screen answers to.
///
/// Takes the whole [RouteSettings] rather than the name alone because
/// [AppRoutes.sudokuPlay] and [AppRoutes.tracksPlay] carry which puzzle to
/// play.
WidgetBuilder? _screenFor(RouteSettings settings) => switch (settings.name) {
  AppRoutes.home => (context) => const HomeScreen(),
  AppRoutes.profiles => (context) => const ProfileScreen(),
  AppRoutes.settings => (context) => const SettingsScreen(),
  AppRoutes.puzzles => (context) => const PuzzlesMenuScreen(),
  AppRoutes.sudoku => (context) => const SudokuMenuScreen(),
  AppRoutes.sudokuPlay => _playScreen(settings.arguments),
  AppRoutes.tracks => (context) => const TracksMenuScreen(),
  AppRoutes.tracksPlay => _tracksPlayScreen(settings.arguments),
  AppRoutes.words => (context) => const WordsMenuScreen(),
  AppRoutes.wordsPlay => _wordsPlayScreen(settings.arguments),
  AppRoutes.arcade => (context) => const ArcadeMenuScreen(),
  AppRoutes.arcadeInvaders => (context) => const InvadersScreen(),
  AppRoutes.arcadeSnake => (context) => const SnakeScreen(),
  AppRoutes.quiz => (context) => const QuizMenuScreen(),
  AppRoutes.quizShelf => (context) => const QuizShelfScreen(),
  AppRoutes.quizPick => (context) => const QuizPickScreen(),
  AppRoutes.quizMaths => (context) => const QuizMathsScreen(),
  AppRoutes.quizPlay => _quizPlayScreen(settings.arguments),
  AppRoutes.draw => (context) => const DrawGalleryScreen(),
  AppRoutes.drawSheet => _drawSheetScreen(settings.arguments),
  AppRoutes.transfer => (context) => const TransferScreen(),
  _ => null,
};

/// The play screen for [arguments], or null when the route was pushed without
/// a [SudokuPlayArgs] — which the assert in [_generateRoute] catches.
///
/// A check rather than a cast: an `as` here would throw from inside a route
/// builder, which is a grey error page in release rather than the home screen.
WidgetBuilder? _playScreen(Object? arguments) => arguments is SudokuPlayArgs
    ? (context) => SudokuPlayScreen(args: arguments)
    : null;

/// The Tracks play screen for [arguments], or null when the route was pushed
/// without a [TracksPlayArgs], for the same reason [_playScreen] checks.
WidgetBuilder? _tracksPlayScreen(Object? arguments) =>
    arguments is TracksPlayArgs
    ? (context) => TracksPlayScreen(args: arguments)
    : null;

/// The word game's play screen for [arguments], or null when the route was
/// pushed without a [WordsPlayArgs], for the same reason [_playScreen] checks.
WidgetBuilder? _wordsPlayScreen(Object? arguments) => arguments is WordsPlayArgs
    ? (context) => WordsPlayScreen(args: arguments)
    : null;

/// The Quiz play screen for [arguments], or null when the route was pushed
/// without a [QuizPlayArgs], for the same reason [_playScreen] checks.
WidgetBuilder? _quizPlayScreen(Object? arguments) => arguments is QuizPlayArgs
    ? (context) => QuizPlayScreen(args: arguments)
    : null;

/// The draw sheet for [arguments], defaulting to a blank sheet when the route
/// is pushed with no arguments at all — unlike [SudokuPlayArgs], a
/// [DrawSheetArgs] names an optional field, so pushing the route bare is a
/// valid way to reach it, not a typo the assert in [_generateRoute] should
/// catch. Only a value of the wrong *type* is.
WidgetBuilder? _drawSheetScreen(Object? arguments) => switch (arguments) {
  null => (context) => const DrawSheetRoute(args: DrawSheetArgs()),
  final DrawSheetArgs args => (context) => DrawSheetRoute(args: args),
  _ => null,
};
