import 'package:asmr_player/subtitle/offline_translator.dart';
import 'package:flutter_test/flutter_test.dart';

/// Engine palsu: tidak menyentuh ML Kit / tidak mengunduh model asli.
class _FakeEngine implements OfflineTranslateEngine {
  bool jaDownloaded = false;
  bool idDownloaded = false;
  bool failDownload = false;
  bool failTranslate = false;

  @override
  Future<bool> isModelDownloaded(String bcpCode) async =>
      bcpCode == 'ja' ? jaDownloaded : idDownloaded;

  @override
  Future<bool> downloadModel(
    String bcpCode, {
    bool isWifiRequired = true,
  }) async {
    if (failDownload) throw Exception('tidak ada internet');
    if (bcpCode == 'ja') {
      jaDownloaded = true;
    } else {
      idDownloaded = true;
    }
    return true;
  }

  @override
  Future<String> translateText(String text) async {
    if (failTranslate) throw Exception('gagal');
    return 'ID:$text';
  }

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async =>
      translateText(text);

  @override
  Future<void> close() async {}
}

void main() {
  group('OfflineTranslator', () {
    test('tanpa model: translateBatch mengembalikan null', () async {
      final t = OfflineTranslator(engine: _FakeEngine());
      expect(await t.translateBatch(['こんにちは']), isNull);
      expect(await t.checkModels(), isFalse);
    });

    test('setelah unduh kedua model: baris diterjemahkan', () async {
      final engine = _FakeEngine();
      final t = OfflineTranslator(engine: engine);
      expect(await t.downloadModels(), isTrue);
      expect(await t.checkModels(), isTrue);
      final out = await t.translateBatch(['こんにちは', 'ありがとう']);
      expect(out, ['ID:こんにちは', 'ID:ありがとう']);
    });

    test('gagal unduh: downloadModels false, translate tetap null', () async {
      final engine = _FakeEngine()..failDownload = true;
      final t = OfflineTranslator(engine: engine);
      expect(await t.downloadModels(), isFalse);
      expect(await t.translateBatch(['こんにちは']), isNull);
    });

    test('baris yang gagal diterjemahkan kembali apa adanya', () async {
      final engine = _FakeEngine()
        ..jaDownloaded = true
        ..idDownloaded = true
        ..failTranslate = true;
      final t = OfflineTranslator(engine: engine);
      expect(await t.translateBatch(['こんにちは']), ['こんにちは']);
    });

    test('daftar kosong mengembalikan daftar kosong', () async {
      final t = OfflineTranslator(engine: _FakeEngine());
      expect(await t.translateBatch([]), isEmpty);
    });
  });

  group('Mode terjemahan', () {
    test('parse: tidak dikenal / null -> auto', () {
      expect(parseTranslationMode(null), TranslationMode.auto);
      expect(parseTranslationMode('ngawur'), TranslationMode.auto);
      expect(parseTranslationMode('offline'), TranslationMode.offline);
      expect(parseTranslationMode('gemini'), TranslationMode.gemini);
    });

    test('auto tanpa kunci Gemini -> offline; dengan kunci -> gemini', () {
      expect(
        useOfflineTranslator(
          mode: TranslationMode.auto,
          hasGeminiKey: false,
        ),
        isTrue,
      );
      expect(
        useOfflineTranslator(
          mode: TranslationMode.auto,
          hasGeminiKey: true,
        ),
        isFalse,
      );
    });

    test('mode offline selalu offline, mode gemini tidak pernah offline', () {
      expect(
        useOfflineTranslator(
          mode: TranslationMode.offline,
          hasGeminiKey: true,
        ),
        isTrue,
      );
      expect(
        useOfflineTranslator(
          mode: TranslationMode.gemini,
          hasGeminiKey: false,
        ),
        isFalse,
      );
    });
  });
}
