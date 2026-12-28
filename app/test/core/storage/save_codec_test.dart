// The codec's tests. Schema v1 has to be right before anything writes a file
// with it (PLAN-phase-1.md §3): once a save has shipped, a mistake here costs a
// migration rather than an edit.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:puzzle_engine/puzzle_engine.dart' as engine;
import 'package:zibo_games/core/storage/save_codec.dart';
import 'package:zibo_games/core/storage/save_data.dart';

import 'save_fixtures.dart';

void main() {
  group('round trip', () {
    test('a save with every field survives encode and decode', () {
      final original = fullSave();

      expect(decodeSave(encodeSave(original)), original);
    });

    test('encode is stable across a decode', () {
      // The PR's done-criterion: encode → decode → encode is byte-identical, so
      // rewriting an unchanged save cannot rewrite the file differently.
      final once = encodeSave(fullSave());

      expect(encodeSave(decodeSave(once)), once);
    });

    test('data-named keys are written in sorted order', () {
      // Two saves built by inserting the same puzzles in opposite orders are
      // the same save, so they must produce the same bytes — otherwise the
      // store would rewrite the file after a no-op mutation.
      SaveData withSolvedOrder(List<String> ids) => SaveData(
        activeProfileId: 'p1',
        profiles: [
          Profile(
            id: 'p1',
            name: 'Ana',
            avatar: AvatarId.fox,
            createdAt: DateTime.utc(2026),
            sudoku: SudokuProgress(
              solved: {for (final id in ids) id: const SolvedPuzzle(timeMs: 1)},
            ),
          ),
        ],
      );

      expect(
        encodeSave(withSolvedOrder(['b', 'a', 'c'])),
        encodeSave(withSolvedOrder(['c', 'b', 'a'])),
      );
      expect(encodeSave(withSolvedOrder(['b', 'a'])), contains('"a":'));
    });

    test('an empty save round trips', () {
      final empty = SaveData.initial(createdAt: DateTime.utc(2026, 8, 11));

      expect(decodeSave(encodeSave(empty)), empty);
    });

    // The PR's done-criterion (`PLAN-phase-4.md` §6, PR 1): two easy scores,
    // three normal ones and all three profile options, still schema v1.
    test(
      'two easy scores, three normal ones and every arcade option round trip',
      () {
        final save = SaveData(
          activeProfileId: 'p1',
          profiles: [
            Profile(
              id: 'p1',
              name: 'Ana',
              avatar: AvatarId.fox,
              createdAt: DateTime.utc(2026),
              arcadeEasyMode: true,
              arcadeAutoFire: true,
              padSide: PadSide.left,
              arcade: ArcadeProgress(
                games: {
                  'invaders': ArcadeGameProgress(
                    highScores: const [
                      HighScore(score: 500, easy: true),
                      HighScore(score: 400, easy: true),
                      HighScore(score: 900),
                      HighScore(score: 800),
                      HighScore(score: 700),
                    ],
                    gamesPlayed: 6,
                    totalKills: 240,
                  ),
                },
              ),
            ),
          ],
        );

        final decoded = decodeSave(encodeSave(save));

        expect(decoded, save);
        expect(decoded.schemaVersion, currentSchemaVersion);
      },
    );

    // The PR's own done-criterion (`PLAN-phase-7-snake.md` §6, PR 1): all four
    // `(easy, counting)` high-score tables, a `bestLength` and a non-default
    // `snakeCounting` round trip without moving the schema.
    test('four snake high-score tables, a bestLength and a non-default '
        'snakeCounting round trip', () {
      final save = SaveData(
        activeProfileId: 'p1',
        profiles: [
          Profile(
            id: 'p1',
            name: 'Ana',
            avatar: AvatarId.fox,
            createdAt: DateTime.utc(2026),
            snakeCounting: SnakeCounting.off,
            arcade: ArcadeProgress(
              games: {
                'snake': const ArcadeGameProgress(
                  highScores: [
                    HighScore(score: 900),
                    HighScore(score: 800, easy: true),
                    HighScore(score: 700, counting: true),
                    HighScore(score: 600, easy: true, counting: true),
                  ],
                  gamesPlayed: 9,
                  totalKills: 41,
                  bestLength: 24,
                ),
              },
            ),
          ),
        ],
      );

      final decoded = decodeSave(encodeSave(save));

      expect(decoded, save);
      expect(decoded.schemaVersion, currentSchemaVersion);
    });

    // PR 4's own round trip (`PLAN-phase-9-tracks.md` §6): a non-default skin,
    // solved and in-progress puzzles and a best time go through the codec
    // without moving the schema.
    test('a non-default tracksTheme, solved, in-progress and best times round '
        'trip', () {
      final save = SaveData(
        activeProfileId: 'p1',
        profiles: [
          Profile(
            id: 'p1',
            name: 'Ana',
            avatar: AvatarId.fox,
            createdAt: DateTime.utc(2026),
            tracksTheme: TracksTheme.water,
            tracks: TracksProgress(
              solved: {
                'tracks:7x7:easy:0': SolvedPuzzle(
                  timeMs: 61000,
                  mistakes: 1,
                  solvedAt: DateTime.utc(2026, 8, 11, 10, 30),
                  clean: true,
                ),
              },
              inProgress: const {
                'tracks:5x5:easy:2': TracksInProgress(
                  cells: _validBoard,
                  marks: '0100000000000000000000001',
                  elapsedMs: 90000,
                  undoStack: ['+r2c0:a', '-r3c1'],
                  hints: 1,
                ),
              },
              bestTimeMs: const {'7x7:easy': 61000},
            ),
          ),
        ],
      );

      final decoded = decodeSave(encodeSave(save));

      expect(decoded, save);
      expect(decoded.schemaVersion, currentSchemaVersion);
    });
  });

  group('bestSolve', () {
    final solve = SolvedPuzzle(
      timeMs: 61000,
      hints: 2,
      mistakes: 1,
      solvedAt: DateTime.utc(2026, 8, 11, 10, 30),
    );

    SaveData saveWith({SudokuProgress? sudoku, TracksProgress? tracks}) =>
        SaveData(
          activeProfileId: 'p1',
          profiles: [
            Profile(
              id: 'p1',
              name: 'Ana',
              avatar: AvatarId.fox,
              createdAt: DateTime.utc(2026),
              sudoku: sudoku ?? const SudokuProgress(),
              tracks: tracks ?? const TracksProgress(),
            ),
          ],
        );

    /// [save] encoded, with [change] applied to the first profile's JSON.
    String edited(SaveData save, void Function(Map<String, Object?>) change) {
      final json = jsonDecode(encodeSave(save)) as Map<String, Object?>;
      change(
        (json['profiles']! as List<Object?>).first! as Map<String, Object?>,
      );
      return jsonEncode(json);
    }

    test('round trips for Sudoku and for Tracks', () {
      final save = saveWith(
        sudoku: SudokuProgress(
          bestTimeMs: const {'9x9:easy': 61000},
          bestSolve: {'9x9:easy': solve},
        ),
        tracks: TracksProgress(
          bestTimeMs: const {'7x7:easy': 61000},
          bestSolve: {'7x7:easy': solve},
        ),
      );

      final decoded = decodeSave(encodeSave(save));

      expect(decoded, save);
      expect(decoded.activeProfile.sudoku.bestSolve['9x9:easy'], solve);
      expect(decoded.activeProfile.tracks.bestSolve['7x7:easy'], solve);
    });

    test('a file without bestSolve decodes to empty and keeps its times', () {
      final save = saveWith(
        sudoku: SudokuProgress(
          bestTimeMs: const {'9x9:easy': 61000},
          bestSolve: {'9x9:easy': solve},
        ),
        tracks: TracksProgress(
          bestTimeMs: const {'7x7:easy': 61000},
          bestSolve: {'7x7:easy': solve},
        ),
      );
      final stripped = edited(save, (profile) {
        (profile['sudoku']! as Map<String, Object?>).remove('bestSolve');
        (profile['tracks']! as Map<String, Object?>).remove('bestSolve');
      });

      final profile = decodeSave(stripped).activeProfile;

      expect(profile.sudoku.bestSolve, isEmpty);
      expect(profile.tracks.bestSolve, isEmpty);
      expect(profile.sudoku.bestTimeMs, {'9x9:easy': 61000});
      expect(profile.tracks.bestTimeMs, {'7x7:easy': 61000});
      expect(profile.sudoku.bestSolveFor('9x9:easy'), isNull);
    });

    test('the plan example and the minimal file decode with it empty', () {
      for (final json in [planExampleJson, minimalSaveJson]) {
        final profile = decodeSave(json).activeProfile;

        expect(profile.sudoku.bestSolve, isEmpty);
        expect(profile.tracks.bestSolve, isEmpty);
      }
    });

    test('a wrong type is refused and names its path', () {
      for (final game in ['sudoku', 'tracks']) {
        for (final (bad, path) in <(Object, String)>[
          ({'9x9:easy': 5}, 'profiles[0].$game.bestSolve.9x9:easy'),
          (<Object>[], 'profiles[0].$game.bestSolve'),
        ]) {
          final json = edited(saveWith(), (profile) {
            (profile[game]! as Map<String, Object?>)['bestSolve'] = bad;
          });

          expect(
            () => decodeSave(json),
            throwsA(
              isA<SaveFormatException>().having((e) => e.path, 'path', path),
            ),
            reason: '$game: $bad',
          );
        }
      }
    });

    test('a solve inside it with a wrong field type names that field', () {
      final json = edited(saveWith(), (profile) {
        (profile['sudoku']! as Map<String, Object?>)['bestSolve'] = {
          '9x9:easy': {'timeMs': 'fast'},
        };
      });

      expect(
        () => decodeSave(json),
        throwsA(
          isA<SaveFormatException>().having(
            (e) => e.path,
            'path',
            'profiles[0].sudoku.bestSolve.9x9:easy.timeMs',
          ),
        ),
      );
    });
  });

  group('decoding a v1 file', () {
    test('the PLAN.md §5.2 example decodes with nothing lost', () {
      final save = decodeSave(planExampleJson);

      expect(save.schemaVersion, currentSchemaVersion);
      expect(save.generatorVersion, 1);
      expect(save.activeProfileId, 'p1');
      expect(save.settings, const AppSettings(theme: ThemeChoice.day));
      expect(save.puzzleCache, {'sudoku:9x9:hard:12': '53..7....|534678912'});

      final profile = save.activeProfile;
      expect(profile.name, 'Ana');
      expect(profile.avatar, AvatarId.fox);
      expect(profile.createdAt, DateTime.utc(2026, 8, 11, 10));
      // Not the default, so this asserts the field is read rather than filled
      // in — the same reason the plan's example carries `"theme": "day"`.
      expect(profile.mistakeFeedback, MistakeFeedback.atCompletion);
      // The three phase-4 profile options, each away from its default for the
      // same reason (`PLAN.md` §5.2).
      expect(profile.arcadeEasyMode, isTrue);
      expect(profile.arcadeAutoFire, isTrue);
      expect(profile.padSide, PadSide.left);

      expect(
        profile.sudoku.solved['sudoku:9x9:easy:0'],
        SolvedPuzzle(
          timeMs: 244000,
          mistakes: 2,
          solvedAt: DateTime.utc(2026, 8, 11, 10, 30),
          clean: true,
        ),
      );
      // The plan's second solved entry has no `solvedAt`, which is why the
      // field is optional rather than required.
      expect(
        profile.sudoku.solved['sudoku:6x6:easy:3'],
        const SolvedPuzzle(timeMs: 61000, hints: 1),
      );
      expect(
        profile.sudoku.inProgress['sudoku:9x9:hard:12'],
        const PuzzleInProgress(
          grid: '53..7....',
          notes: '1,2|3|',
          elapsedMs: 90000,
          hints: 1,
        ),
      );
      expect(
        profile.sudoku.dailyStreak,
        const DailyStreak(current: 4, best: 11, lastDayIndex: 223),
      );
      expect(profile.sudoku.bestTimeMs, {
        '9x9:easy': 180000,
        '9x9:medium': 402000,
      });
      // Two entries, one per mode: the plan's example carries both because a
      // single entry cannot show that `easy` is read rather than defaulted,
      // and the second has no `at` for the same reason the second solved
      // puzzle above has no `solvedAt`.
      expect(
        profile.arcade.games['invaders'],
        ArcadeGameProgress(
          highScores: [
            HighScore(score: 15400, wave: 7, at: DateTime.utc(2026, 8, 10)),
            const HighScore(score: 6200, wave: 5, easy: true),
          ],
          gamesPlayed: 22,
          totalKills: 3110,
        ),
      );
    });

    test('the example survives a re-encode', () {
      final save = decodeSave(planExampleJson);

      expect(decodeSave(encodeSave(save)), save);
    });

    test('missing optional blocks fall back to defaults', () {
      final save = decodeSave(minimalSaveJson);

      expect(save.settings, const AppSettings());
      expect(save.settings.theme, ThemeChoice.system);
      expect(save.generatorVersion, 1);
      expect(save.puzzleCache, isEmpty);
      expect(save.activeProfile.sudoku, const SudokuProgress());
      expect(save.activeProfile.arcade, const ArcadeProgress());
      expect(save.activeProfile.mistakeFeedback, MistakeFeedback.immediate);
      // A save written before this phase has none of these: a file that
      // predates `easy`, `arcadeEasyMode`, `arcadeAutoFire` and `padSide`
      // must still decode, with each at its default (`PLAN-phase-4.md` §4.9).
      expect(save.activeProfile.arcadeEasyMode, isFalse);
      expect(save.activeProfile.arcadeAutoFire, isFalse);
      expect(save.activeProfile.padSide, PadSide.right);
      // A save written before phase 8 has neither `draw` nor
      // `allowPhotoImport` (`PLAN-phase-8.md` §6, PR 1's own done-criterion).
      expect(save.settings.allowPhotoImport, isFalse);
      expect(save.activeProfile.draw, const DrawProgress());
    });

    // A save written before this phase has none of Snake's fields at all:
    // `snakeCounting`, `HighScore.counting` and `ArcadeGameProgress.bestLength`
    // must still decode, each at its default (`PLAN-phase-7-snake.md` §6,
    // PR 1's own done-criterion).
    test('a v1 file written before this phase decodes with every snake '
        'field at its default', () {
      final save = decodeSave(planExampleJson);

      expect(save.activeProfile.snakeCounting, SnakeCounting.ones);
      final invaders = save.activeProfile.arcade.games['invaders']!;
      expect(invaders.bestLength, 0);
      expect(
        invaders.highScores.every((score) => score.counting == false),
        isTrue,
      );

      final minimal = decodeSave(minimalSaveJson);
      expect(minimal.activeProfile.snakeCounting, SnakeCounting.ones);
    });

    test('an unknown snakeCounting string decodes to ones', () {
      final save = decodeSave(
        _patch(
          minimalSaveJson,
          '"createdAt": "2026-08-11T10:00:00Z" }',
          '"createdAt": "2026-08-11T10:00:00Z", "snakeCounting": "threes" }',
        ),
      );

      expect(save.activeProfile.snakeCounting, SnakeCounting.ones);
    });

    // A file written before Tracks has neither `tracksTheme` nor `tracks`
    // (`PLAN-phase-9-tracks.md` §6, PR 4's own done-criterion). The fixture is
    // frozen text, so this reads what an older build really wrote.
    test('a file written before Tracks decodes with every Tracks field at its '
        'default and nothing else changed', () {
      final save = decodeSave(preTracksSaveJson);
      final expected = fullSave().copyWith(
        // Newer than every frozen file, so none of them has it.
        settings: fullSave().settings.copyWith(tapSounds: true),
        profiles: [
          for (final profile in fullSave().profiles)
            profile.copyWith(
              tracksTheme: TracksTheme.train,
              tracks: const TracksProgress(),
              quiz: const QuizProgress(),
              words: const WordsProgress(),
              // The frozen text predates `bestSolve` too; the fixture's
              // value for it is not in the file, so it decodes empty.
              sudoku: profile.sudoku.copyWith(bestSolve: const {}),
            ),
        ],
      );

      for (final profile in save.profiles) {
        expect(profile.tracksTheme, TracksTheme.train);
        expect(profile.tracks, const TracksProgress());
      }
      expect(save, expected);
    });

    test('the plan example and the minimal file decode with Tracks at its '
        'defaults', () {
      for (final json in [planExampleJson, minimalSaveJson]) {
        final profile = decodeSave(json).activeProfile;

        expect(profile.tracksTheme, TracksTheme.train);
        expect(profile.tracks, const TracksProgress());
      }
    });

    test('an unknown tracksTheme string decodes to train', () {
      // A newer build's fifth theme must open on this one (§4.11).
      final save = decodeSave(
        _patch(
          minimalSaveJson,
          '"createdAt": "2026-08-11T10:00:00Z" }',
          '"createdAt": "2026-08-11T10:00:00Z", "tracksTheme": "rocket" }',
        ),
      );

      expect(save.activeProfile.tracksTheme, TracksTheme.train);
    });

    test('a tracksTheme of the wrong type is refused and names its path', () {
      expect(
        () => decodeSave(
          _patch(
            minimalSaveJson,
            '"createdAt": "2026-08-11T10:00:00Z" }',
            '"createdAt": "2026-08-11T10:00:00Z", "tracksTheme": 3 }',
          ),
        ),
        throwsA(
          isA<SaveFormatException>().having(
            (e) => e.path,
            'path',
            'profiles[0].tracksTheme',
          ),
        ),
      );
    });

    test('a profile\'s draw block and allowPhotoImport round trip', () {
      final save = SaveData(
        activeProfileId: 'p1',
        settings: const AppSettings(allowPhotoImport: true),
        profiles: [
          Profile(
            id: 'p1',
            name: 'Ana',
            avatar: AvatarId.fox,
            createdAt: DateTime.utc(2026),
            draw: const DrawProgress(
              drawingCount: 7,
              lastDrawingId: 'd7',
              bytesUsed: 4820112,
            ),
          ),
        ],
      );

      expect(decodeSave(encodeSave(save)), save);
    });

    // `PLAN-phase-8.md` §6, PR 1's own done-criterion: `draw` holds three
    // numbers, not the drawings themselves (`PLAN.md` §5.2), so recording a
    // large drawing count costs the save file nothing beyond one integer.
    test(
      'a save recording 60 drawings for a profile still encodes under 8 KB',
      () {
        final save = SaveData(
          activeProfileId: 'p1',
          profiles: [
            Profile(
              id: 'p1',
              name: 'Ana',
              avatar: AvatarId.fox,
              createdAt: DateTime.utc(2026),
              draw: const DrawProgress(
                drawingCount: 60,
                lastDrawingId: 'd60',
                bytesUsed: 62914560,
              ),
            ),
          ],
        );

        expect(encodeSave(save).length, lessThan(8 * 1024));
      },
    );

    test('a legacy "haptics": true decodes as HapticsLevel.low, once the same '
        'buzz felt too faint to keep as a single fixed tier', () {
      final save = decodeSave(
        _patch(
          minimalSaveJson,
          '"activeProfileId"',
          '"settings": {"haptics": true}, "activeProfileId"',
        ),
      );

      expect(save.settings.hapticsLevel, HapticsLevel.low);
    });

    test('a legacy "haptics": false decodes as HapticsLevel.off', () {
      final save = decodeSave(
        _patch(
          minimalSaveJson,
          '"activeProfileId"',
          '"settings": {"haptics": false}, "activeProfileId"',
        ),
      );

      expect(save.settings.hapticsLevel, HapticsLevel.off);
    });

    test('the new hapticsLevel key wins if a file somehow carries both', () {
      final save = decodeSave(
        _patch(
          minimalSaveJson,
          '"activeProfileId"',
          '"settings": {"haptics": false, "hapticsLevel": "high"}, '
              '"activeProfileId"',
        ),
      );

      expect(save.settings.hapticsLevel, HapticsLevel.high);
    });

    test('timestamps are read back as UTC whatever zone they carry', () {
      final save = decodeSave(
        _patch(
          minimalSaveJson,
          '"2026-08-11T10:00:00Z"',
          '"2026-08-11T12:00:00+02:00"',
        ),
      );

      expect(save.activeProfile.createdAt.isUtc, isTrue);
      expect(save.activeProfile.createdAt, DateTime.utc(2026, 8, 11, 10));
    });
  });

  group('malformed input', () {
    test('text that is not JSON is a format error', () {
      expect(() => decodeSave('{oh no'), throwsA(isA<SaveFormatException>()));
    });

    test('a JSON document that is not an object is a format error', () {
      expect(() => decodeSave('[1, 2]'), throwsA(isA<SaveFormatException>()));
    });

    test('a wrong type is refused rather than coerced, and names its path', () {
      expect(
        () => decodeSave(
          _patch(planExampleJson, '"sound": true', '"sound": "true"'),
        ),
        throwsA(
          isA<SaveFormatException>()
              .having((e) => e.path, 'path', 'settings.sound')
              .having((e) => e.toString(), 'toString', contains('a string')),
        ),
      );
    });

    test('a nested wrong type names its full path', () {
      expect(
        () => decodeSave(
          _patch(planExampleJson, '"timeMs": 61000', '"timeMs": 61000.5'),
        ),
        throwsA(
          isA<SaveFormatException>().having(
            (e) => e.path,
            'path',
            'profiles[0].sudoku.solved.sudoku:6x6:easy:3.timeMs',
          ),
        ),
      );
    });

    test('a required field that is missing is a format error', () {
      expect(
        () => decodeSave(_patch(minimalSaveJson, '"name": "Player 1",', '')),
        throwsA(
          isA<SaveFormatException>().having(
            (e) => e.path,
            'path',
            'profiles[0].name',
          ),
        ),
      );
    });

    test('an unknown enum value is refused, not defaulted', () {
      expect(
        () => decodeSave(
          _patch(minimalSaveJson, '"avatar": "fox"', '"avatar": "dragon"'),
        ),
        throwsA(
          isA<SaveFormatException>().having(
            (e) => e.toString(),
            'toString',
            contains('dragon'),
          ),
        ),
      );
      expect(
        () => decodeSave(
          _patch(planExampleJson, '"theme": "day"', '"theme": "sepia"'),
        ),
        throwsA(isA<SaveFormatException>()),
      );
    });

    test('a timestamp that is not ISO-8601 is a format error', () {
      expect(
        () => decodeSave(
          _patch(minimalSaveJson, '"2026-08-11T10:00:00Z"', '"last tuesday"'),
        ),
        throwsA(isA<SaveFormatException>()),
      );
    });

    test('a save with no profiles is refused', () {
      expect(
        () => decodeSave(
          '{"schemaVersion": 1, "activeProfileId": "p1", '
          '"profiles": []}',
        ),
        throwsA(isA<SaveFormatException>()),
      );
      expect(
        () => decodeSave('{"schemaVersion": 1, "activeProfileId": "p1"}'),
        throwsA(isA<SaveFormatException>()),
      );
    });

    test('duplicate profile ids are refused', () {
      final twoProfiles = _patch(
        minimalSaveJson,
        '"createdAt": "2026-08-11T10:00:00Z" }',
        '"createdAt": "2026-08-11T10:00:00Z" },'
            '{ "id": "p1", "name": "Bo", "avatar": "owl", '
            '"createdAt": "2026-08-11T10:00:00Z" }',
      );

      expect(
        () => decodeSave(twoProfiles),
        throwsA(isA<SaveFormatException>()),
      );
    });

    test('an activeProfileId naming nobody is repaired, not refused', () {
      // The one repair the codec makes. Refusing would move every profile aside
      // over one stale string, and picking the first profile loses nothing.
      final save = decodeSave(
        _patch(
          minimalSaveJson,
          '"activeProfileId": "p1"',
          '"activeProfileId": "p9"',
        ),
      );

      expect(save.activeProfileId, 'p1');
    });

    test('an activeProfileId that is absent is repaired too', () {
      final save = decodeSave(
        _patch(minimalSaveJson, '"activeProfileId": "p1",', ''),
      );

      expect(save.activeProfileId, 'p1');
    });

    test('an activeProfileId of the wrong type is still refused', () {
      expect(
        () => decodeSave(
          _patch(
            minimalSaveJson,
            '"activeProfileId": "p1"',
            '"activeProfileId": 1',
          ),
        ),
        throwsA(
          isA<SaveFormatException>().having(
            (e) => e.path,
            'path',
            'activeProfileId',
          ),
        ),
      );
    });
  });

  // `PLAN-phase-9-tracks.md` §4.11 and §6, PR 4: the codec drops an in-progress
  // board that does not describe a board of the puzzle its key names, rather
  // than handing it to the session or refusing the file. Each test keeps a valid
  // sibling in the same map, so it also proves the rest of the save survives.
  group('a Tracks board that does not fit its puzzle', () {
    const key = 'tracks:5x5:easy:2';
    const sibling = 'tracks:5x5:easy:3';

    Map<String, TracksInProgress> decodeWith(
      String badKey,
      Map<String, Object?> bad,
    ) {
      final json = jsonEncode({
        'schemaVersion': 1,
        'activeProfileId': 'p1',
        'profiles': [
          {
            'id': 'p1',
            'name': 'Ana',
            'avatar': 'fox',
            'createdAt': '2026-08-11T10:00:00Z',
            'tracks': {
              'inProgress': {
                badKey: bad,
                sibling: {'cells': _validBoard, 'hints': 1},
              },
            },
          },
        ],
      });
      return decodeSave(json).activeProfile.tracks.inProgress;
    }

    // Asserts the bad entry is gone and the valid sibling is intact.
    void expectDropped(String badKey, Map<String, Object?> bad) {
      final result = decodeWith(badKey, bad);

      expect(result.keys, [sibling]);
      expect(result[sibling]!.cells, _validBoard);
      expect(result[sibling]!.hints, 1);
    }

    String withCell(int index, String char) =>
        _validBoard.replaceRange(index, index + 1, char);

    test('a valid board with both port bits survives', () {
      final result = decodeWith(key, {'cells': _validBoard});

      expect(result.keys.toSet(), {key, sibling});
      expect(result[key]!.cells, _validBoard);
    });

    // The PR's done-criterion: a board of the wrong length decodes to a fresh
    // board for that puzzle, not an error.
    test('a cells string of the wrong length is dropped, never an error', () {
      expectDropped(key, {'cells': _validBoard.substring(1)});
      expectDropped(key, {'cells': '${_validBoard}0'});
      expectDropped(key, {'cells': ''});
      // A 7x7 board under a 5x5 key.
      expectDropped(key, {'cells': _sevenEmpty});
    });

    test('a character that is not lowercase hex is dropped', () {
      expectDropped(key, {'cells': withCell(0, 'g')});
      expectDropped(key, {'cells': withCell(11, 'C')});
      expectDropped(key, {'cells': withCell(0, ' ')});
    });

    test('a cell with three bits is dropped', () {
      // 0x7 is north, east and south.
      expectDropped(key, {'cells': withCell(12, '7')});
    });

    test('a north bit in the top row is dropped', () {
      expectDropped(key, {'cells': withCell(2, '1')});
    });

    test('an east bit in the last column is dropped', () {
      expectDropped(key, {'cells': withCell(9, '2')});
    });

    test('two west-edge port bits are dropped', () {
      // The valid board's start port is (2,0); (0,0) with west is a second.
      expectDropped(key, {'cells': withCell(0, '8')});
    });

    test('two south-edge port bits are dropped', () {
      expectDropped(key, {'cells': withCell(20, '4')});
    });

    test('a connection its neighbour does not return is kept', () {
      // A fixed piece's open end points at a free cell the child has not laid
      // into, so an unanswered connection is a perfectly good board, and the
      // codec cannot tell fixed pieces from free ones without generating the
      // puzzle. The session's resume refuses it when the unanswered end is not
      // a fixed piece's (`PLAN-phase-9-tracks.md` §4.11, PR 5).
      // (2,0) is W|E, so its east neighbour would hold a west bit: blank it.
      final east = decodeWith(key, {'cells': withCell(11, '4')});
      expect(east[key]!.cells, withCell(11, '4'));
      // And the other direction: a south bit with nothing below it.
      final south = decodeWith(key, {'cells': withCell(16, '0')});
      expect(south[key]!.cells, withCell(16, '0'));
    });

    test('a key that is not a Tracks puzzle id is dropped', () {
      expectDropped('tracks:5x5:hard:0', {'cells': _validBoard});
      expectDropped('sudoku:9x9:easy:0', {'cells': _validBoard});
      expectDropped('nonsense', {'cells': _validBoard});
    });

    test('marks of the wrong length are dropped', () {
      expectDropped(key, {'cells': _validBoard, 'marks': '0101'});
    });

    test('a marks character other than 0 and 1 is dropped', () {
      expectDropped(key, {
        'cells': _validBoard,
        'marks': '2000000000000000000000000',
      });
    });

    test('empty marks are allowed', () {
      expect(
        decodeWith(key, {'cells': _validBoard, 'marks': ''}),
        hasLength(2),
      );
    });

    // A wrong type is a format error everywhere in this codec; only a board
    // that is the right type and the wrong shape is forgiven.
    test('cells of the wrong type or missing is still a format error', () {
      expect(
        () => decodeWith(key, {'cells': 12}),
        throwsA(
          isA<SaveFormatException>().having(
            (e) => e.path,
            'path',
            'profiles[0].tracks.inProgress.$key.cells',
          ),
        ),
      );
      expect(
        () => decodeWith(key, {'hints': 1}),
        throwsA(isA<SaveFormatException>()),
      );
    });
  });

  group('schema version', () {
    test('a newer save is refused rather than guessed at', () {
      expect(
        () => decodeSave(
          _patch(minimalSaveJson, '"schemaVersion": 1', '"schemaVersion": 99'),
        ),
        throwsA(
          isA<UnsupportedSaveVersion>()
              .having((e) => e.found, 'found', 99)
              .having((e) => e.supported, 'supported', currentSchemaVersion),
        ),
      );
    });

    test('an older save with no migration step is refused', () {
      expect(
        () => decodeSave(
          _patch(minimalSaveJson, '"schemaVersion": 1', '"schemaVersion": 0'),
        ),
        throwsA(
          isA<UnsupportedSaveVersion>().having((e) => e.found, 'found', 0),
        ),
      );
    });

    test('a missing schemaVersion is a format error', () {
      expect(
        () => decodeSave(_patch(minimalSaveJson, '"schemaVersion": 1,', '')),
        throwsA(
          isA<SaveFormatException>().having(
            (e) => e.path,
            'path',
            'schemaVersion',
          ),
        ),
      );
    });

    test('UnsupportedSaveVersion is not caught as a format error', () {
      // The store files the two cases separately, so a `catch` on one must not
      // swallow the other.
      expect(
        const UnsupportedSaveVersion(found: 99),
        isNot(isA<SaveFormatException>()),
      );
    });
  });

  // There is no real migration step yet — v1 is the first schema. The loop that
  // will run them is still worth testing, because its failure mode is silence
  // until the day a step is added, which is the day it would lose a save.
  group('the migration chain', () {
    test('ships empty, because v1 is the first schema', () {
      expect(migrationSteps, isEmpty);
    });

    // Negative synthetic versions, so these fixtures can never collide with a
    // real schema version added later.
    test('applies steps in order until the version is current', () {
      final applied = <int>[];

      final raw = migrate(
        <String, Object?>{'schemaVersion': -2, 'marker': 'kept'},
        steps: {
          -2: (raw) {
            applied.add(-2);
            return {...raw, 'schemaVersion': -1};
          },
          -1: (raw) {
            applied.add(-1);
            return {...raw, 'schemaVersion': currentSchemaVersion};
          },
        },
      );

      expect(applied, [-2, -1]);
      expect(raw['schemaVersion'], currentSchemaVersion);
      expect(raw['marker'], 'kept', reason: 'a step must not drop other keys');
    });

    test('a step that does not advance the version is a programming error', () {
      expect(
        () => migrate(
          <String, Object?>{'schemaVersion': 0},
          steps: {0: (raw) => raw},
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('a gap in the chain is refused', () {
      expect(
        () => migrate(
          <String, Object?>{'schemaVersion': -2},
          steps: {
            -1: (raw) => {...raw, 'schemaVersion': currentSchemaVersion},
          },
        ),
        throwsA(isA<UnsupportedSaveVersion>()),
      );
    });
  });

  // `PLAN-quiz-maths.md` §4.4.
  group('the quiz maths block', () {
    String profileJson(Map<String, Object?>? maths) => jsonEncode({
      'schemaVersion': 1,
      'activeProfileId': 'p1',
      'profiles': [
        {
          'id': 'p1',
          'name': 'Ana',
          'avatar': 'fox',
          'createdAt': '2026-08-11T10:00:00Z',
          'quiz': {'maths': ?maths},
        },
      ],
    });

    QuizMathsProgress decodeMaths(Map<String, Object?>? maths) =>
        decodeSave(profileJson(maths)).activeProfile.quiz.maths;

    test('settings and counters round trip unchanged', () {
      const maths = QuizMathsProgress(
        ops: {QuizMathsOp.multiply, QuizMathsOp.subtract},
        tables: {4, 9},
        upTo: 20,
        rounds: 2,
        best: 7,
      );
      final save = fullSave().copyWith(
        // Newer than every frozen file, so none of them has it.
        settings: fullSave().settings.copyWith(tapSounds: true),
        profiles: [
          fullSave().activeProfile.copyWith(
            quiz: const QuizProgress(maths: maths),
          ),
        ],
      );
      expect(decodeSave(encodeSave(save)).activeProfile.quiz.maths, maths);
    });

    test('is written in enum and numeric order', () {
      final json = jsonDecode(encodeSave(fullSave())) as Map<String, Object?>;
      final profile = (json['profiles']! as List<Object?>).first!;
      final quiz = (profile as Map<String, Object?>)['quiz']!;
      expect((quiz as Map<String, Object?>)['maths'], {
        'ops': ['add', 'divide'],
        'tables': [3, 7, 12],
        'upTo': 100,
        'rounds': 4,
        'best': 9,
      });
    });

    test('a missing block, or missing keys, read as the defaults', () {
      expect(decodeMaths(null), const QuizMathsProgress());
      expect(decodeMaths({}), const QuizMathsProgress());
    });

    test('an empty list stays empty: the child turned them all off', () {
      final maths = decodeMaths({'ops': <String>[], 'tables': <int>[]});
      expect(maths.ops, isEmpty);
      expect(maths.tables, isEmpty);
    });

    test('an unknown op and a table outside 1 to 12 are dropped', () {
      final maths = decodeMaths({
        'ops': ['add', 'square-root'],
        'tables': [0, 2, 13, 12],
      });
      expect(maths.ops, {QuizMathsOp.add});
      expect(maths.tables, {2, 12});
    });

    test(
      'an upTo that is not offered reads as 10, a negative counter as 0',
      () {
        final maths = decodeMaths({'upTo': 50, 'rounds': -1, 'best': -3});
        expect(maths.upTo, 10);
        expect(maths.rounds, 0);
        expect(maths.best, 0);
      },
    );

    test('a mistyped field is refused and names its path', () {
      void expectRefused(Map<String, Object?> maths, String path) => expect(
        () => decodeSave(profileJson(maths)),
        throwsA(isA<SaveFormatException>().having((e) => e.path, 'path', path)),
      );
      expectRefused({'ops': 'add'}, 'profiles[0].quiz.maths.ops');
      expectRefused({
        'ops': [1],
      }, 'profiles[0].quiz.maths.ops[0]');
      expectRefused({
        'tables': ['2'],
      }, 'profiles[0].quiz.maths.tables[0]');
      expectRefused({'upTo': 10.5}, 'profiles[0].quiz.maths.upTo');
      expectRefused({'best': 'x'}, 'profiles[0].quiz.maths.best');
    });

    test('a file written before Maths decodes with maths defaulted and '
        'nothing else changed', () {
      final expected = fullSave().copyWith(
        // Newer than every frozen file, so none of them has it.
        settings: fullSave().settings.copyWith(tapSounds: true),
        profiles: [
          for (final profile in fullSave().profiles)
            profile.copyWith(
              quiz: profile.quiz.copyWith(maths: const QuizMathsProgress()),
              words: const WordsProgress(),
            ),
        ],
      );

      expect(decodeSave(preMathsSaveJson), expected);
    });
  });

  // `PLAN-phase-11-words.md` §4.6.
  group('the words block', () {
    String profileJson(Map<String, Object?>? words) => jsonEncode({
      'schemaVersion': 1,
      'activeProfileId': 'p1',
      'profiles': [
        {
          'id': 'p1',
          'name': 'Ana',
          'avatar': 'fox',
          'createdAt': '2026-08-11T10:00:00Z',
          'words': ?words,
        },
      ],
    });

    WordsProgress decodeWords(Map<String, Object?>? words) =>
        decodeSave(profileJson(words)).activeProfile.words;

    const good = {'seed': 7, 'next': 3, 'pool': 12, 'found': 2};

    test('the plan example decodes, and is written back as it was', () {
      const example = {
        'band': 'short',
        'surpriseHint': false,
        'topics': {
          'animals:short': {'seed': 912873, 'next': 4, 'pool': 12, 'found': 7},
        },
      };
      final words = decodeWords(example);
      expect(words.surpriseHint, isFalse);
      expect(
        words.topics[WordsProgress.topicKey('animals', WordBand.short)],
        const WordTopicProgress(seed: 912873, next: 4, pool: 12, found: 7),
      );
      final json =
          jsonDecode(encodeSave(decodeSave(profileJson(example))))
              as Map<String, Object?>;
      final profile = (json['profiles']! as List<Object?>).first!;
      expect((profile as Map<String, Object?>)['words'], example);
    });

    test('every field, and a topic no build knows, round trips', () {
      final words = fullSave().profiles.first.words;
      expect(words.topics, contains('someday-topic:medium'));
      expect(decodeSave(encodeSave(fullSave())).profiles.first.words, words);
    });

    test('a missing block, or missing keys, read as the defaults', () {
      expect(decodeWords(null), const WordsProgress());
      expect(decodeWords({}), const WordsProgress());
      expect(const WordsProgress().band, WordBand.short);
      expect(const WordsProgress().surpriseHint, isTrue);
      final topics = decodeWords({
        'topics': {
          't': {...good}..remove('found'),
        },
      }).topics;
      expect(topics['t']!.found, 0);
    });

    test('a file written before the word game decodes with words defaulted '
        'and nothing else changed', () {
      final expected = fullSave().copyWith(
        // Newer than every frozen file, so none of them has it.
        settings: fullSave().settings.copyWith(tapSounds: true),
        profiles: [
          for (final profile in fullSave().profiles)
            profile.copyWith(words: const WordsProgress()),
        ],
      );
      expect(decodeSave(preWordsSaveJson), expected);
    });

    test('an unknown band reads as short and the rest load', () {
      final words = decodeWords({
        'band': 'gigantic',
        'topics': {'t': good},
      });
      expect(words.band, WordBand.short);
      expect(words.topics.keys, ['t']);
    });

    for (final (name, change) in [
      ('a negative seed', {'seed': -1}),
      ('a negative next', {'next': -1}),
      ('a negative pool', {'pool': -1, 'next': -1}),
      ('a negative found', {'found': -1}),
      ('next beyond pool', {'next': 13}),
    ]) {
      test('a topic with $name is dropped and the rest load', () {
        final words = decodeWords({
          'band': 'long',
          'topics': {
            'bad': {...good, ...change},
            'good': good,
          },
        });
        expect(words.topics.keys, ['good']);
        expect(words.band, WordBand.long);
      });
    }

    test('a mistyped or missing field is refused and names its path', () {
      void expectRefused(Map<String, Object?> words, String path) => expect(
        () => decodeSave(profileJson(words)),
        throwsA(isA<SaveFormatException>().having((e) => e.path, 'path', path)),
      );
      void expectTopicRefused(Map<String, Object?> topic, String field) =>
          expectRefused({
            'topics': {'t': topic},
          }, 'profiles[0].words.topics.t.$field');

      expectRefused({'band': 5}, 'profiles[0].words.band');
      expectRefused({'surpriseHint': 'no'}, 'profiles[0].words.surpriseHint');
      expectRefused({'topics': <Object?>[]}, 'profiles[0].words.topics');
      for (final field in ['seed', 'next', 'pool', 'found']) {
        expectTopicRefused({...good, field: 'x'}, field);
      }
      for (final field in ['seed', 'next', 'pool']) {
        expectTopicRefused({...good}..remove(field), field);
      }
    });
  });

  // `PLAN-phase-10-quiz.md` §4.7 and §6, PR 4.
  group('the quiz block', () {
    String profileJson(Map<String, Object?>? quiz) => jsonEncode({
      'schemaVersion': 1,
      'activeProfileId': 'p1',
      'profiles': [
        {
          'id': 'p1',
          'name': 'Ana',
          'avatar': 'fox',
          'createdAt': '2026-08-11T10:00:00Z',
          'quiz': ?quiz,
        },
      ],
    });

    QuizProgress decodeQuiz(Map<String, Object?> quiz) =>
        decodeSave(profileJson(quiz)).activeProfile.quiz;

    Map<String, Object?> title({
      Object? seed = 7,
      Object? next = 3,
      Object? pool = 10,
      Object? rounds = 2,
      Object? best = 5,
    }) => {
      'seed': seed,
      'next': next,
      'pool': pool,
      'rounds': rounds,
      'best': best,
    };

    test('ticks and counters round trip unchanged', () {
      const quiz = QuizProgress(
        known: {'dahl.matilda', 'narnia.lion-witch-wardrobe'},
        titles: {
          'dahl.matilda': QuizTitleProgress(
            seed: 1,
            next: 24,
            pool: 24,
            rounds: 4,
            best: 10,
          ),
        },
        mixed: QuizMixedProgress(rounds: 2, best: 7),
      );
      final initial = SaveData.initial(createdAt: DateTime.utc(2026));
      final save = initial.copyWith(
        profiles: [initial.activeProfile.copyWith(quiz: quiz)],
      );

      expect(decodeSave(encodeSave(save)).activeProfile.quiz, quiz);
    });

    test('known is written sorted and deduplicated', () {
      final quiz = decodeQuiz({
        'known': ['b.two', 'a.one', 'b.two'],
      });

      expect(quiz.known, {'a.one', 'b.two'});
      final json =
          jsonDecode(
                encodeSave(
                  decodeSave(
                    profileJson({
                      'known': ['b.two', 'a.one', 'b.two'],
                    }),
                  ),
                ),
              )
              as Map<String, Object?>;
      final profile =
          (json['profiles']! as List<Object?>).first! as Map<String, Object?>;
      expect((profile['quiz']! as Map<String, Object?>)['known'], [
        'a.one',
        'b.two',
      ]);
    });

    test('an id no build knows survives a round trip', () {
      final save = decodeSave(
        profileJson({
          'known': ['someday.unknown-title'],
        }),
      );

      expect(decodeSave(encodeSave(save)).activeProfile.quiz.known, {
        'someday.unknown-title',
      });
    });

    test('titles are written sorted by key with every field', () {
      final quiz = decodeQuiz({
        'titles': {'z.last': title(), 'a.first': title(seed: 1)},
      });
      final json =
          jsonDecode(
                encodeSave(
                  decodeSave(
                    profileJson({
                      'titles': {'z.last': title(), 'a.first': title(seed: 1)},
                    }),
                  ),
                ),
              )
              as Map<String, Object?>;
      final profile =
          (json['profiles']! as List<Object?>).first! as Map<String, Object?>;
      final titles =
          (profile['quiz']! as Map<String, Object?>)['titles']!
              as Map<String, Object?>;

      expect(quiz.titles.keys, containsAll(['a.first', 'z.last']));
      expect(titles.keys.toList(), ['a.first', 'z.last']);
      expect(titles['a.first'], title(seed: 1));
    });

    test('every key of the block is optional', () {
      expect(decodeQuiz(const {}), const QuizProgress());
      final quiz = decodeQuiz({
        'titles': {
          't': {'seed': 1, 'next': 0, 'pool': 4},
        },
      });

      expect(
        quiz.titles['t'],
        const QuizTitleProgress(seed: 1, next: 0, pool: 4),
      );
    });

    test('a title with next beyond pool is dropped and the rest load', () {
      final quiz = decodeQuiz({
        'known': ['kept'],
        'titles': {'bad': title(next: 11, pool: 10), 'good': title()},
        'mixed': {'rounds': 2, 'best': 3},
      });

      expect(quiz.titles.keys, ['good']);
      expect(quiz.known, {'kept'});
      expect(quiz.mixed, const QuizMixedProgress(rounds: 2, best: 3));
    });

    test('next equal to pool is kept', () {
      final quiz = decodeQuiz({
        'titles': {'full': title(next: 10, pool: 10)},
      });

      expect(quiz.titles.keys, ['full']);
    });

    for (final field in ['seed', 'next', 'pool', 'rounds', 'best']) {
      test('a title with a negative $field is dropped and the rest load', () {
        final bad = title()..[field] = -1;
        final quiz = decodeQuiz({
          'titles': {'bad': bad, 'good': title()},
        });

        expect(quiz.titles.keys, ['good']);
      });
    }

    test('a mixed with a negative number decodes to the defaults', () {
      for (final mixed in [
        {'rounds': -1, 'best': 4},
        {'rounds': 4, 'best': -1},
      ]) {
        expect(decodeQuiz({'mixed': mixed}).mixed, const QuizMixedProgress());
      }
    });

    // Leniency is for values that are numbers but make no sense. A value of the
    // wrong type is still refused, as everywhere else in the codec.
    void expectRefused(Map<String, Object?> quiz, String path) {
      expect(
        () => decodeSave(profileJson(quiz)),
        throwsA(isA<SaveFormatException>().having((e) => e.path, 'path', path)),
      );
    }

    test('a mistyped field is refused and names its path', () {
      expectRefused({
        'known': [3],
      }, 'profiles[0].quiz.known[0]');
      expectRefused({
        'titles': {'t': title(seed: 'x')},
      }, 'profiles[0].quiz.titles.t.seed');
      expectRefused({
        'titles': {'t': title(rounds: 1.5)},
      }, 'profiles[0].quiz.titles.t.rounds');
      expectRefused({
        'mixed': {'best': 'x'},
      }, 'profiles[0].quiz.mixed.best');
      expectRefused({'titles': []}, 'profiles[0].quiz.titles');
    });

    test('a title missing a required field is refused and names its path', () {
      for (final field in ['seed', 'next', 'pool']) {
        final entry = title()..remove(field);
        expectRefused({
          'titles': {'t': entry},
        }, 'profiles[0].quiz.titles.t.$field');
      }
    });

    test('a file written before the quiz decodes with quiz empty and nothing '
        'else changed', () {
      final expected = fullSave().copyWith(
        // Newer than every frozen file, so none of them has it.
        settings: fullSave().settings.copyWith(tapSounds: true),
        profiles: [
          for (final profile in fullSave().profiles)
            profile.copyWith(
              quiz: const QuizProgress(),
              words: const WordsProgress(),
            ),
        ],
      );

      expect(decodeSave(preQuizSaveJson), expected);
    });

    test('older fixtures decode with quiz empty', () {
      for (final json in [
        planExampleJson,
        minimalSaveJson,
        preTracksSaveJson,
      ]) {
        for (final profile in decodeSave(json).profiles) {
          expect(profile.quiz, const QuizProgress());
        }
      }
    });

    test('the schema version is still 1', () {
      final json = jsonDecode(encodeSave(fullSave())) as Map<String, Object?>;

      expect(json['schemaVersion'], 1);
      expect(currentSchemaVersion, 1);
    });
  });

  group('encoded shape', () {
    test('enums are stored by name', () {
      final json = jsonDecode(encodeSave(fullSave())) as Map<String, Object?>;
      final settings = json['settings']! as Map<String, Object?>;
      final profiles = json['profiles']! as List<Object?>;

      expect(settings['theme'], 'night');
      expect((profiles.first! as Map<String, Object?>)['avatar'], 'fox');
    });

    test('timestamps are stored as ISO-8601 UTC', () {
      final save = SaveData.initial(
        // A local-zone instant, so a codec that skipped `toUtc()` would write a
        // different string here.
        createdAt: DateTime.utc(2026, 8, 11, 10).toLocal(),
      );

      expect(
        encodeSave(save),
        contains('"createdAt":"2026-08-11T10:00:00.000Z"'),
      );
    });

    test('tracksTheme is stored by name', () {
      final json = jsonDecode(encodeSave(fullSave())) as Map<String, Object?>;
      final profiles = json['profiles']! as List<Object?>;

      expect((profiles.first! as Map<String, Object?>)['tracksTheme'], 'santa');
    });

    test('Tracks\' solved, inProgress, bestTimeMs and bestSolve keys are '
        'sorted', () {
      final save = SaveData(
        activeProfileId: 'p1',
        profiles: [
          Profile(
            id: 'p1',
            name: 'Ana',
            avatar: AvatarId.fox,
            createdAt: DateTime.utc(2026),
            tracks: const TracksProgress(
              solved: {
                'tracks:9x9:hard:1': SolvedPuzzle(timeMs: 1),
                'tracks:5x5:easy:1': SolvedPuzzle(timeMs: 1),
              },
              inProgress: {
                'tracks:7x7:easy:1': TracksInProgress(cells: _sevenEmpty),
                'tracks:5x5:easy:1': TracksInProgress(cells: _fiveEmpty),
              },
              bestTimeMs: {'9x9:hard': 1, '5x5:easy': 1},
              bestSolve: {
                '9x9:hard': SolvedPuzzle(timeMs: 1),
                '5x5:easy': SolvedPuzzle(timeMs: 1),
              },
            ),
          ),
        ],
      );
      final json = jsonDecode(encodeSave(save)) as Map<String, Object?>;
      final profile =
          (json['profiles']! as List<Object?>).first! as Map<String, Object?>;
      final tracks = profile['tracks']! as Map<String, Object?>;

      for (final block in ['solved', 'inProgress', 'bestTimeMs', 'bestSolve']) {
        final keys = (tracks[block]! as Map<String, Object?>).keys.toList();
        expect(keys, [...keys]..sort(), reason: block);
        expect(keys, hasLength(2), reason: block);
      }
    });

    test('Sudoku\'s bestSolve keys are sorted', () {
      final save = SaveData(
        activeProfileId: 'p1',
        profiles: [
          Profile(
            id: 'p1',
            name: 'Ana',
            avatar: AvatarId.fox,
            createdAt: DateTime.utc(2026),
            sudoku: const SudokuProgress(
              bestTimeMs: {'9x9:hard': 1, '4x4:easy': 1},
              bestSolve: {
                '9x9:hard': SolvedPuzzle(timeMs: 1),
                '4x4:easy': SolvedPuzzle(timeMs: 1),
              },
            ),
          ),
        ],
      );
      final json = jsonDecode(encodeSave(save)) as Map<String, Object?>;
      final profile =
          (json['profiles']! as List<Object?>).first! as Map<String, Object?>;
      final sudoku = profile['sudoku']! as Map<String, Object?>;

      final keys = (sudoku['bestSolve']! as Map<String, Object?>).keys.toList();
      expect(keys, ['4x4:easy', '9x9:hard']);
    });

    test('absent optional values are omitted rather than written as null', () {
      final json = encodeSave(
        SaveData(
          activeProfileId: 'p1',
          profiles: [
            Profile(
              id: 'p1',
              name: 'Ana',
              avatar: AvatarId.fox,
              createdAt: DateTime.utc(2026),
              sudoku: const SudokuProgress(
                solved: {'x': SolvedPuzzle(timeMs: 1)},
              ),
            ),
          ],
        ),
      );

      expect(json, isNot(contains('null')));
      expect(json, isNot(contains('solvedAt')));
      expect(json, isNot(contains('lastDayIndex')));
    });
  });

  // The players file nests a save without going through text
  // (`PLAN-transfer.md` §4), so the map-level pair has to be the same codec,
  // not a second one that agrees today.
  group('the map-level pair', () {
    test('saveFromJson reads what saveToJson writes', () {
      final original = fullSave();

      expect(saveFromJson(saveToJson(original)), original);
    });

    test('encodeSave is exactly the JSON of saveToJson', () {
      expect(encodeSave(fullSave()), jsonEncode(saveToJson(fullSave())));
    });

    test('saveFromJson validates like decodeSave', () {
      expect(
        () => saveFromJson('a string'),
        throwsA(isA<SaveFormatException>()),
      );
      expect(() => saveFromJson(null), throwsA(isA<SaveFormatException>()));
      expect(
        () => saveFromJson({'schemaVersion': currentSchemaVersion + 1}),
        throwsA(isA<UnsupportedSaveVersion>()),
      );
      expect(
        () => saveFromJson({
          'schemaVersion': currentSchemaVersion,
          'profiles': <Object?>[],
        }),
        throwsA(isA<SaveFormatException>()),
      );
    });
  });

  test('TracksProgress.bestTimeKey spells size and difficulty', () {
    expect(
      TracksProgress.bestTimeKey(
        engine.TracksSpec.s7x7,
        engine.Difficulty.easy,
      ),
      '7x7:easy',
    );
  });
}

/// Replaces the single occurrence of [from] in [source] with [to].
///
/// The tests build broken documents by editing a good one, so each case shows
/// only what makes it broken. Asserting the match is unique keeps a fixture
/// edit from silently turning a test into a different one.
String _patch(String source, String from, String to) {
  expect(
    from.allMatches(source).length,
    1,
    reason: 'the fixture must contain "$from" exactly once',
  );
  return source.replaceFirst(from, to);
}

/// A complete 5x5 board for `tracks:5x5:easy:2` (start on row 2, goal in column
/// 1): (2,0) is west and east, (2,1) west and south, (3,1) and (4,1) north and
/// south, the last one's south bit being the goal port.
const String _validBoard = '0000000000ac0000500005000';

const String _fiveEmpty = '0000000000000000000000000';

const String _sevenEmpty = '0000000000000000000000000000000000000000000000000';
