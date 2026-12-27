// Fixtures shared by the storage tests.
//
// [fullSave] populates every field of schema v1, including the ones no code
// writes until phases 3 and 4. That is the point: the round-trip test is only
// evidence that v1 is final if it covers the parts of v1 that are not yet
// exercised by anything else.

import 'package:zibo_games/core/storage/save_data.dart';

/// A save with every field of schema v1 set to a distinguishable value.
SaveData fullSave() => SaveData(
  generatorVersion: 1,
  activeProfileId: 'p2',
  settings: const AppSettings(
    sound: false,
    tapSounds: false,
    music: true,
    hapticsLevel: HapticsLevel.high,
    showTimer: true,
    theme: ThemeChoice.night,
    reduceMotion: true,
    allowPhotoImport: true,
  ),
  profiles: [
    Profile(
      id: 'p1',
      name: 'Ana',
      avatar: AvatarId.fox,
      createdAt: DateTime.utc(2026, 8, 11, 10),
      mistakeFeedback: MistakeFeedback.atCompletion,
      arcadeEasyMode: true,
      arcadeAutoFire: true,
      padSide: PadSide.left,
      snakeCounting: SnakeCounting.twos,
      tracksTheme: TracksTheme.santa,
      // One id no build carries: a players file from a later build must keep it
      // (`PLAN-phase-10-quiz.md` §4.7).
      quiz: const QuizProgress(
        known: {'faraway-tree.faraway-tree', 'someday.unknown-title'},
        titles: {
          'faraway-tree.faraway-tree': QuizTitleProgress(
            seed: 912873,
            next: 14,
            pool: 24,
            rounds: 3,
            best: 9,
          ),
          'dahl.matilda': QuizTitleProgress(
            seed: 40117,
            next: 2,
            pool: 20,
            rounds: 1,
            best: 6,
          ),
        },
        mixed: QuizMixedProgress(rounds: 5, best: 8),
        // Not the defaults, so a round trip that dropped them would show
        // (`PLAN-quiz-maths.md` §4.4).
        maths: QuizMathsProgress(
          ops: {QuizMathsOp.divide, QuizMathsOp.add},
          tables: {12, 3, 7},
          upTo: 100,
          rounds: 4,
          best: 9,
        ),
      ),
      // No field at its default, and one topic no build carries, which has to
      // survive (`PLAN-phase-11-words.md` §4.6).
      words: const WordsProgress(
        band: WordBand.long,
        surpriseHint: false,
        topics: {
          'animals:short': WordTopicProgress(
            seed: 912873,
            next: 4,
            pool: 12,
            found: 7,
          ),
          'someday-topic:medium': WordTopicProgress(
            seed: 40117,
            next: 2,
            pool: 20,
            found: 1,
          ),
        },
      ),
      sudoku: SudokuProgress(
        solved: {
          'sudoku:9x9:easy:0': SolvedPuzzle(
            timeMs: 244000,
            mistakes: 2,
            solvedAt: DateTime.utc(2026, 8, 11, 10, 30),
            clean: true,
          ),
          'sudoku:6x6:easy:3': const SolvedPuzzle(timeMs: 61000, hints: 1),
        },
        inProgress: const {
          'sudoku:9x9:hard:12': PuzzleInProgress(
            grid: '53..7....6..195...',
            notes: '1,2|3|',
            elapsedMs: 90000,
            undoStack: ['r0c0=5', 'r0c1=3'],
            hints: 1,
          ),
        },
        dailyStreak: const DailyStreak(current: 4, best: 11, lastDayIndex: 223),
        bestTimeMs: const {'9x9:easy': 180000, '9x9:medium': 402000},
        bestSolve: {
          '9x9:easy': SolvedPuzzle(
            timeMs: 180000,
            hints: 2,
            mistakes: 1,
            solvedAt: DateTime.utc(2026, 8, 10, 8, 15),
          ),
        },
      ),
      arcade: ArcadeProgress(
        games: {
          'invaders': ArcadeGameProgress(
            highScores: [
              HighScore(score: 15400, wave: 7, at: DateTime.utc(2026, 8, 10)),
              const HighScore(score: 9000, wave: 4),
              const HighScore(score: 6200, wave: 5, easy: true),
            ],
            gamesPlayed: 22,
            totalKills: 3110,
          ),
          'snake': ArcadeGameProgress(
            highScores: [
              HighScore(
                score: 320,
                at: DateTime.utc(2026, 8, 9),
                counting: true,
              ),
              const HighScore(score: 180, easy: true, counting: true),
            ],
            gamesPlayed: 14,
            totalKills: 96,
            bestLength: 24,
          ),
        },
      ),
      draw: const DrawProgress(
        drawingCount: 7,
        lastDrawingId: 'd7',
        bytesUsed: 4820112,
      ),
      tracks: TracksProgress(
        solved: {
          'tracks:5x5:easy:2': SolvedPuzzle(
            timeMs: 52000,
            mistakes: 1,
            solvedAt: DateTime.utc(2026, 8, 13, 16, 5),
            clean: true,
          ),
          'tracks:7x7:medium:9': const SolvedPuzzle(timeMs: 188000, hints: 2),
        },
        inProgress: const {
          // Row 2's west port only, so the board is partial but valid: it
          // passes every structural check the codec makes.
          'tracks:5x5:easy:4': TracksInProgress(
            cells: '0000000000800000000000000',
            marks: '0000000000000001000000000',
            elapsedMs: 31000,
            undoStack: ['+r2c0:8'],
            hints: 1,
          ),
        },
        bestTimeMs: {'5x5:easy': 52000},
        bestSolve: {
          '5x5:easy': SolvedPuzzle(
            timeMs: 52000,
            mistakes: 1,
            solvedAt: DateTime.utc(2026, 8, 13, 16, 5),
          ),
        },
      ),
    ),
    Profile(
      id: 'p2',
      name: 'Bo',
      avatar: AvatarId.owl,
      createdAt: DateTime.utc(2026, 8, 12, 9, 15),
    ),
  ],
  puzzleCache: const {'sudoku:9x9:hard:12': '53..7....6..195...'},
);

/// `PLAN.md` §5.2's example document, with its `"…"` placeholders filled in and
/// nothing else changed but the line the longest of them no longer fits on.
/// The plan elides four values — two timestamps, the in-progress board, and the
/// two halves of the cached record — and each is filled with something of the
/// right shape.
///
/// Short of the 81 characters a real 9x9 record holds on each side of the `|`,
/// as the plan's own example is: the codec stores the value as an opaque string
/// and never parses it (`PLAN-phase-3.md` §4.1), so a full-length one would be
/// seventy more characters proving the same thing.
const String planExampleJson = '''
{
  "schemaVersion": 1,
  "generatorVersion": 1,
  "activeProfileId": "p1",
  "settings": {
    "sound": true, "music": false, "hapticsLevel": "low",
    "showTimer": false, "theme": "day", "reduceMotion": false
  },
  "profiles": [{
    "id": "p1", "name": "Ana", "avatar": "fox", "createdAt": "2026-08-11T10:00:00Z",
    "mistakeFeedback": "atCompletion",
    "arcadeEasyMode": true, "arcadeAutoFire": true, "padSide": "left",
    "sudoku": {
      "solved": {
        "sudoku:9x9:easy:0": { "timeMs": 244000, "hints": 0, "mistakes": 2,
                               "solvedAt": "2026-08-11T10:30:00Z", "clean": true },
        "sudoku:6x6:easy:3": { "timeMs": 61000, "hints": 1, "mistakes": 0, "clean": false }
      },
      "inProgress": {
        "sudoku:9x9:hard:12": { "grid": "53..7....", "notes": "1,2|3|",
                                "elapsedMs": 90000, "undoStack": [], "hints": 1 }
      },
      "dailyStreak": { "current": 4, "best": 11, "lastDayIndex": 223 },
      "bestTimeMs": { "9x9:easy": 180000, "9x9:medium": 402000 }
    },
    "arcade": {
      "invaders": { "highScores": [{ "score": 15400, "wave": 7,
                                     "at": "2026-08-10T00:00:00Z", "easy": false },
                                   { "score": 6200, "wave": 5, "easy": true }],
                    "gamesPlayed": 22, "totalKills": 3110 }
    }
  }],
  "puzzleCache": { "sudoku:9x9:hard:12": "53..7....|534678912" }
}
''';

/// The smallest document [decodeSave] accepts: the version, one profile, and
/// the pointer to it. Everything else has to fall back to a default.
const String minimalSaveJson = '''
{
  "schemaVersion": 1,
  "activeProfileId": "p1",
  "profiles": [
    { "id": "p1", "name": "Player 1", "avatar": "fox",
      "createdAt": "2026-08-11T10:00:00Z" }
  ]
}
''';

/// The exact output of `encodeSave(fullSave())`, pretty-printed, as `fullSave()`
/// stood on main before Tracks' save fields (`PLAN-phase-9-tracks.md` §6, PR 4),
/// frozen as text so that a later change to [fullSave] cannot quietly move it.
///
/// It stands for a real file written by a build that predates Tracks: no
/// `tracks` block and no `tracksTheme` on either profile.
const String preTracksSaveJson = '''
{
  "schemaVersion": 1,
  "generatorVersion": 1,
  "activeProfileId": "p2",
  "settings": {
    "sound": false,
    "music": true,
    "hapticsLevel": "high",
    "showTimer": true,
    "theme": "night",
    "reduceMotion": true,
    "allowPhotoImport": true
  },
  "profiles": [
    {
      "id": "p1",
      "name": "Ana",
      "avatar": "fox",
      "createdAt": "2026-08-11T10:00:00.000Z",
      "sudoku": {
        "solved": {
          "sudoku:6x6:easy:3": {
            "timeMs": 61000,
            "hints": 1,
            "mistakes": 0,
            "clean": false
          },
          "sudoku:9x9:easy:0": {
            "timeMs": 244000,
            "hints": 0,
            "mistakes": 2,
            "solvedAt": "2026-08-11T10:30:00.000Z",
            "clean": true
          }
        },
        "inProgress": {
          "sudoku:9x9:hard:12": {
            "grid": "53..7....6..195...",
            "notes": "1,2|3|",
            "elapsedMs": 90000,
            "undoStack": [
              "r0c0=5",
              "r0c1=3"
            ],
            "hints": 1
          }
        },
        "dailyStreak": {
          "current": 4,
          "best": 11,
          "lastDayIndex": 223
        },
        "bestTimeMs": {
          "9x9:easy": 180000,
          "9x9:medium": 402000
        }
      },
      "arcade": {
        "invaders": {
          "highScores": [
            {
              "score": 15400,
              "wave": 7,
              "at": "2026-08-10T00:00:00.000Z",
              "easy": false,
              "counting": false
            },
            {
              "score": 9000,
              "wave": 4,
              "easy": false,
              "counting": false
            },
            {
              "score": 6200,
              "wave": 5,
              "easy": true,
              "counting": false
            }
          ],
          "gamesPlayed": 22,
          "totalKills": 3110,
          "bestLength": 0
        },
        "snake": {
          "highScores": [
            {
              "score": 320,
              "wave": 0,
              "at": "2026-08-09T00:00:00.000Z",
              "easy": false,
              "counting": true
            },
            {
              "score": 180,
              "wave": 0,
              "easy": true,
              "counting": true
            }
          ],
          "gamesPlayed": 14,
          "totalKills": 96,
          "bestLength": 24
        }
      },
      "draw": {
        "drawingCount": 7,
        "lastDrawingId": "d7",
        "bytesUsed": 4820112
      },
      "mistakeFeedback": "atCompletion",
      "arcadeEasyMode": true,
      "arcadeAutoFire": true,
      "padSide": "left",
      "snakeCounting": "twos"
    },
    {
      "id": "p2",
      "name": "Bo",
      "avatar": "owl",
      "createdAt": "2026-08-12T09:15:00.000Z",
      "sudoku": {
        "solved": {},
        "inProgress": {},
        "dailyStreak": {
          "current": 0,
          "best": 0
        },
        "bestTimeMs": {}
      },
      "arcade": {},
      "draw": {
        "drawingCount": 0,
        "bytesUsed": 0
      },
      "mistakeFeedback": "immediate",
      "arcadeEasyMode": false,
      "arcadeAutoFire": false,
      "padSide": "right",
      "snakeCounting": "ones"
    }
  ],
  "puzzleCache": {
    "sudoku:9x9:hard:12": "53..7....6..195..."
  }
}''';

/// The exact output of `encodeSave(fullSave())`, pretty-printed, as `fullSave()`
/// stood on main before the quiz's save field (`PLAN-phase-10-quiz.md` §6,
/// PR 4), frozen as text so that a later change to [fullSave] cannot quietly
/// move it.
///
/// It stands for a real file written by a build that predates the quiz: no
/// `quiz` block on either profile, but Tracks' fields present.
const String preQuizSaveJson = '''
{
  "schemaVersion": 1,
  "generatorVersion": 1,
  "activeProfileId": "p2",
  "settings": {
    "sound": false,
    "music": true,
    "hapticsLevel": "high",
    "showTimer": true,
    "theme": "night",
    "reduceMotion": true,
    "allowPhotoImport": true
  },
  "profiles": [
    {
      "id": "p1",
      "name": "Ana",
      "avatar": "fox",
      "createdAt": "2026-08-11T10:00:00.000Z",
      "sudoku": {
        "solved": {
          "sudoku:6x6:easy:3": {
            "timeMs": 61000,
            "hints": 1,
            "mistakes": 0,
            "clean": false
          },
          "sudoku:9x9:easy:0": {
            "timeMs": 244000,
            "hints": 0,
            "mistakes": 2,
            "solvedAt": "2026-08-11T10:30:00.000Z",
            "clean": true
          }
        },
        "inProgress": {
          "sudoku:9x9:hard:12": {
            "grid": "53..7....6..195...",
            "notes": "1,2|3|",
            "elapsedMs": 90000,
            "undoStack": [
              "r0c0=5",
              "r0c1=3"
            ],
            "hints": 1
          }
        },
        "dailyStreak": {
          "current": 4,
          "best": 11,
          "lastDayIndex": 223
        },
        "bestTimeMs": {
          "9x9:easy": 180000,
          "9x9:medium": 402000
        },
        "bestSolve": {
          "9x9:easy": {
            "timeMs": 180000,
            "hints": 2,
            "mistakes": 1,
            "solvedAt": "2026-08-10T08:15:00.000Z",
            "clean": false
          }
        }
      },
      "arcade": {
        "invaders": {
          "highScores": [
            {
              "score": 15400,
              "wave": 7,
              "at": "2026-08-10T00:00:00.000Z",
              "easy": false,
              "counting": false
            },
            {
              "score": 9000,
              "wave": 4,
              "easy": false,
              "counting": false
            },
            {
              "score": 6200,
              "wave": 5,
              "easy": true,
              "counting": false
            }
          ],
          "gamesPlayed": 22,
          "totalKills": 3110,
          "bestLength": 0
        },
        "snake": {
          "highScores": [
            {
              "score": 320,
              "wave": 0,
              "at": "2026-08-09T00:00:00.000Z",
              "easy": false,
              "counting": true
            },
            {
              "score": 180,
              "wave": 0,
              "easy": true,
              "counting": true
            }
          ],
          "gamesPlayed": 14,
          "totalKills": 96,
          "bestLength": 24
        }
      },
      "draw": {
        "drawingCount": 7,
        "lastDrawingId": "d7",
        "bytesUsed": 4820112
      },
      "tracks": {
        "solved": {
          "tracks:5x5:easy:2": {
            "timeMs": 52000,
            "hints": 0,
            "mistakes": 1,
            "solvedAt": "2026-08-13T16:05:00.000Z",
            "clean": true
          },
          "tracks:7x7:medium:9": {
            "timeMs": 188000,
            "hints": 2,
            "mistakes": 0,
            "clean": false
          }
        },
        "inProgress": {
          "tracks:5x5:easy:4": {
            "cells": "0000000000800000000000000",
            "marks": "0000000000000001000000000",
            "elapsedMs": 31000,
            "undoStack": [
              "+r2c0:8"
            ],
            "hints": 1
          }
        },
        "bestTimeMs": {
          "5x5:easy": 52000
        },
        "bestSolve": {
          "5x5:easy": {
            "timeMs": 52000,
            "hints": 0,
            "mistakes": 1,
            "solvedAt": "2026-08-13T16:05:00.000Z",
            "clean": false
          }
        }
      },
      "mistakeFeedback": "atCompletion",
      "arcadeEasyMode": true,
      "arcadeAutoFire": true,
      "padSide": "left",
      "snakeCounting": "twos",
      "tracksTheme": "santa"
    },
    {
      "id": "p2",
      "name": "Bo",
      "avatar": "owl",
      "createdAt": "2026-08-12T09:15:00.000Z",
      "sudoku": {
        "solved": {},
        "inProgress": {},
        "dailyStreak": {
          "current": 0,
          "best": 0
        },
        "bestTimeMs": {},
        "bestSolve": {}
      },
      "arcade": {},
      "draw": {
        "drawingCount": 0,
        "bytesUsed": 0
      },
      "tracks": {
        "solved": {},
        "inProgress": {},
        "bestTimeMs": {},
        "bestSolve": {}
      },
      "mistakeFeedback": "immediate",
      "arcadeEasyMode": false,
      "arcadeAutoFire": false,
      "padSide": "right",
      "snakeCounting": "ones",
      "tracksTheme": "train"
    }
  ],
  "puzzleCache": {
    "sudoku:9x9:hard:12": "53..7....6..195..."
  }
}''';

/// The exact output of `encodeSave(fullSave())`, pretty-printed, as `fullSave()`
/// stood on main before the quiz's maths settings (`PLAN-quiz-maths.md` §4.4),
/// frozen as text so that a later change to [fullSave] cannot quietly move it.
///
/// It stands for a real file written by a build that predates Maths: a `quiz`
/// block with no `maths` key.
const String preMathsSaveJson = '''
{
  "schemaVersion": 1,
  "generatorVersion": 1,
  "activeProfileId": "p2",
  "settings": {
    "sound": false,
    "music": true,
    "hapticsLevel": "high",
    "showTimer": true,
    "theme": "night",
    "reduceMotion": true,
    "allowPhotoImport": true
  },
  "profiles": [
    {
      "id": "p1",
      "name": "Ana",
      "avatar": "fox",
      "createdAt": "2026-08-11T10:00:00.000Z",
      "sudoku": {
        "solved": {
          "sudoku:6x6:easy:3": {
            "timeMs": 61000,
            "hints": 1,
            "mistakes": 0,
            "clean": false
          },
          "sudoku:9x9:easy:0": {
            "timeMs": 244000,
            "hints": 0,
            "mistakes": 2,
            "solvedAt": "2026-08-11T10:30:00.000Z",
            "clean": true
          }
        },
        "inProgress": {
          "sudoku:9x9:hard:12": {
            "grid": "53..7....6..195...",
            "notes": "1,2|3|",
            "elapsedMs": 90000,
            "undoStack": [
              "r0c0=5",
              "r0c1=3"
            ],
            "hints": 1
          }
        },
        "dailyStreak": {
          "current": 4,
          "best": 11,
          "lastDayIndex": 223
        },
        "bestTimeMs": {
          "9x9:easy": 180000,
          "9x9:medium": 402000
        },
        "bestSolve": {
          "9x9:easy": {
            "timeMs": 180000,
            "hints": 2,
            "mistakes": 1,
            "solvedAt": "2026-08-10T08:15:00.000Z",
            "clean": false
          }
        }
      },
      "arcade": {
        "invaders": {
          "highScores": [
            {
              "score": 15400,
              "wave": 7,
              "at": "2026-08-10T00:00:00.000Z",
              "easy": false,
              "counting": false
            },
            {
              "score": 9000,
              "wave": 4,
              "easy": false,
              "counting": false
            },
            {
              "score": 6200,
              "wave": 5,
              "easy": true,
              "counting": false
            }
          ],
          "gamesPlayed": 22,
          "totalKills": 3110,
          "bestLength": 0
        },
        "snake": {
          "highScores": [
            {
              "score": 320,
              "wave": 0,
              "at": "2026-08-09T00:00:00.000Z",
              "easy": false,
              "counting": true
            },
            {
              "score": 180,
              "wave": 0,
              "easy": true,
              "counting": true
            }
          ],
          "gamesPlayed": 14,
          "totalKills": 96,
          "bestLength": 24
        }
      },
      "draw": {
        "drawingCount": 7,
        "lastDrawingId": "d7",
        "bytesUsed": 4820112
      },
      "tracks": {
        "solved": {
          "tracks:5x5:easy:2": {
            "timeMs": 52000,
            "hints": 0,
            "mistakes": 1,
            "solvedAt": "2026-08-13T16:05:00.000Z",
            "clean": true
          },
          "tracks:7x7:medium:9": {
            "timeMs": 188000,
            "hints": 2,
            "mistakes": 0,
            "clean": false
          }
        },
        "inProgress": {
          "tracks:5x5:easy:4": {
            "cells": "0000000000800000000000000",
            "marks": "0000000000000001000000000",
            "elapsedMs": 31000,
            "undoStack": [
              "+r2c0:8"
            ],
            "hints": 1
          }
        },
        "bestTimeMs": {
          "5x5:easy": 52000
        },
        "bestSolve": {
          "5x5:easy": {
            "timeMs": 52000,
            "hints": 0,
            "mistakes": 1,
            "solvedAt": "2026-08-13T16:05:00.000Z",
            "clean": false
          }
        }
      },
      "quiz": {
        "known": [
          "faraway-tree.faraway-tree",
          "someday.unknown-title"
        ],
        "titles": {
          "dahl.matilda": {
            "seed": 40117,
            "next": 2,
            "pool": 20,
            "rounds": 1,
            "best": 6
          },
          "faraway-tree.faraway-tree": {
            "seed": 912873,
            "next": 14,
            "pool": 24,
            "rounds": 3,
            "best": 9
          }
        },
        "mixed": {
          "rounds": 5,
          "best": 8
        }
      },
      "mistakeFeedback": "atCompletion",
      "arcadeEasyMode": true,
      "arcadeAutoFire": true,
      "padSide": "left",
      "snakeCounting": "twos",
      "tracksTheme": "santa"
    },
    {
      "id": "p2",
      "name": "Bo",
      "avatar": "owl",
      "createdAt": "2026-08-12T09:15:00.000Z",
      "sudoku": {
        "solved": {},
        "inProgress": {},
        "dailyStreak": {
          "current": 0,
          "best": 0
        },
        "bestTimeMs": {},
        "bestSolve": {}
      },
      "arcade": {},
      "draw": {
        "drawingCount": 0,
        "bytesUsed": 0
      },
      "tracks": {
        "solved": {},
        "inProgress": {},
        "bestTimeMs": {},
        "bestSolve": {}
      },
      "quiz": {
        "known": [],
        "titles": {},
        "mixed": {
          "rounds": 0,
          "best": 0
        }
      },
      "mistakeFeedback": "immediate",
      "arcadeEasyMode": false,
      "arcadeAutoFire": false,
      "padSide": "right",
      "snakeCounting": "ones",
      "tracksTheme": "train"
    }
  ],
  "puzzleCache": {
    "sudoku:9x9:hard:12": "53..7....6..195..."
  }
}''';

/// The exact output of `encodeSave(fullSave())`, pretty-printed, as `fullSave()`
/// stood on main before the word game's save field (`PLAN-phase-11-words.md`
/// §6, PR 2), frozen as text so that a later change to [fullSave] cannot
/// quietly move it.
///
/// It stands for a real file written by a build that predates the word game: no
/// `words` block on either profile.
const String preWordsSaveJson = '''
{
  "schemaVersion": 1,
  "generatorVersion": 1,
  "activeProfileId": "p2",
  "settings": {
    "sound": false,
    "music": true,
    "hapticsLevel": "high",
    "showTimer": true,
    "theme": "night",
    "reduceMotion": true,
    "allowPhotoImport": true
  },
  "profiles": [
    {
      "id": "p1",
      "name": "Ana",
      "avatar": "fox",
      "createdAt": "2026-08-11T10:00:00.000Z",
      "sudoku": {
        "solved": {
          "sudoku:6x6:easy:3": {
            "timeMs": 61000,
            "hints": 1,
            "mistakes": 0,
            "clean": false
          },
          "sudoku:9x9:easy:0": {
            "timeMs": 244000,
            "hints": 0,
            "mistakes": 2,
            "solvedAt": "2026-08-11T10:30:00.000Z",
            "clean": true
          }
        },
        "inProgress": {
          "sudoku:9x9:hard:12": {
            "grid": "53..7....6..195...",
            "notes": "1,2|3|",
            "elapsedMs": 90000,
            "undoStack": [
              "r0c0=5",
              "r0c1=3"
            ],
            "hints": 1
          }
        },
        "dailyStreak": {
          "current": 4,
          "best": 11,
          "lastDayIndex": 223
        },
        "bestTimeMs": {
          "9x9:easy": 180000,
          "9x9:medium": 402000
        },
        "bestSolve": {
          "9x9:easy": {
            "timeMs": 180000,
            "hints": 2,
            "mistakes": 1,
            "solvedAt": "2026-08-10T08:15:00.000Z",
            "clean": false
          }
        }
      },
      "arcade": {
        "invaders": {
          "highScores": [
            {
              "score": 15400,
              "wave": 7,
              "at": "2026-08-10T00:00:00.000Z",
              "easy": false,
              "counting": false
            },
            {
              "score": 9000,
              "wave": 4,
              "easy": false,
              "counting": false
            },
            {
              "score": 6200,
              "wave": 5,
              "easy": true,
              "counting": false
            }
          ],
          "gamesPlayed": 22,
          "totalKills": 3110,
          "bestLength": 0
        },
        "snake": {
          "highScores": [
            {
              "score": 320,
              "wave": 0,
              "at": "2026-08-09T00:00:00.000Z",
              "easy": false,
              "counting": true
            },
            {
              "score": 180,
              "wave": 0,
              "easy": true,
              "counting": true
            }
          ],
          "gamesPlayed": 14,
          "totalKills": 96,
          "bestLength": 24
        }
      },
      "draw": {
        "drawingCount": 7,
        "lastDrawingId": "d7",
        "bytesUsed": 4820112
      },
      "tracks": {
        "solved": {
          "tracks:5x5:easy:2": {
            "timeMs": 52000,
            "hints": 0,
            "mistakes": 1,
            "solvedAt": "2026-08-13T16:05:00.000Z",
            "clean": true
          },
          "tracks:7x7:medium:9": {
            "timeMs": 188000,
            "hints": 2,
            "mistakes": 0,
            "clean": false
          }
        },
        "inProgress": {
          "tracks:5x5:easy:4": {
            "cells": "0000000000800000000000000",
            "marks": "0000000000000001000000000",
            "elapsedMs": 31000,
            "undoStack": [
              "+r2c0:8"
            ],
            "hints": 1
          }
        },
        "bestTimeMs": {
          "5x5:easy": 52000
        },
        "bestSolve": {
          "5x5:easy": {
            "timeMs": 52000,
            "hints": 0,
            "mistakes": 1,
            "solvedAt": "2026-08-13T16:05:00.000Z",
            "clean": false
          }
        }
      },
      "quiz": {
        "known": [
          "faraway-tree.faraway-tree",
          "someday.unknown-title"
        ],
        "titles": {
          "dahl.matilda": {
            "seed": 40117,
            "next": 2,
            "pool": 20,
            "rounds": 1,
            "best": 6
          },
          "faraway-tree.faraway-tree": {
            "seed": 912873,
            "next": 14,
            "pool": 24,
            "rounds": 3,
            "best": 9
          }
        },
        "mixed": {
          "rounds": 5,
          "best": 8
        },
        "maths": {
          "ops": [
            "add",
            "divide"
          ],
          "tables": [
            3,
            7,
            12
          ],
          "upTo": 100,
          "rounds": 4,
          "best": 9
        }
      },
      "mistakeFeedback": "atCompletion",
      "arcadeEasyMode": true,
      "arcadeAutoFire": true,
      "padSide": "left",
      "snakeCounting": "twos",
      "tracksTheme": "santa"
    },
    {
      "id": "p2",
      "name": "Bo",
      "avatar": "owl",
      "createdAt": "2026-08-12T09:15:00.000Z",
      "sudoku": {
        "solved": {},
        "inProgress": {},
        "dailyStreak": {
          "current": 0,
          "best": 0
        },
        "bestTimeMs": {},
        "bestSolve": {}
      },
      "arcade": {},
      "draw": {
        "drawingCount": 0,
        "bytesUsed": 0
      },
      "tracks": {
        "solved": {},
        "inProgress": {},
        "bestTimeMs": {},
        "bestSolve": {}
      },
      "quiz": {
        "known": [],
        "titles": {},
        "mixed": {
          "rounds": 0,
          "best": 0
        },
        "maths": {
          "ops": [
            "add",
            "subtract"
          ],
          "tables": [
            2,
            5,
            10
          ],
          "upTo": 10,
          "rounds": 0,
          "best": 0
        }
      },
      "mistakeFeedback": "immediate",
      "arcadeEasyMode": false,
      "arcadeAutoFire": false,
      "padSide": "right",
      "snakeCounting": "ones",
      "tracksTheme": "train"
    }
  ],
  "puzzleCache": {
    "sudoku:9x9:hard:12": "53..7....6..195..."
  }
}
''';
