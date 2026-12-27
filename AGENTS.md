# Working practices

For anyone — human or agent — making changes in this repository.

## What this project is

A local, offline, ad-free games app for children: Sudoku plus retro arcade games, Flutter and Flame
on six platforms. [`PLAN.md`](PLAN.md) is the design document and the source of truth for scope,
phases and their done-criteria. [`README.md`](README.md) covers layout and commands.

## The workflow

**1. Plan before building anything non-trivial.** Run `/caveman-plan` and write the plan to a
repository file: `PLAN.md` for the project plan, `PLAN-<feature>.md` for a feature that needs its
own. A plan states scope and constraints with reasons, non-goals, the approach with rejected
alternatives, phases each ending in an observable `**Done when:**`, risks with falsifiable
mitigations, and a verification checklist. Skip the planning step only for a change small enough to
describe in one sentence.

For work already covered by `PLAN.md`, follow the phase rather than re-planning it. If the work turns
out to differ from the plan, update the plan in the same change — a plan that no longer matches the
code is worse than none, because it is still believed.

A finished phase plan stays in place with a banner marking it closed, and `PLAN.md` carries the
outcome and anything that differed — see [`PLAN-phase-1.md`](PLAN-phase-1.md). Code comments cite the
phase plan's sections for the reasoning behind a decision, so deleting the file would leave those
citations pointing at nothing, and moving it would rewrite them all.

**2. Build the phase, not the project.** Phases exist so that each one is finishable and reviewable.
Do not pull work forward from a later phase: adding a dependency three phases early means carrying it
through every intervening review. Do not leave a phase half-done either; if part of it is blocked,
finish everything else and say plainly what was left and why.

**3. Verify before committing.** `tool/verify.sh` runs everything CI runs, in the same order:

```sh
tool/verify.sh
```

It takes about four minutes on a warm container, which is cheaper than a red build, so run it whole
before every commit rather than choosing which checks to skip. Two minutes of that is the app tests,
and most of the rest the engine: comparing the golden puzzles means generating 1500 of them (700
Sudoku, 800 Tracks), the fuzz generates 4000 more (2000 of each game), and the benchmark about 800.
While iterating, run the individual steps directly — each is the command CI runs, so a step that
passes here passes there:

| Command | Covers |
|---|---|
| `dart format --output=none --set-exit-if-changed .` | Formatting. Takes a path to narrow it to one file. |
| `cd packages/puzzle_engine && dart analyze --fatal-infos --fatal-warnings` | Engine lints. Infos are errors. |
| `cd app && flutter analyze` | App lints. |
| `dart analyze --fatal-infos --fatal-warnings tool` | The build scripts themselves. |
| `cd packages/puzzle_engine && FUZZ_SEEDS=2000 dart test` | Engine tests as CI runs them, about a minute and a half. Add a path for one file, `-n <substring>` for one test. |
| `cd packages/puzzle_engine && dart test` | The same, with the fuzz at its default 200 puzzles instead of 2000: about 40 s, nearly all of it the goldens. What to run while iterating. |
| `cd packages/puzzle_engine && dart run tool/benchmark.dart` | Generation speed against `PLAN.md` §3.5 and `PLAN-phase-9-tracks.md` §4.5, about fifteen seconds. Fails at three times a target on the median. |
| `cd app && flutter test` | App tests, about two minutes. Same path and `-n` narrowing. |
| `cd packages/puzzle_engine && dart test -p chrome test/rng_test.dart test/hash_test.dart` | That the engine's 32-bit masking holds where numbers are doubles. Needs a Chrome; `verify.sh` skips it when there is none, and says so. |
| `dart tool/check_offline.dart --self-test` | That the offline scanner still detects what it claims to. |
| `dart tool/check_offline.dart` | The no-network, no-ads, no-tracking constraints. |
| `dart tool/check_determinism.dart --self-test` | That the determinism scanner still detects what it claims to. |
| `dart tool/check_determinism.dart` | No clock, no `dart:math`, no map-order iteration in the engine's `lib/`. |
| `tool/check_quiz_audience.sh --self-test` | That the APK check for private quiz packs still tells a store listing from a private one. |

A change is not done because it compiles. It is done when the checks pass and, for anything with
visible behaviour, when it has been run. Report what was actually verified and what was not — "CI
will tell us" is a gap to state, not to hide.

**`app/integration_test/` is the one suite neither of them runs.** `flutter test` collects `app/test`
only, `tool/verify.sh` does not name it, and CI has no emulator to run it on — an emulator job is
`PLAN.md` §9's open question, and until it exists these are checks somebody performs rather than ones
a merge waits for (`PLAN-phase-3.md` §7, `PLAN-phase-4.md` §7). There are six, and they are run by
hand against a device from `flutter devices`:

```sh
cd app && flutter test -d <device-id> integration_test/sudoku_smoke_test.dart
cd app && flutter test -d <device-id> integration_test/invaders_smoke_test.dart
cd app && flutter test -d <device-id> integration_test/snake_smoke_test.dart
cd app && flutter test -d <device-id> integration_test/tracks_smoke_test.dart
cd app && flutter test -d <device-id> integration_test/quiz_smoke_test.dart
cd app && flutter test -d <device-id> integration_test/words_smoke_test.dart
```

| File | What only a device answers | What covers the same ground on every commit |
|---|---|---|
| `sudoku_smoke_test.dart` | `compute` really spawns an isolate for a 9x9 Medium, and `path_provider` really resolves the directory `save.json` is written into. | `app/test/features/sudoku/resume_test.dart`, over a fake puzzle source and an in-memory store. |
| `invaders_smoke_test.dart` | Two real fingers on a real touchscreen, which is what the gesture arena is least faithfully simulated for, and a real frame clock driving the fixed-step accumulator. | `app/test/features/arcade/`, over synthetic pointers and a fake controller. |
| `snake_smoke_test.dart` | Two real fingers on adjacent D-pad buttons whose bounding boxes overlap by design, a real frame clock driving the fixed-step accumulator, and a run's score read back out of a real `save.json`. | `app/test/features/arcade/snake/` and `app/test/features/arcade/`, over synthetic pointers, a fake controller and an in-memory store. |
| `tracks_smoke_test.dart` | A drag laying a whole solution across a board at the device's real size and pixel ratio, `compute` really spawning the generation isolate, and `path_provider` really resolving the directory the solve is read back from. | `app/test/features/tracks/`, over a fixture puzzle source, synthetic drags and an in-memory store. |
| `quiz_smoke_test.dart` | The question bank read out of the installed app's own asset bundle, a whole round of real questions tapped through at the device's real size and text size, and the tick and score read back out of a real `save.json`. | `app/test/features/quiz/`, over a fixture catalog and an in-memory store. |
| `words_smoke_test.dart` | The topics and the list of real words read out of the installed app's own asset bundle, a row that is not a word refused, one word found and one missed on letter keys laid out at the device's real size and text size, and the place and count read back out of a real `save.json`. | `app/test/features/words/`, over an in-memory store. |

On an Android device each command needs `--flavor store` (or `--flavor private`): Android has had
product flavours since phase 10 PR 3, and without one the Flutter tool cannot find a single APK to
install. `-d flutter-tester` takes none.

**Never run one on a tablet whose saves matter without exporting the players first.** The test build
has the app's own id, and `flutter test` uninstalls it when the run ends, which deletes the save.
`--no-uninstall` does not make it safe: over a build signed with another key, such as one from Amazon,
the tool uninstalls the old app to get the new one on. Use a spare device, or export, run and import.

`-d flutter-tester` runs any of them headless on the host in about ten seconds, and is worth doing before
a device run because it still exercises the real accumulator, the real codec and a real filesystem.
It is not a substitute: no plugin answers there, so `path_provider` falls back to a temp directory,
and the whole reason this suite exists is the part only a device can answer. Run them on hardware for
anything that touches generation, the save, a screen's lifecycle, or the control pad, and say in the
pull request which device each ran on.

In a container with no Linux desktop toolchain, `flutter-tester` cannot load the audio plugin's
native library, so the first sound the app plays throws and the test fails. Build `libminisound_ffi.so` by hand from the pub
cache and point the loader at it; the tests then pass. The line "AppAudio: silenced after Minisound
platform exception" is still logged and is harmless, because no audio device answers there:

```sh
src=$(ls -d ~/.pub-cache/hosted/pub.dev/minisound_ffi-*/src | tail -1)
mkdir -p /tmp/minisound-build && cd /tmp/minisound-build
cmake -G Ninja -DCMAKE_BUILD_TYPE=Release "$src" && ninja
cd <repo>/app && LD_LIBRARY_PATH=/tmp/minisound-build \
  flutter test -d flutter-tester integration_test/tracks_smoke_test.dart
```

None of the six is the ten minutes of play `PLAN.md` §7's phase-4 criterion asks for. An automated
run confirms that the path works; whether the aliens are too fast for a six-year-old, and whether a
144 Hz display plays at the same speed as a 60 Hz one, are answered by playing on the hardware and
saying so — the numbers to move are all in `invaders_rules.dart` (`PLAN-phase-4.md` §4.4).

The toolchain is already there: `.claude/hooks/session-start.sh` puts the pinned Flutter SDK on
`PATH` and resolves both packages before the session starts, so the commands above work from the
first one. The SDK itself comes from `tool/install_flutter.sh`, which reads the version from
`.github/workflows/ci.yml` rather than keeping a second copy of the pin — see
[README.md](README.md#the-toolchain-in-cloud-sessions) for how the two fit together. If a session
starts without `flutter` on `PATH`, run the hook by hand rather than installing an unpinned
toolchain:

```sh
CLAUDE_CODE_REMOTE=true .claude/hooks/session-start.sh
```

**4. Review after completing work.** Run `/caveman-review` on the diff before opening or updating a
pull request, and fix what it finds. Findings come one line each: location, problem, fix. Review your
own work as if someone else wrote it; the useful findings are the ones that are embarrassing to
report.

**5. Then commit and open the PR.** Describe why, not what — the diff shows what. Explain any
decision a reader would otherwise have to re-derive, and any tradeoff taken deliberately.

## Rules specific to this project

**The constraints are not stylistic.** No network, no ads, no tracking, no purchases. They are the
reason the app exists, and they are enforced by `tool/check_offline.dart` rather than by good
intentions. If it fails, fix the code — do not narrow the check to fit the code, and never skip it.
Adding a dependency means checking what it drags in: a package that reaches the network fails the
build even when nothing calls it.

**Prefer a mechanism over a promise.** Whenever a rule can be enforced by the build, the platform or
CI, enforce it there. Android omits the `INTERNET` permission so the OS blocks network access; the
golden puzzle tests fail if generation output drifts. A constraint that only lives in a document is
already broken, it just does not know it yet.

**A guard needs its own test.** `check_offline.dart --self-test` exists because a scanner bug made the
check pass while reporting nothing. Anything whose failure mode is "silently stops working" gets a
test that fails when it does — and check that the test fails against the broken version, not only that
it passes against the fixed one.

**Puzzle determinism is load-bearing.** Saved progress stores puzzle IDs, not grids, so identical
input must produce identical output forever. Nothing in the engine may use `dart:math`'s `Random`,
iterate a `Set` or `Map` for anything order-dependent, or read a clock. Changing generation output
means bumping `generatorVersion`, regenerating goldens, keeping the old generator reachable and
writing a save migration — all in the same commit. The pinned Flutter version moves in its own commit
for the same reason.

Goldens are regenerated by `cd packages/puzzle_engine && dart run tool/regen_goldens.dart`, and only
when the change to generation is meant to change output. Nothing stops that command being run to turn
a red build green, which is why the diff it produces names every puzzle that moved: reading it is the
review, and an unexplained one is the finding.

**`packages/puzzle_engine` stays pure Dart.** No Flutter, no `dart:io`, no `dart:ui`. Its speed is
what makes thousands of fuzz seeds affordable.

**The audience is a child.** Large touch targets, minimal reading, no time pressure, no scary failure
states. Never surface an internal error to the player: on a corrupt save, start fresh and say so
once; on a generation failure, widen the difficulty and log it. A boot loop is worse than a lost high
score.

## Writing

Documents in this repository are written in plain professional English — no filler, no hedging, and
no caveman-speak, which is a defect in a committed file. `/caveman` and `/caveman-review` change how
*replies and review comments* read, not how documents in the repository read.

Comments earn their place by explaining why, or by recording a decision or a trap that the code
cannot state itself. A comment restating the line below it is noise.
