// The screen a word is guessed on (`PLAN-phase-11-words.md` §4.4, §4.5).
//
// The word itself is a `WordSession`, a plain object this screen drives. What
// the screen adds is when the profile is written: a place in a new topic as
// its first word is shown, so that leaving keeps the word, and the next place
// as soon as a word is over, so that a force-quit on the panel loses nothing.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio/motif.dart';
import '../../../core/audio/providers.dart';
import '../../../core/clock.dart';
import '../../../core/game_rng.dart';
import '../../../core/haptics.dart';
import '../../../core/storage/progress_repository.dart';
import '../../../core/storage/providers.dart';
import '../../../core/storage/save_data.dart';
import '../../../core/ui/big_button.dart';
import '../../../core/ui/confetti.dart';
import '../../../core/ui/layout.dart';
import '../../../core/ui/safe_pop.dart';
import '../../../core/ui/tokens.dart';
import '../data/providers.dart';
import '../model/word_catalog.dart';
import '../model/word_known.dart';
import '../model/word_marks.dart';
import '../model/word_picker.dart';
import '../model/word_session.dart';
import 'letter_keys.dart';
import 'word_board.dart';
import 'words_style.dart';

/// Which words to play: one topic's, or a surprise topic each time.
///
/// A typed object for the reason `QuizPlayArgs` is: the route table checks the
/// type rather than casting.
@immutable
class WordsPlayArgs {
  /// Words of [band] length from the topic [topicId] names.
  const WordsPlayArgs.topic(this.band, String this.topicId);

  /// Words of [band] length, each from a topic the picker chooses.
  const WordsPlayArgs.surprise(this.band) : topicId = null;

  final WordBand band;

  /// The topic to play, or null for a surprise.
  final String? topicId;

  @override
  bool operator ==(Object other) =>
      other is WordsPlayArgs && other.band == band && other.topicId == topicId;

  @override
  int get hashCode => Object.hash(band, topicId);
}

/// Room for *Check* at 200 % text, and for the note at a readable size.
const double _landscapeCheckWidth = 232;

/// The word on screen, and where it came from.
typedef _Round = ({
  WordTopic topic,
  List<String> words,
  WordTopicProgress place,
  WordSession session,
});

class WordsPlayScreen extends ConsumerStatefulWidget {
  const WordsPlayScreen({required this.args, super.key});

  final WordsPlayArgs args;

  @override
  ConsumerState<WordsPlayScreen> createState() => _WordsPlayScreenState();
}

class _WordsPlayScreenState extends ConsumerState<WordsPlayScreen> {
  late final ProgressRepository _repository;
  late final GameRng _rng;

  /// Whether the topic is named while playing. Only a surprise can hide it.
  late final bool _showTopic;

  /// Null when there is nothing to play. The menu never leads here then, but a
  /// stale route should meet a gentle line, not an error.
  _Round? _round;

  /// Whether the full row on show has been refused as not a word. The next
  /// letter erased clears it.
  bool _refused = false;

  final FocusNode _focus = FocusNode(debugLabel: 'word game');

  @override
  void initState() {
    super.initState();
    _repository = ref.read(progressRepositoryProvider);
    ref.read(appAudioProvider).preload(const [
      Motif.sudokuPlace,
      Motif.sudokuErase,
      Motif.sudokuCorrect,
      Motif.sudokuComplete,
    ]);
    // Seeded from the injected clock, so a test that fixes the clock fixes the
    // words.
    _rng = GameRng(ref.read(nowProvider)().millisecondsSinceEpoch & 0xFFFFFFFF);
    _showTopic =
        widget.args.topicId != null ||
        _repository.activeProfile.words.surpriseHint;

    _round = _draw();
    // After the frame: a provider refuses a change made while the tree that
    // watches it is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) => _keepPlace());
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// The next word to guess, or null when nothing is offered.
  _Round? _draw({String? lastTopicId}) {
    final band = widget.args.band;
    final catalog = ref.read(wordCatalogProvider);
    final id = widget.args.topicId;
    final topic = id == null
        ? surpriseTopic(catalog, band, _rng, lastTopicId: lastTopicId)
        : catalog.offeredIn(band).where((t) => t.id == id).firstOrNull;
    if (topic == null) return null;

    final words = topic.wordsIn(band);
    final stored = _repository
        .activeProfile
        .words
        .topics[WordsProgress.topicKey(topic.id, band)];
    final place = currentPlace(words, stored, _rng);
    return (
      topic: topic,
      words: words,
      place: place,
      session: WordSession(wordAt(words, place)),
    );
  }

  void _store(WordTopic topic, WordTopicProgress place) {
    final key = WordsProgress.topicKey(topic.id, widget.args.band);
    if (_repository.activeProfile.words.topics[key] == place) return;
    _repository.updateWords(
      (words) => words.copyWith(topics: {...words.topics, key: place}),
    );
  }

  /// Writes the place of the word on show, if the profile does not have it.
  void _keepPlace() {
    final round = _round;
    if (mounted && round != null && !round.session.isOver) {
      _store(round.topic, round.place);
    }
  }

  void _type(String letter) {
    final session = _round!.session;
    final before = session.entry;
    session.type(letter);
    if (session.entry == before) return;
    ref.read(appAudioProvider).play(Motif.sudokuPlace);
    setState(() {});
  }

  void _erase() {
    final session = _round!.session;
    if (session.entry.isEmpty) return;
    session.erase();
    _refused = false;
    ref.read(appAudioProvider).play(Motif.sudokuErase);
    setState(() {});
  }

  void _check() {
    final (:topic, :words, :place, :session) = _round!;
    if (_refused || !session.canCheck) return;
    // Before anything is marked, so that a slip of spelling costs no guess.
    if (!isKnownWord(
      session.entry,
      list: ref.read(wordListProvider).value,
      catalog: ref.read(wordCatalogProvider),
    )) {
      setState(() => _refused = true);
      return;
    }
    final placesBefore = _placesFound(session);
    session.check();

    if (session.isOver) {
      _store(topic, placeAfter(words, place, _rng, found: session.isFound));
      unawaited(_repository.flush());
    }
    // A wrong guess makes no sound: it is information, not a failure (§4.4).
    if (session.isFound) {
      ref.read(appAudioProvider).play(Motif.sudokuComplete);
      ref.read(appHapticsProvider).tap();
    } else if (_placesFound(session).length > placesBefore.length) {
      ref.read(appAudioProvider).play(Motif.sudokuCorrect);
    }
    setState(() {});
  }

  /// The positions guessed right in any row so far.
  static Set<int> _placesFound(WordSession session) => {
    for (final guess in session.guesses)
      for (var i = 0; i < guess.marks.length; i++)
        if (guess.marks[i] == LetterMark.correct) i,
  };

  void _next() {
    setState(() => _round = _draw(lastTopicId: _round?.topic.id));
    _keepPlace();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final session = _round?.session;
    if (session == null || session.isOver || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace) {
      _erase();
      return KeyEventResult.handled;
    }
    // A held letter would fill the row.
    if (event is KeyRepeatEvent) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      // Someone who has tabbed to a button means that button.
      if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
      _check();
      return KeyEventResult.handled;
    }
    final letter = key.keyLabel.toLowerCase();
    if (!RegExp(r'^[a-z]$').hasMatch(letter)) return KeyEventResult.ignored;
    _type(letter);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    // Watched here so that it is loading from the first frame, well before a
    // row can be full.
    ref.watch(wordListProvider);
    final round = _round;
    return WordsTheme(
      child: Builder(
        builder: (context) => Scaffold(
          body: SafeArea(
            child: round == null
                ? _nothingToPlay(context)
                : Focus(
                    focusNode: _focus,
                    autofocus: true,
                    onKeyEvent: _onKey,
                    child: _playing(context, round),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _nothingToPlay(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.xl),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xl,
      children: [
        Text(
          noTopicsMessage,
          style: Theme.of(context).textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        BigButton(
          icon: Icons.arrow_back,
          label: backToWordsLabel,
          onPressed: () => popIfPossible(context),
        ),
      ],
    ),
  );

  Widget _playing(BuildContext context, _Round round) {
    final session = round.session;
    final colors = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          // Tighter than the menus' padding: on a small phone every dp here is
          // a dp off the board or the keys.
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          child: isLandscapeWindow(context)
              ? _landscape(context, round)
              : _portrait(context, round),
        ),
        if (session.isFound)
          Confetti(
            colors: [
              colors.primary,
              colors.secondary,
              colors.tertiary,
              colors.primaryContainer,
            ],
          ),
      ],
    );
  }

  Widget _portrait(BuildContext context, _Round round) {
    // A tablet has the height for keys a finger can hardly miss.
    final keyHeight = AppFormFactor.of(context) == AppFormFactor.expanded
        ? AppTapTargets.primary
        : AppTapTargets.min;
    return ContentWidthCap(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.md,
        children: [
          _TopRow(topic: round.topic, showTopic: _showTopic),
          Expanded(child: WordBoard(session: round.session)),
          _keysOrPanel(
            round,
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.md,
              children: [_keys(round, keyHeight), _checkButton(round)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _landscape(BuildContext context, _Round round) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppSpacing.md,
    children: [
      _TopRow(
        topic: round.topic,
        showTopic: _showTopic,
        // A set width, so that the note has room for its line.
        trailing: SizedBox(
          width: _landscapeCheckWidth,
          child: _hiddenWhenOver(round, _checkButton(round)),
        ),
      ),
      Expanded(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.lg,
          children: [
            Expanded(child: WordBoard(session: round.session)),
            Expanded(
              child: _keysOrPanel(
                round,
                LayoutBuilder(
                  builder: (context, constraints) {
                    final rows = letterKeyRows.length;
                    final fits =
                        (constraints.maxHeight -
                            (rows - 1) * AppWordSizes.gap) /
                        rows;
                    return Center(
                      child: _keys(
                        round,
                        fits.clamp(0, AppTapTargets.primary).toDouble(),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _keys(_Round round, double keyHeight) => LetterKeys(
    keyHeight: keyHeight,
    marks: round.session.keyMarks,
    onLetter: _type,
    onErase: _erase,
  );

  /// *Check*, or why the row was refused, in its place: that is where the child
  /// is looking, the button has nothing to do until a letter changes, and
  /// nothing else on the screen has to move.
  Widget _checkButton(_Round round) => Stack(
    alignment: Alignment.center,
    children: [
      Visibility(
        visible: !_refused,
        maintainState: true,
        maintainAnimation: true,
        maintainSize: true,
        child: SizedBox(
          width: double.infinity,
          child: BigButton(
            icon: Icons.check,
            label: checkLabel,
            onPressed: round.session.canCheck ? _check : null,
          ),
        ),
      ),
      if (_refused) const Positioned.fill(child: _RefusedNote()),
    ],
  );

  /// Keeps [child]'s room when the word is over, so the board does not move.
  Widget _hiddenWhenOver(_Round round, Widget child) => Visibility(
    visible: !round.session.isOver,
    maintainState: true,
    maintainAnimation: true,
    maintainSize: true,
    child: child,
  );

  /// [controls], or the finishing panel in exactly their place.
  Widget _keysOrPanel(_Round round, Widget controls) => Stack(
    children: [
      _hiddenWhenOver(round, controls),
      if (round.session.isOver)
        Positioned.fill(
          child: _FinishedPanel(
            word: round.session.target,
            found: round.session.isFound,
            hiddenTopic: _showTopic ? null : round.topic.name,
            onNext: _next,
            onBack: () => popIfPossible(context),
          ),
        ),
    ],
  );
}

/// Back, then the topic, or *Surprise word* when the child chose not to see it.
class _TopRow extends StatelessWidget {
  const _TopRow({required this.topic, required this.showTopic, this.trailing});

  final WordTopic topic;
  final bool showTopic;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    spacing: AppSpacing.md,
    children: [
      IconButton(
        onPressed: () => popIfPossible(context),
        icon: const Icon(Icons.arrow_back, size: AppIconSizes.large),
        tooltip: 'Back',
      ),
      Expanded(
        // Shrunk to one line rather than cut short: the topic is the clue.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            spacing: AppSpacing.md,
            children: [
              Icon(
                showTopic ? wordTopicIcon(topic.icon) : Icons.shuffle,
                size: AppIconSizes.large,
              ),
              Semantics(
                header: true,
                child: Text(
                  showTopic ? topic.name : surpriseWordLabel,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
        ),
      ),
      ?trailing,
    ],
  );
}

/// *I don't know that word*, filling the box it is given.
class _RefusedNote extends StatelessWidget {
  const _RefusedNote();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.secondaryContainer,
          borderRadius: BorderRadius.circular(AppRadii.button),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              unknownWordMessage,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: colors.onSecondaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What takes the keys' place when a word is over, found or not.
class _FinishedPanel extends StatelessWidget {
  const _FinishedPanel({
    required this.word,
    required this.found,
    required this.hiddenTopic,
    required this.onNext,
    required this.onBack,
  });

  final String word;
  final bool found;

  /// The topic's name if the child has not been shown it yet.
  final String? hiddenTopic;
  final VoidCallback onNext;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      // Scrolls only where large text on a small window leaves no choice.
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            Semantics(
              container: true,
              liveRegion: true,
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      found ? wordFoundMessage : wordWasMessage(word),
                      style: text.titleLarge,
                    ),
                  ),
                  if (hiddenTopic case final topic?)
                    Text(
                      wordTopicRevealLabel(topic),
                      style: text.bodyLarge,
                      textAlign: TextAlign.center,
                    ),
                ],
              ),
            ),
            BigButton(
              icon: Icons.arrow_forward,
              label: nextWordLabel,
              onPressed: onNext,
            ),
            BigButton(
              icon: Icons.arrow_back,
              label: backToWordsLabel,
              onPressed: onBack,
            ),
          ],
        ),
      ),
    );
  }
}
