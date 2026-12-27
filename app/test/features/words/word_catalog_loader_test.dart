// The loader never throws and leaves out only what is broken
// (`PLAN-phase-11-words.md` §4.2, `AGENTS.md`).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zibo_games/features/words/data/word_catalog_loader.dart';
import 'package:zibo_games/features/words/model/word_catalog.dart';

import 'word_bank_check.dart';

class _FakeBundle extends CachingAssetBundle {
  _FakeBundle(this.files);

  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final text = files[key];
    if (text == null) throw FlutterError('Unable to load asset: $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(text)));
  }
}

Future<List<String>> _loadIds(Map<String, String> files) async {
  final catalog = await WordCatalogLoader(
    bundle: _FakeBundle({
      for (final e in files.entries) 'assets/words/store/${e.key}': e.value,
    }),
  ).load();
  return [for (final t in catalog.topics) t.id];
}

String _pack(String id) => jsonEncode({
  'format': 1,
  'id': id,
  'name': id,
  'icon': 'pets',
  'words': ['cat'],
});

const _index = '{"format": 1, "topics": ["b", "bad", "ghost", "a"]}';

void main() {
  test('keeps the index order and skips a broken and a missing pack', () async {
    expect(
      await _loadIds({
        'index.json': _index,
        'a.json': _pack('a'),
        'b.json': _pack('b'),
        'bad.json': '{"format": 1,',
      }),
      ['b', 'a'],
    );
  });

  test('a missing or broken index is an empty catalog', () async {
    expect(await _loadIds({'a.json': _pack('a')}), isEmpty);
    expect(await _loadIds({'index.json': '[]', 'a.json': _pack('a')}), isEmpty);
  });

  test(
    'the real bundle carries every topic, offered at every length',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final catalog = await WordCatalogLoader().load();
      final onDisk = readWordBank(Directory(wordsAssetDirectory));
      expect(catalog.topics.map((t) => t.id), onDisk.topics.map((t) => t.id));
      for (final band in WordBand.values) {
        expect(catalog.offeredIn(band), hasLength(8), reason: band.name);
      }
    },
  );
}
