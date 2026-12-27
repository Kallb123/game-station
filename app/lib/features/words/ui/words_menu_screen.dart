// `/words`: how long a word, then a surprise or a topic
// (`PLAN-phase-11-words.md` §4.5).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/providers.dart';
import '../../../core/storage/save_data.dart';
import '../../../core/ui/big_button.dart';
import '../../../core/ui/layout.dart';
import '../../../core/ui/puzzle_menu.dart';
import '../../../core/ui/screen_scaffold.dart';
import '../../../core/ui/tokens.dart';
import '../../../routes.dart';
import '../data/providers.dart';
import '../model/word_catalog.dart';
import 'words_play_screen.dart';
import 'words_style.dart';

class WordsMenuScreen extends ConsumerWidget {
  const WordsMenuScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(activeProfileProvider).words;
    final band = progress.band;
    final topics = ref.watch(wordCatalogProvider).offeredIn(band);
    final theme = Theme.of(context);

    void update(WordsProgress Function(WordsProgress) change) =>
        ref.read(progressRepositoryProvider).updateWords(change);
    void play(WordsPlayArgs args) =>
        Navigator.of(context).pushNamed(AppRoutes.wordsPlay, arguments: args);

    final children = <Widget>[
      Row(
        spacing: AppSpacing.sm,
        children: [
          for (final choice in WordBand.values)
            Expanded(
              child: _LengthToggle(
                key: ValueKey('wordBand-${choice.name}'),
                band: choice,
                selected: choice == band,
                onTap: () => update((w) => w.copyWith(band: choice)),
              ),
            ),
        ],
      ),
      BigButton(
        icon: Icons.shuffle,
        label: surpriseMeLabel,
        onPressed: topics.isEmpty
            ? null
            : () => play(WordsPlayArgs.surprise(band)),
      ),
      SwitchListTile(
        title: Text(showTopicLabel, style: theme.textTheme.bodyLarge),
        value: progress.surpriseHint,
        onChanged: (on) => update((w) => w.copyWith(surpriseHint: on)),
      ),
      if (topics.isEmpty)
        Text(noTopicsMessage, style: theme.textTheme.bodyLarge)
      else
        const SectionHeading(wordTopicsHeading),
      for (final topic in topics)
        _TopicRow(
          topic: topic,
          found:
              progress.topics[WordsProgress.topicKey(topic.id, band)]?.found ??
              0,
          onPlay: () => play(WordsPlayArgs.topic(band, topic.id)),
        ),
    ];

    return ScreenScaffold(
      title: wordsMenuTitle,
      child: WordsTheme(
        child: ContentWidthCap(
          child: ListView.separated(
            itemCount: children.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
            itemBuilder: (_, i) => children[i],
          ),
        ),
      ),
    );
  }
}

/// One word length. Three share a row on a phone, so the number is large and
/// the word *letters* sits under it.
class _LengthToggle extends StatelessWidget {
  const _LengthToggle({
    required this.band,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final WordBand band;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: wordBandLabel(band),
      excludeSemantics: true,
      onTap: onTap,
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          minimumSize: const Size(AppTapTargets.primary, AppTapTargets.primary),
          padding: const EdgeInsets.all(AppSpacing.sm),
          backgroundColor: selected ? colors.primaryContainer : null,
          foregroundColor: selected ? colors.onPrimaryContainer : null,
          side: BorderSide(
            color: selected ? colors.onPrimaryContainer : Colors.transparent,
            width: AppBorders.selected,
          ),
        ),
        // Scaled down rather than wrapped at large text, so that the three
        // buttons stay the same shape.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                wordBandNumbers(band),
                style: const TextStyle(
                  fontSize: AppTypeScale.title,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Text('letters'),
              Icon(
                selected ? Icons.check_circle : Icons.circle_outlined,
                size: AppIconSizes.standard,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One topic, laid out as `DifficultyRow` is, so the Puzzles menus read alike.
class _TopicRow extends StatelessWidget {
  const _TopicRow({
    required this.topic,
    required this.found,
    required this.onPlay,
  });

  final WordTopic topic;
  final int found;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // A Material of its own: a tile paints its fill on the nearest one, and the
    // scaffold's is outside the list, so the fill would scroll over the title.
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        onTap: onPlay,
        minTileHeight: AppTapTargets.primary,
        minVerticalPadding: AppSpacing.md,
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        tileColor: theme.colorScheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
        ),
        leading: Icon(wordTopicIcon(topic.icon), size: AppIconSizes.large),
        title: Text(topic.name, style: theme.textTheme.titleMedium),
        subtitle: Text(
          wordsFoundLabel(found),
          style: theme.textTheme.bodySmall,
        ),
        trailing: const Icon(Icons.chevron_right, size: AppIconSizes.large),
      ),
    );
  }
}
