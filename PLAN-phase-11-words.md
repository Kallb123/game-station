# Phase 11 — Words, a word-guessing game with topics

A child picks a topic, such as *Animals*, and guesses a hidden word from it, or taps *Surprise me*
for a word from any topic, with or without the topic shown as a hint. After each guess every
letter is marked: right letter in the right place, right letter in the wrong place, or not in the
word. Six guesses, then the word is shown whatever happened. It is the game asked for in
[issue 133](https://github.com/Kallb123/game-station/issues/133), and a third card on the Puzzles
menu, after Sudoku and Tracks.

[`PLAN.md`](PLAN.md) is the source of truth for the project; §7 there points here. This phase copies
two patterns from [`PLAN-phase-10-quiz.md`](PLAN-phase-10-quiz.md): content as JSON packs held to a
content test (§4.2, §4.3), and a save that stores a place in a shuffled order and never the content
itself (§4.6, §4.7).

**Release line: PR 3.** The game is complete and playable there, with the topics in §4.2. PR 4 is
the device pass. PR 5, which limits guesses to real words, is optional and comes last. Nothing in §9
blocks PRs 1 to 4. `PLAN.md`'s own release line stays at phase 6.

**Contents:**
[1 Scope and constraints](#1-scope-and-constraints) ·
[2 Non-goals](#2-non-goals) ·
[3 Approach](#3-approach) ·
[4 Design](#4-design) ·
[5 Repository layout](#5-repository-layout) ·
[6 Pull requests](#6-pull-requests) ·
[7 Risks](#7-risks) ·
[8 Verification checklist](#8-verification-checklist) ·
[9 Open questions](#9-open-questions) ·
[10 Starting order](#10-starting-order)

---

## 1. Scope and constraints

| Constraint | Rationale and mechanism |
|---|---|
| The topic is on screen for the whole word, unless the child turned the hint off | It is the clue that makes a hidden word fair to a child. Only *Surprise me* can hide it, by the child's own choice, and the hint starts on (§4.5). Widget tests assert that the name is on the play screen with the hint on, and nowhere on it, semantics included, with the hint off. |
| Colour never carries a mark on its own | `AGENTS.md` and `AppPalette`'s rule. Each mark also has a badge and a spoken label (§4.4), and a widget test finds the badges by icon. |
| No time pressure, no scary failure | `AGENTS.md`. No timer, no streak, no lost-game screen. After six guesses the word is shown in the same panel a found word gets (§4.5). |
| From PR 5, a guess must be a real word | The owner wants it, because it helps a child learn words. PRs 3 and 4 do not wait for it (§4.7). |
| Every hidden word is fit for a child and spelled the British way | A person reads every word list before it merges. The lists are short enough for that: 288 words in one table (§4.3). |
| No network, no new package | `PLAN.md` §1. Words are bundled JSON parsed with `dart:convert`; `app/pubspec.yaml` gains an asset directory and no dependency. |
| No ambient randomness | `app/test/no_random_test.dart`. Word order comes from `GameRng`, first seeded from `nowProvider`. |
| The save stays additive | `PLAN.md` §5.2. One optional profile field with a default; `schemaVersion` stays 1 (§4.6). |
| Touch targets | Menu buttons and *Check* are at least `AppTapTargets.primary` (72 dp). Letter keys are at least `AppTapTargets.min` (56 dp) both ways on a tablet. Phones are a stated exception, as grid cells are in Sudoku and Tracks: 26 letters do not fit at 56 dp beside a six-row board, so a key is about 43 × 56 dp on a 360 dp phone and 38 × 62 dp sideways (§4.4). A wrong tap costs one *Erase*. |
| The name is not *Wordle* | That is The New York Times' trademark. The working label is **Words**, held in one constant. |

---

## 2. Non-goals

| Not in this phase | Why |
|---|---|
| The letter-guessing game of [issue 132](https://github.com/Kallb123/game-station/issues/132) | A separate ask with no description yet. If it is a hangman-style game it can reuse this phase's packs, picker and letter keys. |
| A daily word or a streak | A word a day is a reason to come back rather than a reason to play, and a missed day is a loss. |
| Resuming a half-guessed word after leaving | A word is about two minutes. Leaving does not use the word up: the child gets the same one, with an empty board (§4.3). |
| A hint button | The topic is the hint, and marks accumulate on the keys. §9 keeps it open for the device pass. |
| Named series as topics (Disney, Roald Dahl and so on) | They need the private build's rules (§9). Everyday topics need none. |
| Phrases, hyphens, accents, or words over 7 letters | A row wider than 7 has cells under 40 dp on a phone. |
| Words typed in by a parent or child | An editor, validation screens and a second content source. |
| Sharing a result | Nothing leaves the device. |

---

## 3. Approach

**The load-bearing decision: the save stores topic ids, a seed and a position, never a word.** Words
can then be added, corrected or removed in any release with no migration. What it costs is that
topic ids and the three length names are frozen once shipped, as quiz title ids are. If a save named
words, every removed word would be a dangling reference in some child's file.

| Option | Rejected because |
|---|---|
| Limit guesses to real words from the first release | It needs a word list to bundle and trim, and a refusal message that does not discourage a child who is learning to spell. The marks work without it, so it is PR 5 rather than a condition of shipping. |
| Accept only words from the topic | The list is hidden, so *LION* being refused because it is not on it looks like a fault. |
| Take words from the quiz packs' answers | They are phrases, names and numbers up to 30 characters, chosen to answer a question. |
| Dart `const` lists | Content would be reviewable only by someone reading Dart. The quiz settled on JSON for the same reason. |
| Generate words in `puzzle_engine` from a numbered id | That machinery freezes output forever. A word list is meant to change. |
| QWERTY keys | Ten columns on a 360 dp phone is about 28 dp a key. Alphabetical order in seven columns gives 43 dp, and is the order a young child knows. |
| The system keyboard | Covers half the board, brings autocorrect and suggestions, and cannot show which letters have been tried. |
| A card on the Arcade menu | It is a puzzle: nothing moves and nothing is scored. The home screen stays at three cards (`PLAN-phase-9-tracks.md` §3). |

---

## 4. Design

### 4.1 Marks

`features/words/model/word_marks.dart`, pure Dart:

```dart
enum LetterMark { absent, elsewhere, correct }   // worst to best
List<LetterMark> markGuess(String target, String guess);
```

Two passes. The first marks every `correct` letter and counts the target's remaining letters. The
second goes left to right, marking a letter `elsewhere` while the count for it lasts and `absent`
after. A single pass gets repeated letters wrong, so the tests pin them:

| Target | Guess | Marks |
|---|---|---|
| `apple` | `paper` | elsewhere, elsewhere, correct, elsewhere, absent |
| `eagle` | `geese` | elsewhere, elsewhere, absent, absent, correct |

A key shows the best mark its letter has earned, which is why the enum is ordered.

### 4.2 Topic packs

One file per topic under `app/assets/words/store/`, listed in menu order by `index.json`:

```json
{ "format": 1, "id": "animals", "name": "Animals", "icon": "pets",
  "words": ["cat", "frog", "tiger", "rabbit", "giraffe"] }
```

Length alone decides which of three bands a word is in:

| Band | Letters | Button |
|---|---|---|
| `short` (default) | 3 or 4 | *3 or 4 letters* |
| `medium` | 5 | *5 letters* |
| `long` | 6 or 7 | *6 or 7 letters* |

A topic is offered in a band only with at least `minWordsPerBand` (10) words there, so a child sees
ten different words before a repeat. Eight topics to start: Animals, Food, Home, School, Outdoors,
Clothes, Getting about, and My body. Each starts
with twelve words a band, 288 in all, so that one or two can be cut without hiding the band.

`icon` is a name looked up in a `const` map in `words_style.dart`, because Flutter's icon
tree-shaking rejects icons built from data. A name missing from the map fails the content test, and
draws a plain letter glyph if it ever reaches a device.

`WordCatalogLoader` follows `QuizCatalogLoader`: it loads once in `main.dart` beside the save, never
throws, and logs and skips a bad pack. PR 3 makes that call, with the first screen to read it.
`wordCatalogProvider`, also PR 3's, defaults to an empty catalog, and the Puzzles menu shows the
Words card only when a topic is offered.

**The content test**, `app/test/features/words/content_test.dart`, shares its validator with the
loader, adds the icon and file checks, and fails on:

- a file not in the index, an index entry with no file, or a non-JSON file;
- a pack that does not parse, a missing field, an unknown icon, or a `format` other than 1;
- an id that is not its file name or does not match `^[a-z-]+$`;
- a word that does not match `^[a-z]{3,7}$`, or appears twice in one topic;
- a topic with no band at ten words.

Each rule also runs against a broken input to prove that it fails (`AGENTS.md`). The test prints a
topic-by-band count table for the pull request.

### 4.3 Choosing a word

Per topic and band the profile stores `seed`, `next` and `pool`. The band's words, sorted, are
shuffled by `GameRng(seed)`, and the word to guess is `order[next]`.

- `next` advances **when a word is finished**, found or not. Leaving part-way keeps the word.
- When `next` reaches `pool`, a new seed is drawn. If the new order starts with the word just
  played, that word is passed over by starting at `next` 1. *(PR 1: the plan first said to swap the
  first two words, but a swap is lost on restart, because only the seed and position are saved.)*
- If the loaded word count differs from `pool`, `next` restarts at 0 under the same seed.
- **Surprise me** picks one of the topics offered at the chosen length, evenly, passing over the
  topic just played when there is another. It then takes that topic's next word, so a word met there
  is not repeated when the child plays the topic itself, and `found` counts towards the topic. Which
  topic it picked is not saved: after leaving, the next surprise may come from another topic, and the
  word left behind stays next in its own.
- A new topic and band is written as soon as its first word is shown, so that leaving that word
  keeps it too.

`quizShuffle` moves from `quiz_picker.dart` to `core/game_rng.dart` as `shuffleWith`, unchanged,
since a second feature now uses it. The quiz's seeded tests passing unedited proves the move.

**Reading the lists is the owner's part.** The drafts are machine-written, so PR 1's description
carries every word, grouped by topic and band, and merging it is the approval. At 288 words that is
about fifteen minutes. The reader looks for words a six-year-old would not know, words with a second
meaning, American spellings, and words in the wrong topic.

### 4.4 The play screen

```
 ←  Animals                 the topic, or "Surprise word" with the hint off
 ┌──┬──┬──┬──┬──┐
 │T │R │A │I │N │           six rows, one cell per letter
 ├──┼──┼──┼──┼──┤
 │  │  │  │  │  │
 └──┴──┴──┴──┴──┘
  A  B  C  D  E  F  G
  H  I  J  K  L  M  N       7 columns × 4 rows
  O  P  Q  R  S  T  U
  V  W  X  Y  Z  [Erase]    Erase is two keys wide
 [        Check        ]    disabled until the row is full
```

| Mark | Cell | Badge | Spoken |
|---|---|---|---|
| `correct` | green | tick | *T, right place* |
| `elsewhere` | yellow | two-way arrow | *T, wrong place* |
| `absent` | grey | none, letter dimmed | *T, not in the word* |

- The letter stays on its key after an `absent` mark, and the key stays usable: a greyed-out key
  that ignores taps looks broken, and some children will want to try it again.
- Each row is one stop for a screen reader, and a checked row is read out as it is marked: *Guess 1:
  T, right place. R, wrong place. …* The row being typed reads its letters and *empty* for the rest,
  and later rows read *empty*. *(PR 3: this first said a stop per unchecked cell, which is up to
  forty swipes between the board and the keys.)*
- The three mark colours are new tokens in `AppPalette`, one set per brightness, and
  `contrast_test.dart` holds the letters on them to its text floor.
- A physical keyboard works on desktop: letters, Backspace, and Enter for *Check*.
- Marks appear together, with no flip animation, so there is nothing for reduced motion to turn off.
- Sound and haptics reuse what exists: `sudokuPlace` for a letter, `sudokuErase` for *Erase*,
  `sudokuCorrect` when a check earns a new `correct` place, `sudokuComplete` and `AppHaptics.tap()`
  for a found word. There is no sound for a wrong guess. *Tap sounds* in the settings turns off the
  first two and leaves the others (`PLAN.md` §5.2).

**Layout.** Portrait stacks the board, the keys and *Check*. Landscape puts the board on the left,
the keys on the right, and *Check* in the top row. Measured at 100 % text by
`words_play_layout_test.dart`, with 16 dp at the sides, 8 dp above and below, and 4 dp gaps:

| Window | Letter key | Board cell, 7 letters |
|---|---|---|
| 360 × 760 phone | 43 × 56 dp | 43 dp |
| 360 × 640 phone | 43 × 56 dp | 34 dp |
| 600 × 960 tablet | 77 × 72 dp | 76 dp |
| 960 × 528 tablet | 62 × 72 dp | 62 dp |
| 640 × 360 phone | 38 × 62 dp | 38 dp |

Letters in cells and on keys are sized from the cell rather than by the system text scale, as
Sudoku's board already constrains its digits, so 200 % text cannot push the keys off the screen.
Topic, buttons and results do scale.

### 4.5 Menu and finishing a word

- **Words menu**, `/words`: the three length buttons, then a button per topic offered at that
  length, with its icon, name and *Found 7*. The chosen length is remembered. Tapping a topic starts
  a word.
- **Surprise me** sits above the topics, with a *Show the topic* toggle under it. The toggle is on
  for a new profile, is remembered, and affects only *Surprise me*.
- **Play**, `/words/play`, is pushed with a `WordsPlayArgs` naming the band and either a topic or
  *surprise*.
- **Finishing** replaces the keys with a panel, leaving the board in view: *You found it!* with
  `Confetti`, or *The word was TIGER* without. A surprise word played with the hint off names its
  topic here. Both offer **Next word**, which after a surprise is another surprise, and **Back to
  Words**, and neither counts misses. `CompletionCard` is not used, because it covers the board.
- Leaving part-way asks nothing, because nothing is lost (§4.3).
- The Puzzles menu's third card uses `Icons.abc` and the role colour the other two share.

### 4.6 Save field

```json
"words": {
  "band": "short",
  "surpriseHint": false,
  "topics": { "animals:short": { "seed": 912873, "next": 4, "pool": 12, "found": 7 } }
}
```

- `Profile.words`, a `WordsProgress`, default empty with band `short` and `surpriseHint` on. The
  block shows it off so that a decode test can tell it was read. It is on the profile because
  siblings read at different levels.
- `found` only goes up. How many words were missed is not stored, because nothing shows it.
- An unknown band decodes to `short`. An unknown topic key is **kept**, as unknown quiz titles are,
  so a players file survives an older build. An entry with a negative number or `next` beyond `pool`
  is dropped silently.
- `WordBand` and `WordTopicProgress` live in `save_data.dart`, as the quiz's types do, and the picker
  takes and returns a `WordTopicProgress`, so a place in an order has one type.
- Written through `ProgressRepository.updateWords` with the usual 500 ms debounce.
- `transfer_codec.dart` carries it unchanged. `ProfileImportEntry.result` copies profiles field by
  field and needs `words` added; `profile_import_test.dart` fails until it is.

### 4.7 Real words only (PR 5, optional)

A full row that is not a real word is refused when *Check* is tapped: the letters stay, *I don't
know that word. Try another* appears, and **no guess is used**. The child edits the row and carries
on. The message takes *Check*'s place until a letter is erased: the button could only refuse the row
again, and nothing else on the screen has to move.

- **The list** is the British large list of SCOWL (Spell Checker Oriented Word Lists), as Debian
  packages it in `wbritish-large` 2020.12.07. Filtered to plain lowercase words of 3 to 7 letters it
  holds 38,074 words; 37,861 ship, in 264 KB. SCOWL may be copied, modified and sold with its
  copyright notices kept, so Debian's copyright file ships whole beside the list and
  `assets/LICENSE-ASSETS.md` points to it. A test fails if either is missing.
- **Large rather than standard**, because refusing a word the child knows is the worse failure. Of
  twelve everyday British words tried, the standard list (24,922 words) lacks *loo*, *poo* and
  *cagoule*; the large one has all twelve.
- **Every topic word is accepted**, whether or not the list holds it, so a hidden word can never be
  refused. A test asserts this over every pack.
- **Rude words are removed** from the bundled copy by `tool/build_word_list.dart`, using
  `tool/word_list_exclusions.txt`, which the owner reads: 230 swear words, sexual words and slurs. A
  rude row is refused like any unknown one. Words with an everyday meaning too, mild ones, and the
  names of parts of the body stay in, because refusing a word a child knows is the worse mistake. The
  list is never shown, so a word left in by mistake appears only if a child types it.
- **Missing words are added** from `tool/word_list_additions.txt`. It starts with 17, such as *nana*,
  *dino* and *wifi*, found by trying about 200 words a child uses. A word reported from play goes
  there.
- It is read when the play screen first opens, not at app start. If it fails to load, every full row
  is accepted, as before PR 5.

---

## 5. Repository layout

```
app/assets/words/store/          index.json and one file per topic
app/assets/words/dictionary/     every word a guess may be, and its licence (PR 5)
app/lib/features/words/
  model/  word_marks.dart        marking a guess
          word_catalog.dart      topics, bands, the ten-word rule
          word_pack.dart         parsing and validation, shared with the content test
          word_picker.dart       seed, next and pool
          word_session.dart      one word being guessed: rows, marks, key marks, finished
          word_known.dart        whether a row is a word (PR 5)
  data/   word_catalog_loader.dart, word_list_loader.dart, providers.dart
  ui/     words_menu_screen.dart, words_play_screen.dart, word_board.dart,
          letter_keys.dart, words_style.dart
app/integration_test/words_smoke_test.dart
tool/build_word_list.dart        builds the dictionary; its two word_list_*.txt sit beside it (PR 5)
```

`model/` imports nothing from Flutter, so its tests are plain `test()` calls. The directory is
`words/store/` rather than `words/` so that a private directory can sit beside it later (§9) without
moving a file.

---

## 6. Pull requests

Estimates assume one developer working part time: **8–11 days** for PRs 1 to 4, and 2–3 more for the
optional PR 5. The range is mostly PR 3's layout, which has to fit six rows and 27 keys on a small
phone.

**PR 1 — marks, packs and words (2–3 days).** `model/`, the loader, the content test, the
`shuffleWith` move and the eight topics. Nothing on screen.
**Done when:** `flutter test test/features/words` passes, including both rows of §4.1's table and a
failing input for each content rule; the quiz's tests pass unedited; and the owner has read the
words.

**PR 2 — the save field (1 day).** `WordsProgress`, codec, repository method and import.
**Done when:** a save written before this phase decodes with `words` at its default, a non-default
block survives a save and a players-file round trip, and each malformed case in §4.6 has a test.

**PR 3 — the screens and the card (4–5 days). Release line.** Menu, *Surprise me* and its hint, play
screen, finishing panel, Puzzles card, colour tokens, keyboard input, smoke test, and `/words` and
`/words/play` in `layout_sweep_test.dart`.
**Done when:** a widget test plays a word to *You found it!* and another to *The word was …*;
leaving part-way and returning to a topic gives the same word; a surprise word hides its topic until
the end with the hint off and shows it throughout with the hint on; no key or *Check* is off screen
at 100 % or 200 % text in any window of §4.4; and the smoke test passes with `-d flutter-tester`.

**PR 4 — device pass and close (1–2 days).** Smoke test and hand play on a tablet, any tuning, then
the closing banner here and the outcome in `PLAN.md`.
**Done when:** every line of §8 but PR 5's is ticked, or carries a note saying why it is not.

**PR 5 — real words only (2–3 days, optional).** §4.7: the list and its build script, the refusal,
and the licence notice.
**Done when:** a widget test types a row that is not a word, sees the message, and still has all six
guesses; every topic word is accepted; an excluded word is refused; and a missing list accepts every
row.

---

## 7. Risks

| Risk | Severity | Mitigation |
|---|---|---|
| The game is too hard for a six-year-old | High | Defaults to 3 or 4 letters with the topic showing. PR 4 watches a child play ten short words: if fewer than five are found, §9's hint is built before the phase closes. |
| Repeated letters are marked wrongly, so the game misleads the child | High | The two-pass rule, §4.1's pinned cases, and a test over every pair of words in a band that the coloured count of a letter never exceeds its count in the target. |
| Keys are too narrow on a phone | Medium | 41 dp is the floor in portrait, set by seven columns, and *Check* is separate, so no slip submits a guess. PR 4 tries it on a phone if one is available; otherwise the gap is recorded. |
| An unsuitable word reaches a child | Medium | The owner reads every list before PR 1 merges. No mechanism can judge this one. |
| A child types a rude word | Low | Refused from PR 5, if it is on the exclusion list. Any other is marked like any row, never saved, and gone with the word. |
| The lists run out | Low | At least ten words per topic and band before a repeat. Adding words is a content-only change. |

---

## 8. Verification checklist

- [ ] `tool/verify.sh` is green.
- [ ] The APK still requests no permission (`tool/check_apk_permissions.sh`, run by CI).
- [ ] The owner has read every word (PR 1).
- [x] Marks can be told apart in a greyscale screenshot, day and night (PR 3).
- [ ] *(Device)* `words_smoke_test.dart` passes. Export the players first: running a smoke test on a
      tablet deletes its saves.
- [ ] *(Device)* A child of about six finds at least five of ten short words.
- [ ] *(Device)* Rotating part-way through a word keeps the rows already guessed.
- [ ] *(Device)* TalkBack reads a checked row so that it can be played without seeing the colours.
- [ ] *(PR 5, device)* A child is not refused a word they know in ten words of play.
- [ ] *(Desktop)* A whole word can be played from the keyboard alone.

---

## 9. Open questions

| Question | Default in this plan | What resolves it |
|---|---|---|
| Topics from books and films, such as *Disney* with ELSA and ARIEL? | Not in this phase. | The owner, any time. They would go in `assets/words/private/`, bundled into the `private` flavour only, and `tool/check_quiz_audience.sh` would have to cover that path first. |
| The game's name | *Words*. | The owner, before PR 3 ships. |
| A hint that fills in one letter | Not built. | PR 4's play test (§7). |

**Answered by the owner:**

- **Real words:** guesses should be limited to them, as an optional pull request at the end (§4.7).
- **Topics:** the eight in §4.2 to start with. More can be added later, each a content-only change.
- **A random option,** with or without the topic as a hint (§4.3, §4.5).

---

## 10. Starting order

1. `word_marks.dart` and its tests, repeated letters first.
2. The pack validator and content test, against one topic, *Animals*.
3. The other seven topics, then the word table for the owner to read.
