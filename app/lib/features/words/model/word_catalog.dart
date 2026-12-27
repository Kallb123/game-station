// The word bank as the rest of the app sees it: immutable values, no Flutter
// (`PLAN-phase-11-words.md` §4.2).

/// A topic is offered in a band only with this many words there, so a child
/// sees ten different words before a repeat.
const int minWordsPerBand = 10;

/// The only pack and index `format` this code reads.
const int wordPackFormat = 1;

/// The shortest and longest words a pack may hold. Seven is the widest row
/// whose cells stay near 40 dp on a 360 dp phone (§2).
const int minWordLength = 3;
const int maxWordLength = 7;

/// A choice of word length. Stored in saves by [name], so the names are frozen
/// once shipped (§3); which lengths each covers is not.
enum WordBand {
  /// 3 or 4 letters, the default.
  short(3, 4),

  /// 5 letters.
  medium(5, 5),

  /// 6 or 7 letters.
  long(6, 7);

  const WordBand(this.minLength, this.maxLength);

  /// The fewest letters a word in this band has.
  final int minLength;

  /// The most letters a word in this band has.
  final int maxLength;

  /// Whether [word] is in this band.
  bool holds(String word) =>
      word.length >= minLength && word.length <= maxLength;
}

/// One pack file: a topic and its words.
class WordTopic {
  /// Creates a topic; [words] is copied so the value stays immutable.
  WordTopic({
    required this.id,
    required this.name,
    required this.icon,
    required List<String> words,
  }) : words = List.unmodifiable(words);

  /// The pack's file name without `.json`. Frozen once shipped (§3).
  final String id;

  /// The name shown on the menu and, as the hint, over the board.
  final String name;

  /// A key into `wordTopicIcons` (`words_style.dart`).
  final String icon;

  /// Every word, lowercase, in file order.
  final List<String> words;

  /// This topic's words in [band], sorted, so that the order a seed gives does
  /// not depend on how the pack file lists them (§4.3).
  List<String> wordsIn(WordBand band) =>
      words.where(band.holds).toList()..sort();

  /// Whether there are enough words in [band] to play.
  bool isOfferedIn(WordBand band) =>
      words.where(band.holds).length >= minWordsPerBand;
}

/// Every loaded topic, in menu order.
class WordCatalog {
  /// Creates a catalog from [topics] already in menu order.
  WordCatalog({required List<WordTopic> topics})
    : topics = List.unmodifiable(topics);

  /// A catalog with nothing in it; what a failed load yields.
  WordCatalog.empty() : this(topics: const []);

  /// Topics in menu order.
  final List<WordTopic> topics;

  /// The topics a child can play in [band], in menu order.
  List<WordTopic> offeredIn(WordBand band) => [
    for (final t in topics)
      if (t.isOfferedIn(band)) t,
  ];
}
