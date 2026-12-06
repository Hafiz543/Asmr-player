import 'package:asmr_player/subtitle/translator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TranslationCache', () {
    test('put/get dengan konteks berbeda dibedakan', () {
      final cache = TranslationCache();
      cache.put('こんにちは', 'a|b', 'Halo');
      expect(cache.get('こんにちは', 'a|b'), 'Halo');
      expect(cache.get('こんにちは', 'x|y'), isNull);
      expect(cache.get('さようなら', 'a|b'), isNull);
      expect(cache.length, 1);
    });

    test('round-trip JSON', () {
      final cache = TranslationCache();
      cache.put('a', 'c', 'b');
      final restored =
          TranslationCache.fromJson(cache.toJson().cast<String, dynamic>());
      expect(restored.get('a', 'c'), 'b');
    });
  });

  group('GeminiTranslator._parseNumbered (via translate fallback)', () {
    test('tanpa kunci API mengembalikan teks asli', () async {
      final t = GeminiTranslator();
      final out = await t.translateBatch(['こんにちは'], '');
      expect(out, ['こんにちは']);
    });
  });
}
