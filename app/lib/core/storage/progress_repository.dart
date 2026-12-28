// The one way anything above `core/storage` reads or changes saved state.
//
// It owns the write rules from `PLAN.md` §5.3 and PLAN-phase-1.md §4.3:
//
// - The save is read once, before `runApp`. Every later read is from memory, so
//   nothing in a game loop ever touches a disk.
// - A mutation updates memory immediately and schedules a write, debounced by
//   [debounce]. Ten taps in a second cost one write, not ten.
// - **One write at a time, latest wins.** While a write is in flight a new one
//   waits rather than starting beside it. Two `rename` calls racing over the
//   same path is the one way the atomic-write design still corrupts a save, and
//   a queue of one removes it.
// - [flush] awaits everything outstanding. It is what an `AppLifecycleListener`
//   calls on `paused`/`detached`, and what a test awaits instead of pumping
//   timers.
//
// It is a [ChangeNotifier] rather than a Riverpod type: the wiring arrives in
// the next pull request, and a repository that already depends on the state
// library cannot be tested without it.

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:puzzle_engine/puzzle_engine.dart' as engine;

import '../../features/arcade/shared/arcade_result.dart';
import 'save_data.dart';
import 'save_store.dart';

/// How long a name may be, in characters.
///
/// Short on purpose: the name is drawn on a profile button next to an avatar,
/// and a child picks the profile by the picture anyway.
const int maxProfileNameLength = 12;

/// How many puzzles [ProgressRepository.cachePuzzle] keeps at once
/// (`PLAN.md` §5.2, `PLAN-phase-3.md` §4.1).
const int puzzleCacheCap = 30;

/// How many high scores [ProgressRepository.recordArcadeResult] keeps per
/// game, per mode (`PLAN.md` §4.3, `PLAN-phase-4.md` §4.9).
const int arcadeHighScoreCap = 5;

/// One incoming profile and where an import will put it
/// (`PLAN-transfer.md` §3.2).
@immutable
class ProfileImportEntry {
  const ProfileImportEntry({
    required this.incoming,
    required this.localId,
    required this.replaces,
  });

  /// The profile as the file holds it. Its own id is the *file's* id and is
  /// never used on this device; [localId] is.
  final Profile incoming;

  /// The id the profile will have here: the matched local profile's, or a
  /// fresh `p<n>`.
  final String localId;

  /// Whether [localId] names a profile already on this device, which the
  /// import overwrites, rather than a new one.
  final bool replaces;

  /// The profile as it will be stored: the file's contents under [localId].
  Profile get result => Profile(
    id: localId,
    name: incoming.name,
    avatar: incoming.avatar,
    createdAt: incoming.createdAt,
    sudoku: incoming.sudoku,
    arcade: incoming.arcade,
    draw: incoming.draw,
    mistakeFeedback: incoming.mistakeFeedback,
    arcadeEasyMode: incoming.arcadeEasyMode,
    arcadeAutoFire: incoming.arcadeAutoFire,
    padSide: incoming.padSide,
    snakeCounting: incoming.snakeCounting,
    tracksTheme: incoming.tracksTheme,
    tracks: incoming.tracks,
    quiz: incoming.quiz,
    words: incoming.words,
  );
}

/// What [ProgressRepository.planProfileImport] decided, to be handed back to
/// [ProgressRepository.applyProfileImport] once the drawings are on disk.
///
/// Two steps rather than one call because the drawings have to be written
/// under their final local ids *before* the save changes, and the number
/// recorded in `DrawProgress.bytesUsed` is only known afterwards
/// (`PLAN-transfer.md` §3.2). The plan carries a snapshot of what it was
/// computed from so that applying it to a repository that has moved on is a
/// [StateError] rather than a silent collision of ids.
@immutable
class ProfileImportPlan {
  const ProfileImportPlan._(this.entries, this.droppedStarter, this._localIds);

  /// One per incoming profile, in file order.
  final List<ProfileImportEntry> entries;

  /// The untouched starter profile this import removes, or null.
  final Profile? droppedStarter;

  /// The ids on this device when the plan was made.
  final List<String> _localIds;

  /// This plan with [localId]'s stored draw counters replaced by [draw].
  ProfileImportPlan withDraw(String localId, DrawProgress draw) =>
      ProfileImportPlan._(
        [
          for (final entry in entries)
            if (entry.localId == localId)
              ProfileImportEntry(
                incoming: entry.incoming.copyWith(draw: draw),
                localId: entry.localId,
                replaces: entry.replaces,
              )
            else
              entry,
        ],
        droppedStarter,
        _localIds,
      );
}

/// Holds the save in memory and writes it back on a debounce.
class ProgressRepository extends ChangeNotifier {
  ProgressRepository(
    this._store, {
    required SaveData initial,
    this.debounce = const Duration(milliseconds: 500),
    DateTime Function()? now,
  }) : _data = initial,
       _now = now ?? DateTime.now,
       _cacheRecency = LinkedHashSet.of(initial.puzzleCache.keys);

  /// Builds a repository from what [SaveStore.load] returned.
  ///
  /// The recovery itself is not held here: it describes one launch, not the
  /// saved state, and the screen that shows it takes it from the [SaveLoad].
  factory ProgressRepository.fromLoad(
    SaveStore store,
    SaveLoad load, {
    Duration debounce = const Duration(milliseconds: 500),
    DateTime Function()? now,
  }) => ProgressRepository(
    store,
    initial: _withCurrentGenerator(load.data),
    debounce: debounce,
    now: now,
  );

  /// Drops [data]'s puzzle cache wholesale when it was written by a different
  /// generator (`PLAN-phase-3.md` §4.1).
  ///
  /// A per-entry key would let a stale entry outlive the generator that made
  /// it, and there is nothing in a cache worth a migration — the puzzle
  /// source regenerates on the next miss.
  static SaveData _withCurrentGenerator(SaveData data) =>
      data.generatorVersion == engine.generatorVersion
      ? data
      : data.copyWith(
          generatorVersion: engine.generatorVersion,
          puzzleCache: const {},
        );

  final SaveStore _store;
  final DateTime Function() _now;

  /// [_data.puzzleCache]'s keys, oldest access first. Seeded on load in
  /// whatever order the file gives, because the codec sorts keys on write and
  /// recency is not recoverable from disk (`PLAN-phase-3.md` §4.8) — the cost
  /// of that is the occasional wrong eviction, not a wrong one every time.
  final LinkedHashSet<String> _cacheRecency;

  /// How long after a mutation the write starts. A mutation inside the window
  /// restarts it.
  final Duration debounce;

  SaveData _data;
  Timer? _timer;
  Future<void>? _inFlight;
  bool _pending = false;
  bool _disposed = false;
  Object? _lastWriteError;

  /// The save as it stands. Always current; never re-read from the store.
  SaveData get data => _data;

  /// Device-wide settings.
  AppSettings get settings => _data.settings;

  /// Every profile on this device, in creation order.
  List<Profile> get profiles => List.unmodifiable(_data.profiles);

  /// The profile the app is showing.
  Profile get activeProfile => _data.activeProfile;

  /// Whether a write is scheduled or running.
  bool get isSaving => _pending || _inFlight != null;

  /// Whether this repository has been disposed with its scope.
  ///
  /// Asked by a caller that arranged to write *after* the frame that took it
  /// down — the play screen's last save (`sudoku_play_screen.dart`) — because
  /// by then the scope may have gone too, and mutating a disposed
  /// [ChangeNotifier] throws.
  bool get isDisposed => _disposed;

  /// What the last write failed with, or null if the last one succeeded.
  ///
  /// A failed write is recorded rather than thrown: the caller is a tap
  /// handler, and an unhandled exception from one would be a crash in front of
  /// a child (PLAN-phase-1.md §7). A later phase surfaces this as "couldn't
  /// save"; nothing draws it yet.
  Object? get lastWriteError => _lastWriteError;

  // --- settings --------------------------------------------------------------

  /// Replaces the settings block.
  ///
  /// Takes the whole block rather than one setter per field: a screen already
  /// holds the current settings, `copyWith` says which field changed, and six
  /// near-identical methods would say nothing extra.
  void updateSettings(AppSettings settings) =>
      _apply(_data.copyWith(settings: settings));

  // --- profiles --------------------------------------------------------------

  /// Adds a profile and makes it active, returning it.
  ///
  /// [name] is trimmed and capped at [maxProfileNameLength]; an empty one falls
  /// back to `Player n`, so a child who taps *Create* without typing gets a
  /// profile rather than a validation error.
  Profile createProfile({String name = '', required AvatarId avatar}) {
    final number = _nextProfileNumber();
    final profile = Profile(
      id: 'p$number',
      name: _cleanName(name, number),
      avatar: avatar,
      createdAt: _now().toUtc(),
    );
    _apply(
      _data.copyWith(
        profiles: [..._data.profiles, profile],
        activeProfileId: profile.id,
      ),
    );
    return profile;
  }

  /// Renames the profile with [id]. Same trimming and fallback as
  /// [createProfile].
  void renameProfile(String id, String name) => _replaceProfile(
    id,
    (profile) => profile.copyWith(name: _cleanName(name, _displayNumber(id))),
  );

  /// Changes the avatar of the profile with [id].
  void setProfileAvatar(String id, AvatarId avatar) =>
      _replaceProfile(id, (profile) => profile.copyWith(avatar: avatar));

  /// Changes when the profile with [id] is told about a wrong digit.
  void setMistakeFeedback(String id, MistakeFeedback value) => _replaceProfile(
    id,
    (profile) => profile.copyWith(mistakeFeedback: value),
  );

  /// Makes the profile with [id] the active one.
  void selectProfile(String id) {
    _requireProfile(id);
    _apply(_data.copyWith(activeProfileId: id));
  }

  /// Removes the profile with [id], selecting another if it was active.
  ///
  /// Refused when it is the last one. The rule lives here rather than only in
  /// the screen that hides the button, because a save with no profiles has no
  /// way back to a working app and every caller would otherwise have to
  /// remember that.
  void deleteProfile(String id) {
    _requireProfile(id);
    if (_data.profiles.length == 1) {
      throw StateError('the last profile cannot be deleted');
    }

    final remaining = [
      for (final profile in _data.profiles)
        if (profile.id != id) profile,
    ];
    _apply(
      _data.copyWith(
        profiles: remaining,
        activeProfileId: _data.activeProfileId == id
            ? remaining.first.id
            : _data.activeProfileId,
      ),
    );
  }

  // --- sudoku ------------------------------------------------------------

  /// Stores [state] as the active profile's in-progress board for [id],
  /// replacing whatever was there.
  void saveInProgress(engine.PuzzleId id, PuzzleInProgress state) =>
      _updateActiveSudoku(
        (sudoku) => sudoku.copyWith(
          inProgress: {...sudoku.inProgress, id.value: state},
        ),
      );

  /// Removes the active profile's in-progress entry for [id], if it has one.
  void clearInProgress(engine.PuzzleId id) => _updateActiveSudoku(
    (sudoku) => sudoku.copyWith(
      inProgress: {
        for (final entry in sudoku.inProgress.entries)
          if (entry.key != id.value) entry.key: entry.value,
      },
    ),
  );

  /// Records [result] as how the active profile finished [id]: adds it to
  /// `solved`, clears the matching `inProgress` entry in the same mutation so
  /// a save cannot hold a puzzle that is both finished and in progress, and
  /// updates `bestTimeMs` and the daily streak (`PLAN-phase-3.md` §4.7, §4.8).
  /// A solve that lowers `bestTimeMs` also becomes `bestSolve` for that key; a
  /// slower or equal one changes neither (`PLAN-best-time-assists.md` §4.5).
  ///
  /// A [result] with no [SolvedPuzzle.solvedAt] is stamped from this
  /// repository's own clock — the one the streak is counted against, so a solve
  /// cannot be dated by one clock and counted by another. It is also the clock
  /// a test can move, which a `DateTime.now` in the screen that finished the
  /// puzzle would not be.
  void recordSolved(engine.PuzzleId id, SolvedPuzzle result) =>
      _updateActiveSudoku((sudoku) {
        final key = SudokuProgress.bestTimeKey(id.spec, id.difficulty);
        final best = sudoku.bestTimeMs[key];
        // One stamp for both maps, so `solvedAt` agrees between them.
        final stamped = _stamped(result);
        final faster = best == null || result.timeMs < best;

        return sudoku.copyWith(
          solved: {...sudoku.solved, id.value: stamped},
          inProgress: {
            for (final entry in sudoku.inProgress.entries)
              if (entry.key != id.value) entry.key: entry.value,
          },
          dailyStreak: _nextStreak(sudoku.dailyStreak, id),
          bestTimeMs: {...sudoku.bestTimeMs, if (faster) key: result.timeMs},
          bestSolve: {...sudoku.bestSolve, if (faster) key: stamped},
        );
      });

  /// Caches [record] — the puzzle source's encoded form — against [id],
  /// evicting the least-recently-used entry once the cache would hold more
  /// than [puzzleCacheCap]. An id with an `inProgress` entry, in any profile,
  /// is never evicted: dropping the puzzle a child is halfway through would
  /// make resume regenerate it behind a spinner (`PLAN-phase-3.md` §4.8).
  ///
  /// Device-wide rather than per profile, matching [SaveData.puzzleCache]: two
  /// profiles playing the same puzzle id share one generation.
  void cachePuzzle(engine.PuzzleId id, String record) =>
      _cache(id.value, record);

  void _cache(String key, String record) {
    _cacheRecency
      ..remove(key)
      ..add(key);

    var cache = {..._data.puzzleCache, key: record};
    while (cache.length > puzzleCacheCap) {
      final victim = _cacheRecency.firstWhere(
        (candidate) => candidate != key && !_isPinned(candidate),
        orElse: () => key,
      );
      if (victim == key) break; // Nothing left that is safe to drop.

      cache = {
        for (final entry in cache.entries)
          if (entry.key != victim) entry.key: entry.value,
      };
      _cacheRecency.remove(victim);
    }

    _apply(_data.copyWith(puzzleCache: cache));
  }

  /// [result] with a time on it, dated now when it arrived without one.
  SolvedPuzzle _stamped(SolvedPuzzle result) => result.solvedAt != null
      ? result
      : SolvedPuzzle(
          timeMs: result.timeMs,
          hints: result.hints,
          mistakes: result.mistakes,
          solvedAt: _now().toUtc(),
          clean: result.clean,
        );

  /// Whether some profile has an `inProgress` entry for [puzzleId], in either
  /// game: Sudoku and Tracks share the one cache, and their ids cannot collide
  /// (`PLAN-phase-9-tracks.md` §4.9).
  bool _isPinned(String puzzleId) => _data.profiles.any(
    (profile) =>
        profile.sudoku.inProgress.containsKey(puzzleId) ||
        profile.tracks.inProgress.containsKey(puzzleId),
  );

  /// The streak after solving [id], or [streak] unchanged when [id] is not
  /// today's daily puzzle — any size and difficulty counts, so a solve is only
  /// ever compared against today's day index (`PLAN-phase-3.md` §4.7).
  DailyStreak _nextStreak(DailyStreak streak, engine.PuzzleId id) {
    final today = engine.dayIndexFor(_now());
    if (id.index != today || streak.lastDayIndex == today) return streak;

    final current = streak.lastDayIndex == today - 1 ? streak.current + 1 : 1;
    return DailyStreak(
      current: current,
      best: current > streak.best ? current : streak.best,
      lastDayIndex: today,
    );
  }

  void _updateActiveSudoku(SudokuProgress Function(SudokuProgress) update) =>
      _replaceProfile(
        _data.activeProfileId,
        (profile) => profile.copyWith(sudoku: update(profile.sudoku)),
      );

  void _updateActiveTracks(TracksProgress Function(TracksProgress) update) =>
      _replaceProfile(
        _data.activeProfileId,
        (profile) => profile.copyWith(tracks: update(profile.tracks)),
      );

  // --- quiz --------------------------------------------------------------

  /// Ticks ([known] true) or unticks the titles in [titleIds] on the active
  /// profile's shelf. Ids not named are untouched, including ones this build
  /// does not know: a later build's or a withdrawn title's tick must survive
  /// (`PLAN-phase-10-quiz.md` §4.7). Ticking what is ticked changes nothing and
  /// so writes nothing, as [_apply] compares before it schedules.
  void setQuizKnown(Iterable<String> titleIds, {required bool known}) =>
      updateQuiz(
        (quiz) => quiz.copyWith(
          known: known
              ? {...quiz.known, ...titleIds}
              : {...quiz.known}.difference(titleIds.toSet()),
        ),
      );

  /// Replaces the active profile's quiz block with what [update] makes of it.
  /// A round's end and a quit both use it as `updateQuiz(round.applyTo)`
  /// (`PLAN-phase-10-quiz.md` §4.7).
  void updateQuiz(QuizProgress Function(QuizProgress) update) =>
      _replaceProfile(
        _data.activeProfileId,
        (profile) => profile.copyWith(quiz: update(profile.quiz)),
      );

  /// Changes the active profile's Maths settings to what [update] makes of
  /// them (`PLAN-quiz-maths.md` §4.5). Written with the usual debounce, as a
  /// shelf tick is.
  void updateQuizMaths(QuizMathsProgress Function(QuizMathsProgress) update) =>
      updateQuiz((quiz) => quiz.copyWith(maths: update(quiz.maths)));

  // --- words -------------------------------------------------------------

  /// Replaces the active profile's word game with what [update] makes of it:
  /// a word finished, a length chosen, the hint toggled
  /// (`PLAN-phase-11-words.md` §4.6).
  void updateWords(WordsProgress Function(WordsProgress) update) =>
      _replaceProfile(
        _data.activeProfileId,
        (profile) => profile.copyWith(words: update(profile.words)),
      );

  // --- tracks ------------------------------------------------------------

  /// Changes the skin the active profile draws Tracks with. Per profile, so
  /// siblings on one tablet keep their own (`PLAN-phase-9-tracks.md` §4.8).
  void setTracksTheme(TracksTheme theme) => _replaceProfile(
    _data.activeProfileId,
    (profile) => profile.copyWith(tracksTheme: theme),
  );

  /// Stores [state] as the active profile's in-progress board for [id],
  /// replacing whatever was there (`PLAN-phase-9-tracks.md` §4.11).
  void saveTracksInProgress(engine.TracksPuzzleId id, TracksInProgress state) =>
      _updateActiveTracks(
        (tracks) => tracks.copyWith(
          inProgress: {...tracks.inProgress, id.value: state},
        ),
      );

  /// Removes the active profile's in-progress entry for [id], if it has one.
  void clearTracksInProgress(engine.TracksPuzzleId id) => _updateActiveTracks(
    (tracks) => tracks.copyWith(
      inProgress: {
        for (final entry in tracks.inProgress.entries)
          if (entry.key != id.value) entry.key: entry.value,
      },
    ),
  );

  /// Records [result] as how the active profile finished [id], as
  /// [recordSolved] does for Sudoku: adds it to `solved`, clears the matching
  /// `inProgress` entry in the same mutation and keeps the faster best time,
  /// together with the solve that set it in `bestSolve`.
  ///
  /// No streak: Tracks has no daily puzzle (`PLAN-phase-9-tracks.md` §2).
  void recordTracksSolved(engine.TracksPuzzleId id, SolvedPuzzle result) =>
      _updateActiveTracks((tracks) {
        final key = TracksProgress.bestTimeKey(id.spec, id.difficulty);
        final best = tracks.bestTimeMs[key];
        // One stamp for both maps, so `solvedAt` agrees between them.
        final stamped = _stamped(result);
        final faster = best == null || result.timeMs < best;

        return tracks.copyWith(
          solved: {...tracks.solved, id.value: stamped},
          inProgress: {
            for (final entry in tracks.inProgress.entries)
              if (entry.key != id.value) entry.key: entry.value,
          },
          bestTimeMs: {...tracks.bestTimeMs, if (faster) key: result.timeMs},
          bestSolve: {...tracks.bestSolve, if (faster) key: stamped},
        );
      });

  /// Caches [record] — the Tracks puzzle source's encoded form — against [id],
  /// in the same cache and under the same eviction rules as [cachePuzzle]
  /// (`PLAN-phase-9-tracks.md` §4.9).
  void cacheTracksPuzzle(engine.TracksPuzzleId id, String record) =>
      _cache(id.value, record);

  // --- arcade ------------------------------------------------------------

  /// Marks a run of [gameId] as started, on the active profile.
  ///
  /// `gamesPlayed` counts starts rather than finishes — it is documented as
  /// lifetime games *started* (`ArcadeGameProgress.gamesPlayed`), and a
  /// counter that only grew on completion would disagree with its own name
  /// (`PLAN-phase-4.md` §4.9). Called once, when a run begins; the matching
  /// [recordArcadeResult] call at the end is what stores its outcome.
  void startArcadeGame(String gameId) => _updateArcadeGame(
    gameId,
    (game) => ArcadeGameProgress(
      highScores: game.highScores,
      gamesPlayed: game.gamesPlayed + 1,
      totalKills: game.totalKills,
      bestLength: game.bestLength,
    ),
  );

  /// Records how a run of [gameId] ended: adds [result] to the top-five table
  /// for its `(easy, counting)` pair, its kills to the lifetime count, and
  /// raises `bestLength` to [ArcadeResult.length] if that run grew longer than
  /// any before it.
  ///
  /// A run worth zero points adds no high score and no kills — there is
  /// nothing to show for it (`PLAN-phase-4.md` §4.8) — but still raises
  /// `bestLength`: a snake that grew before it crashed without eating
  /// anything worth points has still set a length worth remembering
  /// (`PLAN-phase-7-snake.md` §4.8). Quitting mid-run still calls this: a run
  /// stopped at 3,000 points is still a run.
  void recordArcadeResult(String gameId, ArcadeResult result) {
    if (result.score <= 0 && result.length <= 0) return;
    _updateArcadeGame(
      gameId,
      (game) => ArcadeGameProgress(
        highScores: result.score > 0
            ? _withHighScore(
                game.highScores,
                HighScore(
                  score: result.score,
                  wave: result.wave,
                  at: _now().toUtc(),
                  easy: result.easy,
                  counting: result.counting,
                ),
              )
            : game.highScores,
        gamesPlayed: game.gamesPlayed,
        totalKills: result.score > 0
            ? game.totalKills + result.kills
            : game.totalKills,
        bestLength: result.length > game.bestLength
            ? result.length
            : game.bestLength,
      ),
    );
  }

  /// Changes only the given arcade options on the active profile. They belong
  /// to the child playing, not to the device (`PLAN-phase-4.md` §3), the same
  /// reasoning as [setMistakeFeedback]. [snakeCounting] is Snake's own option,
  /// alongside the arcade-wide three (`PLAN-phase-7-snake.md` §4.9).
  void setArcadeOptions({
    bool? easyMode,
    bool? autoFire,
    PadSide? padSide,
    SnakeCounting? snakeCounting,
  }) => _replaceProfile(
    _data.activeProfileId,
    (profile) => profile.copyWith(
      arcadeEasyMode: easyMode,
      arcadeAutoFire: autoFire,
      padSide: padSide,
      snakeCounting: snakeCounting,
    ),
  );

  void _updateArcadeGame(
    String gameId,
    ArcadeGameProgress Function(ArcadeGameProgress) update,
  ) => _replaceProfile(_data.activeProfileId, (profile) {
    final current = profile.arcade.games[gameId] ?? const ArcadeGameProgress();
    return profile.copyWith(
      arcade: ArcadeProgress(
        games: {...profile.arcade.games, gameId: update(current)},
      ),
    );
  });

  /// [existing] with [entry] inserted among the scores that share its
  /// `(easy, counting)` pair, capped at [arcadeHighScoreCap] within that pair
  /// alone. Every other pair's entries pass through untouched, so a
  /// normal-mode score can never evict an easy-mode one, and a counting score
  /// can never evict a classic one (`PLAN-phase-4.md` §3, §4.9;
  /// `PLAN-phase-7-snake.md` §4.8).
  List<HighScore> _withHighScore(List<HighScore> existing, HighScore entry) {
    bool samePair(HighScore score) =>
        score.easy == entry.easy && score.counting == entry.counting;

    final otherPairs = [
      for (final score in existing)
        if (!samePair(score)) score,
    ];
    final samePairScores = [
      for (final score in existing)
        if (samePair(score)) score,
      entry,
    ]..sort((a, b) => b.score.compareTo(a.score));
    return [...otherPairs, ...samePairScores.take(arcadeHighScoreCap)];
  }

  // --- drawing -------------------------------------------------------------

  /// The id a new drawing on the active profile would take.
  ///
  /// `drawingCount` counts every drawing this profile has ever made,
  /// including ones since deleted, so an id is never reused
  /// (`DrawProgress.drawingCount`, `PLAN.md` §5.2) — a pure read, so a screen
  /// can show or use the id before anything is written to disk.
  String nextDrawingId() => 'd${activeProfile.draw.drawingCount + 1}';

  /// Records [drawingId] as having just been written to disk: it becomes
  /// `lastDrawingId`, and `bytesUsed` is set to [totalBytes] — the active
  /// profile's whole drawing folder, from `DrawingRepository.profileBytes`,
  /// not a delta this repository would otherwise have to track itself.
  ///
  /// [isNew] bumps `drawingCount`; a drawing autosaved again after its first
  /// write does not, because a growing picture is not a new one.
  void recordDrawingSaved({
    required String drawingId,
    required bool isNew,
    required int totalBytes,
  }) => _updateActiveDraw(
    (draw) => DrawProgress(
      drawingCount: isNew ? draw.drawingCount + 1 : draw.drawingCount,
      lastDrawingId: drawingId,
      bytesUsed: totalBytes,
    ),
  );

  /// Records [drawingId] as having just been deleted from disk: `bytesUsed`
  /// is set to [totalBytes] (see [recordDrawingSaved]), and `lastDrawingId`
  /// is cleared if it named [drawingId] — reopening the Draw card should
  /// offer a fresh sheet, not the id of a picture that is gone.
  ///
  /// `drawingCount` is untouched: it counts drawings ever made, not drawings
  /// that still exist (`DrawProgress.drawingCount`).
  void recordDrawingDeleted({
    required String drawingId,
    required int totalBytes,
  }) => _updateActiveDraw(
    (draw) => DrawProgress(
      drawingCount: draw.drawingCount,
      lastDrawingId: draw.lastDrawingId == drawingId
          ? null
          : draw.lastDrawingId,
      bytesUsed: totalBytes,
    ),
  );

  void _updateActiveDraw(DrawProgress Function(DrawProgress) update) =>
      _replaceProfile(
        _data.activeProfileId,
        (profile) => profile.copyWith(draw: update(profile.draw)),
      );

  // --- importing players ---------------------------------------------------

  /// Decides, without changing anything, where each of [incoming] would go
  /// (`PLAN-transfer.md` §3.2).
  ///
  /// A profile whose `createdAt` equals a local one's replaces it under the
  /// local id: ids are per-device counters, but `createdAt` is a UTC instant
  /// written once, so it identifies the child across devices. Anything else is
  /// added under the next free `p<n>`, counting ids this plan has already
  /// handed out. A local profile is matched at most once, so two incoming
  /// profiles with one `createdAt` yield a replacement and an addition rather
  /// than the second silently overwriting the first.
  ProfileImportPlan planProfileImport(List<Profile> incoming) {
    final claimed = <String>{};
    var nextNumber = _nextProfileNumber();
    final entries = <ProfileImportEntry>[];

    for (final profile in incoming) {
      Profile? match;
      for (final local in _data.profiles) {
        if (local.createdAt == profile.createdAt &&
            !claimed.contains(local.id)) {
          match = local;
          break;
        }
      }
      if (match != null) claimed.add(match.id);
      entries.add(
        ProfileImportEntry(
          incoming: profile,
          localId: match?.id ?? 'p${nextNumber++}',
          replaces: match != null,
        ),
      );
    }

    // Dropped only when something is added, so the save cannot empty, and not
    // when the import is about to overwrite it anyway.
    Profile? starter;
    if (entries.any((entry) => !entry.replaces)) {
      for (final local in _data.profiles) {
        if (_isUntouchedStarter(local) && !claimed.contains(local.id)) {
          starter = local;
          break;
        }
      }
    }

    return ProfileImportPlan._(entries, starter, [
      for (final profile in _data.profiles) profile.id,
    ]);
  }

  /// Carries out [plan] in one mutation: replaced profiles take the file's
  /// contents under their local id, new ones are appended in file order, the
  /// untouched starter goes, and [settings] replaces the device settings when
  /// given.
  ///
  /// The active profile is left alone unless it was the starter, in which case
  /// the first imported one takes over.
  ///
  /// Throws [StateError], changing nothing, when the profiles on this device
  /// are no longer the ones [plan] was made against.
  void applyProfileImport(ProfileImportPlan plan, {AppSettings? settings}) {
    final currentIds = [for (final profile in _data.profiles) profile.id];
    final starter = plan.droppedStarter;
    final stale =
        !listEquals(currentIds, plan._localIds) ||
        (starter != null &&
            _data.profiles.firstWhere((profile) => profile.id == starter.id) !=
                starter);
    if (stale) {
      throw StateError('the profiles changed since this import was planned');
    }

    final replacements = {
      for (final entry in plan.entries)
        if (entry.replaces) entry.localId: entry.result,
    };
    final profiles = [
      for (final profile in _data.profiles)
        if (profile.id != starter?.id) replacements[profile.id] ?? profile,
      for (final entry in plan.entries)
        if (!entry.replaces) entry.result,
    ];

    _apply(
      _data.copyWith(
        profiles: profiles,
        settings: settings,
        activeProfileId: _data.activeProfileId == starter?.id
            ? plan.entries.first.localId
            : _data.activeProfileId,
      ),
    );
  }

  /// Whether [profile] is what a fresh install creates and nobody has touched:
  /// equal to a new `Player n` fox with every other field at its default.
  bool _isUntouchedStarter(Profile profile) {
    final number = _numberOf(profile);
    if (number == 0) return false;
    return profile ==
        Profile(
          id: profile.id,
          name: 'Player $number',
          avatar: AvatarId.fox,
          createdAt: profile.createdAt,
        );
  }

  // --- writing ---------------------------------------------------------------

  /// Writes everything outstanding and waits for it to land.
  ///
  /// Never throws: a write that fails leaves [lastWriteError] set, because the
  /// callers are a lifecycle handler and a desktop exit request, and neither
  /// has anywhere to put an exception.
  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;

    while (_pending || _inFlight != null) {
      final inFlight = _inFlight;
      if (inFlight != null) {
        await inFlight;
      } else {
        _startWrite();
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _disposed = true;
    // A scheduled write is started rather than dropped. Nothing awaits it — a
    // caller that needs the write to have landed awaits [flush] first — but
    // silently losing the last change a child made is worse than a write that
    // finishes after the object is gone.
    if (_pending && _inFlight == null) _startWrite();
    super.dispose();
  }

  /// Updates memory and schedules a write, if [next] is a real change.
  ///
  /// The equality check is why value equality is on the models: a settings
  /// screen that writes the value already stored, or a rename to the same name,
  /// costs nothing.
  void _apply(SaveData next) {
    if (next == _data) return;
    _data = next;
    notifyListeners();

    _pending = true;
    _timer?.cancel();
    _timer = Timer(debounce, _onTimer);
  }

  void _onTimer() {
    _timer = null;
    // A write already running keeps the slot; its own completion starts this
    // one, so the newest state is what reaches disk.
    if (_pending && _inFlight == null) _startWrite();
  }

  void _startWrite() {
    _pending = false;
    _inFlight = _writeThenSettle(_data);
  }

  Future<void> _writeThenSettle(SaveData snapshot) async {
    try {
      await _store.write(snapshot);
      _setWriteError(null);
    } on Object catch (error) {
      _setWriteError(error);
    }

    _inFlight = null;
    // Only when no timer is waiting: if one is, it owns the next write, and
    // starting one here would undo the debounce.
    if (_pending && _timer == null) _startWrite();
  }

  void _setWriteError(Object? error) {
    if (_lastWriteError == error) return;
    _lastWriteError = error;
    // A write can outlive the repository (see [dispose]), and notifying a
    // disposed ChangeNotifier throws.
    if (!_disposed) notifyListeners();
  }

  // --- helpers ---------------------------------------------------------------

  void _replaceProfile(String id, Profile Function(Profile) update) {
    _requireProfile(id);
    _apply(
      _data.copyWith(
        profiles: [
          for (final profile in _data.profiles)
            if (profile.id == id) update(profile) else profile,
        ],
      ),
    );
  }

  void _requireProfile(String id) {
    if (!_data.profiles.any((profile) => profile.id == id)) {
      throw ArgumentError.value(id, 'id', 'no such profile');
    }
  }

  /// One more than the highest `p<n>` in use.
  ///
  /// A counter, so that no identifier comes from `Random` or a clock
  /// (PLAN-phase-1.md §1). Highest in use rather than a count, so deleting p2
  /// of p1..p3 and creating a profile gives p4 and not a second p3.
  int _nextProfileNumber() {
    var highest = 0;
    for (final profile in _data.profiles) {
      final number = _numberOf(profile);
      if (number > highest) highest = number;
    }
    return highest + 1;
  }

  /// The `n` in a `p<n>` id, or 0 for an id of any other shape.
  int _numberOf(Profile profile) {
    final match = RegExp(r'^p(\d+)$').firstMatch(profile.id);
    return match == null ? 0 : int.parse(match.group(1)!);
  }

  /// The number to put in a `Player n` fallback name.
  ///
  /// Falls back to the profile's position for an id this app did not write —
  /// only a hand-edited file has one — because `Player 0` would look like a
  /// bug to the child who was just renamed to it.
  int _displayNumber(String id) {
    final index = _data.profiles.indexWhere((profile) => profile.id == id);
    final number = _numberOf(_data.profiles[index]);
    return number > 0 ? number : index + 1;
  }

  /// Trims, caps, and falls back to `Player n` when nothing is left.
  ///
  /// Capped by runes rather than by code units, so a cap cannot cut an emoji in
  /// half and leave an unpaired surrogate in the file.
  String _cleanName(String name, int number) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'Player $number';
    final runes = trimmed.runes.toList();
    if (runes.length <= maxProfileNameLength) return trimmed;
    return String.fromCharCodes(runes.take(maxProfileNameLength)).trimRight();
  }
}
