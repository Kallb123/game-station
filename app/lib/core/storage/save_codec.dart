// Reading and writing `save.json`.
//
// Like `save_data.dart`, this file imports neither `dart:io` nor Flutter
// (PLAN-phase-1.md §1): it turns a string into a [SaveData] and back. The store
// that reads and writes the actual file arrives in the next PR, and is the only
// part of this layer that touches a filesystem.
//
// Three decisions shape everything below (PLAN-phase-1.md §4.2):
//
// 1. **Strict about types, lenient about missing optional fields.** A missing
//    `settings` block yields defaults; a `settings` block whose `sound` is the
//    string `"true"` is a format error. Coercing it would hide the bug that
//    wrote it, and the recovery path already turns a format error into a fresh
//    start rather than a crash.
// 2. **A version above [currentSchemaVersion] is refused, not guessed at.**
//    Guessing at a newer file's meaning is how data is destroyed silently.
// 3. **Migration is a chain of single-step functions**, so each step is
//    testable against a fixture on its own.

import 'dart:convert';

import 'package:puzzle_engine/puzzle_engine.dart' as engine;

import 'save_data.dart';

/// The save file is not what this build can read: a missing field, a field of
/// the wrong type, or JSON that does not parse.
///
/// The store's answer is to move the file aside and start fresh
/// (PLAN-phase-1.md §4.3), so throwing here costs a child their progress but
/// never a working app.
class SaveFormatException implements Exception {
  const SaveFormatException(this.message, [this.path = '']);

  /// What was wrong, in a sentence.
  final String message;

  /// Where, as a dotted path from the document root — `profiles[0].name`.
  /// Empty for the root itself. Worth carrying: "expected a string" is a
  /// support question, "profiles[0].name: expected a string" is a bug report.
  final String path;

  @override
  String toString() => path.isEmpty
      ? 'SaveFormatException: $message'
      : 'SaveFormatException: $path: $message';
}

/// The save file's `schemaVersion` is one this build cannot reach.
///
/// Either it is newer than [currentSchemaVersion] — a downgrade after a test
/// build — or it is older than the oldest version [migrationSteps] can read.
///
/// Deliberately not a subtype of [SaveFormatException]: the store keeps the two
/// files apart (`save.unsupported.json` and `save.corrupt.json`), because a
/// newer save is intact and may be readable again after an update, while a
/// corrupt one never will be.
class UnsupportedSaveVersion implements Exception {
  const UnsupportedSaveVersion({
    required this.found,
    this.supported = currentSchemaVersion,
  });

  /// The version in the file.
  final int found;

  /// The version this build writes.
  final int supported;

  @override
  String toString() =>
      'UnsupportedSaveVersion: the save is schema v$found, this build reads '
      'up to v$supported';
}

/// One step of the migration chain: reads a save of version *n*, returns the
/// same data as version *n + 1*, including the bumped `schemaVersion`.
typedef MigrationStep = Map<String, Object?> Function(Map<String, Object?> raw);

/// The migration chain, keyed by the version each step reads.
///
/// Empty: v1 is the first schema that ever shipped, so there is nothing older
/// to read. It exists anyway because [migrate]'s loop is the part with a silent
/// failure mode — a bug in it stays invisible until the day a real step is
/// added, which is the day it would eat somebody's save. `save_codec_test.dart`
/// drives the loop with a synthetic step for that reason.
const Map<int, MigrationStep> migrationSteps = <int, MigrationStep>{};

/// What a save with no `generatorVersion` is assumed to have been written by.
///
/// Only a hand-edited file can be missing it — [encodeSave] always writes one —
/// and generator 1 is the only one that has ever existed, so this fills in the
/// sole possibility rather than the likeliest of several.
const int _firstGeneratorVersion = 1;

/// Parses [json] into a [SaveData], migrating older versions on the way.
///
/// Throws [SaveFormatException] if the text is not a save this build can read,
/// or [UnsupportedSaveVersion] if its schema version is out of range.
SaveData decodeSave(String json) {
  final Object? parsed;
  try {
    parsed = jsonDecode(json);
  } on FormatException catch (error) {
    throw SaveFormatException('not valid JSON (${error.message})');
  }
  return saveFromJson(parsed);
}

/// Reads an already-parsed save document: [raw] is what `jsonDecode` returned,
/// or what [saveToJson] built.
///
/// This is the single path [decodeSave] goes through, and it is public so a
/// file that nests a save inside a larger document — the players file of
/// `PLAN-transfer.md` §3.1 — gets the same migration and the same validation
/// without encoding the nested value to text and parsing it back. A migration
/// step added to [migrationSteps] therefore migrates those files too.
///
/// Throws what [decodeSave] throws, and a [raw] that is not an object is a
/// [SaveFormatException].
SaveData saveFromJson(Object? raw) => _readSave(migrate(_map(raw, '')));

/// Renders [data] as the text to write to `save.json`.
///
/// Keys of the maps whose names come from the data — puzzle ids, game ids —
/// are sorted, so the bytes are a function of the content alone and not of the
/// order the app happened to insert things in. That makes two saves with the
/// same content compare equal as bytes, and makes a hand-diff of the file
/// during development readable.
String encodeSave(SaveData data) => jsonEncode(saveToJson(data));

/// [data] as a JSON-ready map: what [encodeSave] serialises, for a caller that
/// nests a save inside another document (see [saveFromJson]). Same sorted
/// keys, so the same bytes follow from the same content.
Map<String, Object?> saveToJson(SaveData data) => _writeSave(data);

/// Brings [raw] up to [currentSchemaVersion] by applying [steps] in order.
///
/// [steps] is injectable only so the loop can be tested before a real step
/// exists; production callers take the default.
Map<String, Object?> migrate(
  Map<String, Object?> raw, {
  Map<int, MigrationStep> steps = migrationSteps,
}) {
  var current = raw;
  var version = _int(_required(current, 'schemaVersion', ''), 'schemaVersion');

  if (version > currentSchemaVersion) {
    throw UnsupportedSaveVersion(found: version);
  }

  while (version < currentSchemaVersion) {
    final step = steps[version];
    if (step == null) throw UnsupportedSaveVersion(found: version);

    current = step(current);
    final next = _int(_required(current, 'schemaVersion', ''), 'schemaVersion');
    // A step that forgets to bump the version would spin here forever. That is
    // a mistake in this repository rather than bad data, so it is a StateError
    // and not a SaveFormatException — the store must not treat it as a corrupt
    // save and quietly delete the file.
    if (next <= version) {
      throw StateError(
        'the migration step for schema v$version left the version at v$next',
      );
    }
    version = next;
  }

  return current;
}

// --- reading ----------------------------------------------------------------

SaveData _readSave(Map<String, Object?> raw) {
  final profilesRaw = _list(_required(raw, 'profiles', ''), 'profiles');
  if (profilesRaw.isEmpty) {
    throw const SaveFormatException(
      'a save must contain at least one profile',
      'profiles',
    );
  }
  final profiles = [
    for (var i = 0; i < profilesRaw.length; i++)
      _readProfile(_map(profilesRaw[i], 'profiles[$i]'), 'profiles[$i]'),
  ];

  final ids = profiles.map((profile) => profile.id).toList();
  if (ids.toSet().length != ids.length) {
    throw const SaveFormatException('profile ids must be unique', 'profiles');
  }

  // The one place decoding repairs rather than refuses. An activeProfileId that
  // names nobody — or is missing entirely — is not a malformed file, it is a
  // stale pointer with an obvious and lossless fix; refusing it would move every
  // profile aside over one wrong string. A pointer of the wrong *type* is still
  // an error, because that says something other than this app wrote the file.
  final storedActiveId = raw['activeProfileId'] == null
      ? null
      : _string(raw['activeProfileId'], 'activeProfileId');
  final activeProfileId = ids.contains(storedActiveId)
      ? storedActiveId!
      : ids.first;

  return SaveData(
    generatorVersion: _optInt(
      raw,
      'generatorVersion',
      '',
      _firstGeneratorVersion,
    ),
    activeProfileId: activeProfileId,
    settings: _readSettings(_optMap(raw, 'settings', ''), 'settings'),
    profiles: profiles,
    puzzleCache: _readStringMap(_optMap(raw, 'puzzleCache', ''), 'puzzleCache'),
  );
}

AppSettings _readSettings(Map<String, Object?> raw, String path) => AppSettings(
  sound: _optBool(raw, 'sound', path, true),
  tapSounds: _optBool(raw, 'tapSounds', path, true),
  music: _optBool(raw, 'music', path, false),
  hapticsLevel: _readHapticsLevel(raw, path),
  showTimer: _optBool(raw, 'showTimer', path, false),
  theme: raw['theme'] == null
      ? ThemeChoice.system
      : _enum(
          ThemeChoice.values,
          _string(raw['theme'], _at(path, 'theme')),
          _at(path, 'theme'),
        ),
  reduceMotion: _optBool(raw, 'reduceMotion', path, false),
  allowPhotoImport: _optBool(raw, 'allowPhotoImport', path, false),
);

/// Reads the four-level `hapticsLevel` if present; otherwise falls back to
/// the plain on/off `haptics` bool it replaced, so a save written by an
/// earlier build of this still-unreleased phase decodes with the same feel
/// it always had rather than refusing to load — `true` becomes
/// [HapticsLevel.low], the new floor for "buzzing on" being a step stronger
/// than the old bool ever was; `false` becomes [HapticsLevel.off]. Neither
/// key present means a first launch, which gets [HapticsLevel.low] for the
/// same reason `haptics` defaulted to `true` (`PLAN-phase-5.md` §4.5).
HapticsLevel _readHapticsLevel(Map<String, Object?> raw, String path) {
  final level = raw['hapticsLevel'];
  if (level != null) {
    return _enum(
      HapticsLevel.values,
      _string(level, _at(path, 'hapticsLevel')),
      _at(path, 'hapticsLevel'),
    );
  }
  final legacy = raw['haptics'];
  if (legacy != null) {
    return _bool(legacy, _at(path, 'haptics'))
        ? HapticsLevel.low
        : HapticsLevel.off;
  }
  return HapticsLevel.low;
}

Profile _readProfile(Map<String, Object?> raw, String path) => Profile(
  id: _string(_required(raw, 'id', path), _at(path, 'id')),
  name: _string(_required(raw, 'name', path), _at(path, 'name')),
  avatar: _enum(
    AvatarId.values,
    _string(_required(raw, 'avatar', path), _at(path, 'avatar')),
    _at(path, 'avatar'),
  ),
  createdAt: _dateTime(
    _required(raw, 'createdAt', path),
    _at(path, 'createdAt'),
  ),
  sudoku: _readSudoku(_optMap(raw, 'sudoku', path), _at(path, 'sudoku')),
  arcade: _readArcade(_optMap(raw, 'arcade', path), _at(path, 'arcade')),
  draw: _readDraw(_optMap(raw, 'draw', path), _at(path, 'draw')),
  mistakeFeedback: raw['mistakeFeedback'] == null
      ? MistakeFeedback.immediate
      : _enum(
          MistakeFeedback.values,
          _string(raw['mistakeFeedback'], _at(path, 'mistakeFeedback')),
          _at(path, 'mistakeFeedback'),
        ),
  arcadeEasyMode: _optBool(raw, 'arcadeEasyMode', path, false),
  arcadeAutoFire: _optBool(raw, 'arcadeAutoFire', path, false),
  padSide: raw['padSide'] == null
      ? PadSide.right
      : _enum(
          PadSide.values,
          _string(raw['padSide'], _at(path, 'padSide')),
          _at(path, 'padSide'),
        ),
  snakeCounting: _readSnakeCounting(raw, path),
  tracksTheme: _readTracksTheme(raw, path),
  tracks: _readTracks(_optMap(raw, 'tracks', path), _at(path, 'tracks')),
  quiz: _readQuiz(_optMap(raw, 'quiz', path), _at(path, 'quiz')),
  words: _readWords(_optMap(raw, 'words', path), _at(path, 'words')),
);

/// Reads `snakeCounting`, defaulting to [SnakeCounting.ones] both when the key
/// is missing and when it names a value this build does not know
/// (`PLAN-phase-7-snake.md` §4.8) — unlike every other enum in this file,
/// which [_enum] refuses rather than defaults. A value this build cannot read
/// is elsewhere a sign of corruption, but here it is also what a newer build's
/// third counting mode looks like to an older one, and defaulting to the mode
/// this game exists for costs a save nothing an older build would notice.
SnakeCounting _readSnakeCounting(Map<String, Object?> raw, String path) {
  final value = raw['snakeCounting'];
  if (value == null) return SnakeCounting.ones;
  final name = _string(value, _at(path, 'snakeCounting'));
  for (final counting in SnakeCounting.values) {
    if (counting.name == name) return counting;
  }
  return SnakeCounting.ones;
}

/// Reads `tracksTheme`, defaulting to [TracksTheme.train] both when the key is
/// missing and when it names a skin this build does not know
/// (`PLAN-phase-9-tracks.md` §4.11), the leniency [_readSnakeCounting] gives
/// its enum. A newer build's fifth theme must open on an older one, and a skin
/// is never a rule, so falling back costs a save nothing. A value that is not
/// even a string is still a format error.
TracksTheme _readTracksTheme(Map<String, Object?> raw, String path) {
  final value = raw['tracksTheme'];
  if (value == null) return TracksTheme.train;
  final name = _string(value, _at(path, 'tracksTheme'));
  for (final theme in TracksTheme.values) {
    if (theme.name == name) return theme;
  }
  return TracksTheme.train;
}

SudokuProgress _readSudoku(Map<String, Object?> raw, String path) =>
    SudokuProgress(
      solved: _readMapOf(
        _optMap(raw, 'solved', path),
        _at(path, 'solved'),
        _readSolvedPuzzle,
      ),
      inProgress: _readMapOf(
        _optMap(raw, 'inProgress', path),
        _at(path, 'inProgress'),
        _readPuzzleInProgress,
      ),
      dailyStreak: _readStreak(
        _optMap(raw, 'dailyStreak', path),
        _at(path, 'dailyStreak'),
      ),
      bestTimeMs: _readIntMap(
        _optMap(raw, 'bestTimeMs', path),
        _at(path, 'bestTimeMs'),
      ),
      bestSolve: _readMapOf(
        _optMap(raw, 'bestSolve', path),
        _at(path, 'bestSolve'),
        _readSolvedPuzzle,
      ),
    );

SolvedPuzzle _readSolvedPuzzle(Map<String, Object?> raw, String path) =>
    SolvedPuzzle(
      timeMs: _int(_required(raw, 'timeMs', path), _at(path, 'timeMs')),
      hints: _optInt(raw, 'hints', path, 0),
      mistakes: _optInt(raw, 'mistakes', path, 0),
      solvedAt: raw['solvedAt'] == null
          ? null
          : _dateTime(raw['solvedAt'], _at(path, 'solvedAt')),
      clean: _optBool(raw, 'clean', path, false),
    );

PuzzleInProgress _readPuzzleInProgress(Map<String, Object?> raw, String path) =>
    PuzzleInProgress(
      grid: _string(_required(raw, 'grid', path), _at(path, 'grid')),
      notes: raw['notes'] == null
          ? ''
          : _string(raw['notes'], _at(path, 'notes')),
      elapsedMs: _optInt(raw, 'elapsedMs', path, 0),
      undoStack: _readStringList(raw['undoStack'], _at(path, 'undoStack')),
      hints: _optInt(raw, 'hints', path, 0),
    );

TracksProgress _readTracks(Map<String, Object?> raw, String path) =>
    TracksProgress(
      solved: _readMapOf(
        _optMap(raw, 'solved', path),
        _at(path, 'solved'),
        _readSolvedPuzzle,
      ),
      inProgress: _readTracksInProgressMap(
        _optMap(raw, 'inProgress', path),
        _at(path, 'inProgress'),
      ),
      bestTimeMs: _readIntMap(
        _optMap(raw, 'bestTimeMs', path),
        _at(path, 'bestTimeMs'),
      ),
      bestSolve: _readMapOf(
        _optMap(raw, 'bestSolve', path),
        _at(path, 'bestSolve'),
        _readSolvedPuzzle,
      ),
    );

TracksInProgress _readTracksInProgress(Map<String, Object?> raw, String path) =>
    TracksInProgress(
      cells: _string(_required(raw, 'cells', path), _at(path, 'cells')),
      marks: raw['marks'] == null
          ? ''
          : _string(raw['marks'], _at(path, 'marks')),
      elapsedMs: _optInt(raw, 'elapsedMs', path, 0),
      undoStack: _readStringList(raw['undoStack'], _at(path, 'undoStack')),
      hints: _optInt(raw, 'hints', path, 0),
    );

/// Reads Tracks' in-progress boards, dropping any whose board does not describe
/// a board of the puzzle its key names (`PLAN-phase-9-tracks.md` §4.11).
///
/// This is the one place the codec looks inside a board, and the one place it
/// forgives. Sudoku keeps its grid opaque and its play screen drops a bad entry
/// on resume; Tracks' plan puts the structural check here so that a malformed
/// board is never handed to the session. Dropping the entry is "a fresh board
/// for that puzzle": the child opens it to an empty board. Like Sudoku's it is
/// dropped silently rather than reported, since telling a child that one board
/// was malformed helps nobody (`AGENTS.md`). A wrong *type* is still a format
/// error, as everywhere else in this file.
///
/// What this cannot check is anything that needs the generated puzzle: a board
/// contradicting a fixed piece, the start port being on the wrong row, or a
/// connection its neighbour does not return. That last one is legal on a good
/// board: a fixed piece's open end points at a free cell the child has not laid
/// into yet, and only the puzzle says which pieces are fixed. All of these
/// belong to the session's resume, as Sudoku's do
/// (`PLAN-phase-9-tracks.md` §4.11, PR 5).
Map<String, TracksInProgress> _readTracksInProgressMap(
  Map<String, Object?> raw,
  String path,
) {
  final entries = _readMapOf(raw, path, _readTracksInProgress);
  return {
    for (final entry in entries.entries)
      if (_tracksBoardFits(entry.key, entry.value)) entry.key: entry.value,
  };
}

/// Whether [entry]'s strings describe a board of the puzzle [key] names.
bool _tracksBoardFits(String key, TracksInProgress entry) {
  // An unparseable key means the length cannot be known, and the entry could
  // never be opened anyway.
  final engine.TracksSpec spec;
  try {
    spec = engine.TracksPuzzleId.parse(key).spec;
  } on FormatException {
    return false;
  }
  final side = spec.side;
  final cells = entry.cells;
  if (cells.length != spec.cells) return false;

  // One spelling per board: lowercase hex only, so two strings never name one
  // board.
  final masks = <int>[];
  for (var i = 0; i < cells.length; i++) {
    final mask = _hexDigits.indexOf(cells[i]);
    if (mask < 0) return false;
    masks.add(mask);
  }

  // At most two bits. Exactly two is not required: mid-puzzle, the cell a
  // stroke ended in holds a single connection.
  for (final mask in masks) {
    if (_bitCount(mask) > 2) return false;
  }

  var startPorts = 0;
  var goalPorts = 0;
  for (var row = 0; row < side; row++) {
    for (var col = 0; col < side; col++) {
      final mask = masks[row * side + col];
      // Only the west edge and the south edge have ports: start and goal.
      if (row == 0 && mask & engine.TrackSide.north != 0) return false;
      if (col == side - 1 && mask & engine.TrackSide.east != 0) return false;
      if (col == 0 && mask & engine.TrackSide.west != 0) startPorts++;
      if (row == side - 1 && mask & engine.TrackSide.south != 0) goalPorts++;
    }
  }
  if (startPorts > 1 || goalPorts > 1) return false;

  final marks = entry.marks;
  if (marks.isNotEmpty) {
    if (marks.length != spec.cells) return false;
    for (var i = 0; i < marks.length; i++) {
      if (marks[i] != '0' && marks[i] != '1') return false;
    }
  }
  return true;
}

const String _hexDigits = '0123456789abcdef';

int _bitCount(int mask) {
  var count = 0;
  for (var bits = mask; bits != 0; bits >>= 1) {
    count += bits & 1;
  }
  return count;
}

/// Reads the quiz block, dropping what cannot be trusted rather than refusing
/// the save (`PLAN-phase-10-quiz.md` §4.7).
///
/// A title entry with a negative number, or with `next` beyond `pool`, is
/// dropped silently, and a `mixed` with a negative number reads as the default:
/// the handling Tracks gives a malformed board. The cost is that the title
/// starts a fresh order, which is a few repeated questions; refusing the save
/// would cost the child everything (`AGENTS.md`). A wrong *type* is still a
/// format error, as everywhere else in this file. Every key of the block is
/// optional. Ids in `known` are kept whatever they say, since this build cannot
/// tell a withdrawn title from a later build's.
QuizProgress _readQuiz(Map<String, Object?> raw, String path) {
  final entries = _readMapOf(
    _optMap(raw, 'titles', path),
    _at(path, 'titles'),
    _readQuizTitle,
  );
  return QuizProgress(
    known: _readStringList(raw['known'], _at(path, 'known')).toSet(),
    titles: {
      for (final entry in entries.entries)
        if (_quizTitleFits(entry.value)) entry.key: entry.value,
    },
    mixed: _readQuizMixed(_optMap(raw, 'mixed', path), _at(path, 'mixed')),
    maths: _readQuizMaths(_optMap(raw, 'maths', path), _at(path, 'maths')),
  );
}

QuizTitleProgress _readQuizTitle(Map<String, Object?> raw, String path) =>
    QuizTitleProgress(
      seed: _int(_required(raw, 'seed', path), _at(path, 'seed')),
      next: _int(_required(raw, 'next', path), _at(path, 'next')),
      pool: _int(_required(raw, 'pool', path), _at(path, 'pool')),
      rounds: _optInt(raw, 'rounds', path, 0),
      best: _optInt(raw, 'best', path, 0),
    );

bool _quizTitleFits(QuizTitleProgress entry) =>
    entry.seed >= 0 &&
    entry.next >= 0 &&
    entry.pool >= 0 &&
    entry.rounds >= 0 &&
    entry.best >= 0 &&
    entry.next <= entry.pool;

QuizMixedProgress _readQuizMixed(Map<String, Object?> raw, String path) {
  final rounds = _optInt(raw, 'rounds', path, 0);
  final best = _optInt(raw, 'best', path, 0);
  if (rounds < 0 || best < 0) return const QuizMixedProgress();
  return QuizMixedProgress(rounds: rounds, best: best);
}

/// Reads the Maths settings (`PLAN-quiz-maths.md` §4.4), by the quiz block's
/// rule: a wrong type is a format error, a value of the right type that makes
/// no sense is dropped. An op name this build does not know (a later build's)
/// and a table outside 1 to [quizMathsMaxTable] are dropped, unlike
/// [_enum]'s refusal, because these are settings rather than progress: losing
/// one costs a child a tap. A missing `ops` or `tables` reads as the default,
/// while a present empty list stays empty: the child turned them all off.
QuizMathsProgress _readQuizMaths(Map<String, Object?> raw, String path) {
  final opsPath = _at(path, 'ops');
  final tablesPath = _at(path, 'tables');
  final ops = raw['ops'] == null
      ? QuizMathsProgress.defaultOps
      : {
          for (final name in _readStringList(raw['ops'], opsPath))
            for (final op in QuizMathsOp.values)
              if (op.name == name) op,
        };
  final rawTables = raw['tables'] == null
      ? null
      : _list(raw['tables'], tablesPath);
  final tables = rawTables == null
      ? QuizMathsProgress.defaultTables
      : {
          for (var i = 0; i < rawTables.length; i++)
            if (_int(rawTables[i], '$tablesPath[$i]') case final t
                when t >= 1 && t <= quizMathsMaxTable)
              t,
        };
  final upTo = _optInt(raw, 'upTo', path, QuizMathsProgress.defaultUpTo);
  final rounds = _optInt(raw, 'rounds', path, 0);
  final best = _optInt(raw, 'best', path, 0);
  return QuizMathsProgress(
    ops: ops,
    tables: tables,
    upTo: quizMathsUpToChoices.contains(upTo)
        ? upTo
        : QuizMathsProgress.defaultUpTo,
    rounds: rounds < 0 ? 0 : rounds,
    best: best < 0 ? 0 : best,
  );
}

/// Reads the word game's block by the quiz block's rule: a wrong type is a
/// format error, a value of the right type that makes no sense is dropped
/// (`PLAN-phase-11-words.md` §4.6).
///
/// A band name this build does not know reads as [WordBand.short], which costs
/// a child a tap. A topic entry with a negative number, or with `next` beyond
/// `pool`, is dropped, and that topic starts a fresh order. Topic keys are kept
/// whatever they say.
WordsProgress _readWords(Map<String, Object?> raw, String path) {
  final bandName = raw['band'] == null
      ? null
      : _string(raw['band'], _at(path, 'band'));
  final topics = _readMapOf(
    _optMap(raw, 'topics', path),
    _at(path, 'topics'),
    _readWordTopic,
  );
  return WordsProgress(
    band: WordBand.values.asNameMap()[bandName] ?? WordBand.short,
    surpriseHint: _optBool(raw, 'surpriseHint', path, true),
    topics: {
      for (final entry in topics.entries)
        if (_wordTopicFits(entry.value)) entry.key: entry.value,
    },
  );
}

WordTopicProgress _readWordTopic(Map<String, Object?> raw, String path) =>
    WordTopicProgress(
      seed: _int(_required(raw, 'seed', path), _at(path, 'seed')),
      next: _int(_required(raw, 'next', path), _at(path, 'next')),
      pool: _int(_required(raw, 'pool', path), _at(path, 'pool')),
      found: _optInt(raw, 'found', path, 0),
    );

bool _wordTopicFits(WordTopicProgress entry) =>
    entry.seed >= 0 &&
    entry.next >= 0 &&
    entry.pool >= 0 &&
    entry.found >= 0 &&
    entry.next <= entry.pool;

DailyStreak _readStreak(Map<String, Object?> raw, String path) => DailyStreak(
  current: _optInt(raw, 'current', path, 0),
  best: _optInt(raw, 'best', path, 0),
  lastDayIndex: raw['lastDayIndex'] == null
      ? null
      : _int(raw['lastDayIndex'], _at(path, 'lastDayIndex')),
);

ArcadeProgress _readArcade(Map<String, Object?> raw, String path) =>
    ArcadeProgress(games: _readMapOf(raw, path, _readArcadeGame));

DrawProgress _readDraw(Map<String, Object?> raw, String path) => DrawProgress(
  drawingCount: _optInt(raw, 'drawingCount', path, 0),
  lastDrawingId: raw['lastDrawingId'] == null
      ? null
      : _string(raw['lastDrawingId'], _at(path, 'lastDrawingId')),
  bytesUsed: _optInt(raw, 'bytesUsed', path, 0),
);

ArcadeGameProgress _readArcadeGame(Map<String, Object?> raw, String path) {
  final scoresPath = _at(path, 'highScores');
  final scoresRaw = raw['highScores'] == null
      ? const <Object?>[]
      : _list(raw['highScores'], scoresPath);
  return ArcadeGameProgress(
    highScores: [
      for (var i = 0; i < scoresRaw.length; i++)
        _readHighScore(
          _map(scoresRaw[i], '$scoresPath[$i]'),
          '$scoresPath[$i]',
        ),
    ],
    gamesPlayed: _optInt(raw, 'gamesPlayed', path, 0),
    totalKills: _optInt(raw, 'totalKills', path, 0),
    bestLength: _optInt(raw, 'bestLength', path, 0),
  );
}

HighScore _readHighScore(Map<String, Object?> raw, String path) => HighScore(
  score: _int(_required(raw, 'score', path), _at(path, 'score')),
  wave: _optInt(raw, 'wave', path, 0),
  at: raw['at'] == null ? null : _dateTime(raw['at'], _at(path, 'at')),
  easy: _optBool(raw, 'easy', path, false),
  counting: _optBool(raw, 'counting', path, false),
);

// --- writing ----------------------------------------------------------------

Map<String, Object?> _writeSave(SaveData data) => {
  'schemaVersion': data.schemaVersion,
  'generatorVersion': data.generatorVersion,
  'activeProfileId': data.activeProfileId,
  'settings': _writeSettings(data.settings),
  'profiles': [for (final profile in data.profiles) _writeProfile(profile)],
  'puzzleCache': _sorted(data.puzzleCache, (String value) => value),
};

Map<String, Object?> _writeSettings(AppSettings settings) => {
  'sound': settings.sound,
  'tapSounds': settings.tapSounds,
  'music': settings.music,
  'hapticsLevel': settings.hapticsLevel.name,
  'showTimer': settings.showTimer,
  'theme': settings.theme.name,
  'reduceMotion': settings.reduceMotion,
  'allowPhotoImport': settings.allowPhotoImport,
};

Map<String, Object?> _writeProfile(Profile profile) => {
  'id': profile.id,
  'name': profile.name,
  'avatar': profile.avatar.name,
  'createdAt': _writeDateTime(profile.createdAt),
  'sudoku': _writeSudoku(profile.sudoku),
  'arcade': _sorted(profile.arcade.games, _writeArcadeGame),
  'draw': _writeDraw(profile.draw),
  'tracks': _writeTracks(profile.tracks),
  'quiz': _writeQuiz(profile.quiz),
  'words': _writeWords(profile.words),
  'mistakeFeedback': profile.mistakeFeedback.name,
  'arcadeEasyMode': profile.arcadeEasyMode,
  'arcadeAutoFire': profile.arcadeAutoFire,
  'padSide': profile.padSide.name,
  'snakeCounting': profile.snakeCounting.name,
  'tracksTheme': profile.tracksTheme.name,
};

Map<String, Object?> _writeTracks(TracksProgress tracks) => {
  'solved': _sorted(tracks.solved, _writeSolvedPuzzle),
  'inProgress': _sorted(tracks.inProgress, _writeTracksInProgress),
  'bestTimeMs': _sorted(tracks.bestTimeMs, (int value) => value),
  'bestSolve': _sorted(tracks.bestSolve, _writeSolvedPuzzle),
};

Map<String, Object?> _writeTracksInProgress(TracksInProgress puzzle) => {
  'cells': puzzle.cells,
  'marks': puzzle.marks,
  'elapsedMs': puzzle.elapsedMs,
  'undoStack': puzzle.undoStack,
  'hints': puzzle.hints,
};

Map<String, Object?> _writeQuiz(QuizProgress quiz) => {
  // Sorted so the file does not churn with set order.
  'known': quiz.known.toList()..sort(),
  'titles': _sorted(quiz.titles, _writeQuizTitle),
  'mixed': {'rounds': quiz.mixed.rounds, 'best': quiz.mixed.best},
  'maths': {
    // In enum order and sorted, so the file does not churn with set order.
    'ops': [
      for (final op in QuizMathsOp.values)
        if (quiz.maths.ops.contains(op)) op.name,
    ],
    'tables': quiz.maths.tables.toList()..sort(),
    'upTo': quiz.maths.upTo,
    'rounds': quiz.maths.rounds,
    'best': quiz.maths.best,
  },
};

Map<String, Object?> _writeQuizTitle(QuizTitleProgress title) => {
  'seed': title.seed,
  'next': title.next,
  'pool': title.pool,
  'rounds': title.rounds,
  'best': title.best,
};

Map<String, Object?> _writeWords(WordsProgress words) => {
  'band': words.band.name,
  'surpriseHint': words.surpriseHint,
  'topics': _sorted(words.topics, _writeWordTopic),
};

Map<String, Object?> _writeWordTopic(WordTopicProgress topic) => {
  'seed': topic.seed,
  'next': topic.next,
  'pool': topic.pool,
  'found': topic.found,
};

Map<String, Object?> _writeSudoku(SudokuProgress sudoku) => {
  'solved': _sorted(sudoku.solved, _writeSolvedPuzzle),
  'inProgress': _sorted(sudoku.inProgress, _writePuzzleInProgress),
  'dailyStreak': {
    'current': sudoku.dailyStreak.current,
    'best': sudoku.dailyStreak.best,
    if (sudoku.dailyStreak.lastDayIndex != null)
      'lastDayIndex': sudoku.dailyStreak.lastDayIndex,
  },
  'bestTimeMs': _sorted(sudoku.bestTimeMs, (int value) => value),
  'bestSolve': _sorted(sudoku.bestSolve, _writeSolvedPuzzle),
};

Map<String, Object?> _writeSolvedPuzzle(SolvedPuzzle solved) => {
  'timeMs': solved.timeMs,
  'hints': solved.hints,
  'mistakes': solved.mistakes,
  if (solved.solvedAt != null) 'solvedAt': _writeDateTime(solved.solvedAt!),
  'clean': solved.clean,
};

Map<String, Object?> _writePuzzleInProgress(PuzzleInProgress puzzle) => {
  'grid': puzzle.grid,
  'notes': puzzle.notes,
  'elapsedMs': puzzle.elapsedMs,
  'undoStack': puzzle.undoStack,
  'hints': puzzle.hints,
};

Map<String, Object?> _writeDraw(DrawProgress draw) => {
  'drawingCount': draw.drawingCount,
  if (draw.lastDrawingId != null) 'lastDrawingId': draw.lastDrawingId,
  'bytesUsed': draw.bytesUsed,
};

Map<String, Object?> _writeArcadeGame(ArcadeGameProgress game) => {
  'highScores': [
    for (final score in game.highScores)
      {
        'score': score.score,
        'wave': score.wave,
        if (score.at != null) 'at': _writeDateTime(score.at!),
        'easy': score.easy,
        'counting': score.counting,
      },
  ],
  'gamesPlayed': game.gamesPlayed,
  'totalKills': game.totalKills,
  'bestLength': game.bestLength,
};

/// UTC and ISO-8601, matching the reason `PLAN.md` §3.2 gives for indexing days
/// in UTC: a save moved between timezones must not shift a date.
String _writeDateTime(DateTime value) => value.toUtc().toIso8601String();

Map<String, Object?> _sorted<V extends Object>(
  Map<String, V> source,
  Object? Function(V value) write,
) {
  final keys = source.keys.toList()..sort();
  return {for (final key in keys) key: write(source[key] as V)};
}

// --- typed readers ----------------------------------------------------------

String _at(String path, String key) => path.isEmpty ? key : '$path.$key';

Never _fail(String path, String message) =>
    throw SaveFormatException(message, path);

Object? _required(Map<String, Object?> raw, String key, String path) {
  final value = raw[key];
  if (value == null) _fail(_at(path, key), 'is required');
  return value;
}

Map<String, Object?> _map(Object? value, String path) =>
    value is Map<String, Object?>
    ? value
    : _fail(path, 'expected an object, got ${_typeName(value)}');

List<Object?> _list(Object? value, String path) => value is List<Object?>
    ? value
    : _fail(path, 'expected a list, got ${_typeName(value)}');

String _string(Object? value, String path) => value is String
    ? value
    : _fail(path, 'expected a string, got ${_typeName(value)}');

/// Strict about `bool` rather than accepting `0`, `1`, `"true"`: every one of
/// those means this file was written by something other than [encodeSave], and
/// the interesting question is what, not how to keep going.
bool _bool(Object? value, String path) => value is bool
    ? value
    : _fail(path, 'expected true or false, got ${_typeName(value)}');

/// Rejects `1.0` as well as `"1"`. JSON has one number type, but `jsonDecode`
/// hands back an `int` for anything written without a decimal point, so a
/// `double` here means the value was not an integer when it was written.
int _int(Object? value, String path) => value is int
    ? value
    : _fail(path, 'expected an integer, got ${_typeName(value)}');

DateTime _dateTime(Object? value, String path) {
  final text = _string(value, path);
  final DateTime parsed;
  try {
    parsed = DateTime.parse(text);
  } on FormatException {
    throw SaveFormatException('"$text" is not an ISO-8601 timestamp', path);
  }
  // Normalised rather than rejected when the string carries no zone: the
  // instant is what matters, and the models compare UTC to UTC.
  return parsed.toUtc();
}

T _enum<T extends Enum>(List<T> values, String name, String path) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  // Refused rather than defaulted. A value this build does not know is either a
  // newer save — which `schemaVersion` is supposed to have caught — or a
  // corrupt one, and silently substituting a fox for an unknown avatar hides
  // both.
  _fail(
    path,
    '"$name" is not one of ${values.map((value) => value.name).join(', ')}',
  );
}

/// A missing or null value falls back to [fallback]; a present one of the wrong
/// type is still an error.
Map<String, Object?> _optMap(
  Map<String, Object?> raw,
  String key,
  String path,
) => raw[key] == null ? const {} : _map(raw[key], _at(path, key));

bool _optBool(
  Map<String, Object?> raw,
  String key,
  String path,
  bool fallback,
) => raw[key] == null ? fallback : _bool(raw[key], _at(path, key));

int _optInt(Map<String, Object?> raw, String key, String path, int fallback) =>
    raw[key] == null ? fallback : _int(raw[key], _at(path, key));

Map<String, T> _readMapOf<T>(
  Map<String, Object?> raw,
  String path,
  T Function(Map<String, Object?> raw, String path) read,
) => {
  for (final entry in raw.entries)
    entry.key: read(
      _map(entry.value, _at(path, entry.key)),
      _at(path, entry.key),
    ),
};

Map<String, String> _readStringMap(Map<String, Object?> raw, String path) => {
  for (final entry in raw.entries)
    entry.key: _string(entry.value, _at(path, entry.key)),
};

Map<String, int> _readIntMap(Map<String, Object?> raw, String path) => {
  for (final entry in raw.entries)
    entry.key: _int(entry.value, _at(path, entry.key)),
};

List<String> _readStringList(Object? value, String path) {
  if (value == null) return const [];
  final items = _list(value, path);
  return [
    for (var i = 0; i < items.length; i++) _string(items[i], '$path[$i]'),
  ];
}

/// Names a JSON value's kind for an error message.
///
/// Hand-written rather than `runtimeType`: the analyzer bans `Type.toString()`
/// (`avoid_type_to_string`), and `_InternalLinkedHashMap<String, dynamic>`
/// would not have told a reader anything anyway.
String _typeName(Object? value) => switch (value) {
  null => 'null',
  bool() => 'true or false',
  int() => 'an integer',
  double() => 'a fractional number',
  String() => 'a string',
  List<Object?>() => 'a list',
  Map<String, Object?>() => 'an object',
  _ => 'an unexpected value',
};
