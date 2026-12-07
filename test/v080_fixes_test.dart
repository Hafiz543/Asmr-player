import 'dart:async';
import 'dart:io';

import 'package:asmr_player/services/app_store.dart';
import 'package:asmr_player/subtitle/bergamot_translator.dart';
import 'package:asmr_player/subtitle/model_download_service.dart';
import 'package:asmr_player/subtitle/native_translator_engine.dart';
import 'package:asmr_player/subtitle/offline_translator.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.8.0 — perbaikan akar masalah unduhan model offline:
/// MissingPluginException (plugin pihak ketiga gagal terdaftar) +
/// unduhan background tanpa timeout + import model manual Bergamot.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NativeTranslatorEngine (channel suara_asmr_translator)', () {
    const channel = MethodChannel('suara_asmr_translator');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('ping -> true kalau channel merespons', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'ping') return 'ok';
        return null;
      });
      final engine = NativeTranslatorEngine();
      expect(await engine.ping(), isTrue);
    });

    test('ping -> false kalau TIDAK ADA handler (MissingPluginException)',
        () async {
      // Tanpa mock handler, invokeMethod melempar
      // MissingPluginException — persis gejala di HP Fiz v0.7.0.
      final engine = NativeTranslatorEngine();
      expect(await engine.ping(), isFalse);
    });

    test('isModelDownloaded/downloadModel/translate via mock channel',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'isModelDownloaded':
            return true;
          case 'downloadModel':
            return true;
          case 'translate':
            return 'halo';
          default:
            return null;
        }
      });
      final engine = NativeTranslatorEngine();
      expect(await engine.isModelDownloaded('ja'), isTrue);
      expect(
        await engine.downloadModel('ja', isWifiRequired: false),
        isTrue,
      );
      expect(await engine.translateText('こんにちは'), 'halo');
    });
  });

  group('OfflineTranslator: cek model ber-timeout (tidak membeku)', () {
    test('isModelDownloaded menggantung -> false, bukan hang', () async {
      final t = OfflineTranslator(engine: _HangingEngine());
      final sw = Stopwatch()..start();
      final result = await t.isModelDownloadedSafe(
        'ja',
        timeout: const Duration(milliseconds: 100),
      );
      sw.stop();
      expect(result, isFalse);
      expect(sw.elapsedMilliseconds, lessThan(5000));
      expect(t.lastDownloadError, isNotNull);
    });

    test('MissingPluginException saat cek -> diagnosis registrasi', () async {
      final t = OfflineTranslator(engine: _MissingPluginEngine());
      final result = await t.isModelDownloadedSafe('ja');
      expect(result, isFalse);
      expect(t.lastDownloadError, contains('tidak terdaftar'));
    });
  });

  group('ModelDownloadService (background, tanpa timeout 5 menit)', () {
    late AppStore store;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      store = await AppStore.load();
    });

    ModelDownloadService serviceWith(OfflineTranslateEngine engine) {
      return ModelDownloadService(
        translator: OfflineTranslator(engine: engine),
        store: store,
        retryBackoffOverride: const [
          Duration.zero,
          Duration(milliseconds: 10),
          Duration(milliseconds: 10),
          Duration(milliseconds: 10),
          Duration(milliseconds: 10),
        ],
      );
    }

    test('MissingPluginException -> error registrasi, TIDAK retry, '
        'pending dihapus', () async {
      final svc = serviceWith(_MissingPluginEngine());
      await svc.startDownload();
      expect(svc.phase, ModelDownloadPhase.error);
      expect(svc.lastError, contains('tidak terdaftar'));
      expect(svc.lastError, contains('bug build'));
      expect(store.modelDownloadPending, isFalse);
    });

    test('gagal sekali (jaringan) lalu sukses -> done, tanpa timeout',
        () async {
      final svc = serviceWith(_FlakyEngine(failTimes: 1));
      await svc.startDownload();
      expect(svc.phase, ModelDownloadPhase.done);
      expect(svc.modelsReady, isTrue);
      expect(store.modelDownloadPending, isFalse);
    });

    test('startDownload 2x bersamaan -> hanya satu unduhan', () async {
      final engine = _CountingEngine();
      final svc = serviceWith(engine);
      final f1 = svc.startDownload();
      final f2 = svc.startDownload();
      await Future.wait([f1, f2]);
      expect(svc.phase, ModelDownloadPhase.done);
      // Tiap model diunduh tepat 1x — tidak ada unduhan ganda.
      expect(engine.downloadCalls['ja'], 1);
      expect(engine.downloadCalls['id'], 1);
    });

    test('cancel -> phase cancelled + pending dihapus', () async {
      final svc = serviceWith(_SlowEngine());
      final run = svc.startDownload();
      // Beri waktu mulai, lalu batalkan saat unduhan berjalan.
      await Future.delayed(const Duration(milliseconds: 50));
      svc.cancelDownload();
      await run;
      expect(svc.phase, ModelDownloadPhase.cancelled);
      expect(store.modelDownloadPending, isFalse);
    });

    test('resumePending: model sudah siap -> done tanpa unduh', () async {
      await store.setModelDownloadPending(true);
      final svc = serviceWith(_CountingEngine(alreadyDownloaded: true));
      await svc.resumePending();
      expect(svc.phase, ModelDownloadPhase.done);
      expect(store.modelDownloadPending, isFalse);
    });

    test('resumePending: tidak ada flag -> tidak melakukan apa-apa',
        () async {
      final svc = serviceWith(_CountingEngine());
      await svc.resumePending();
      expect(svc.phase, ModelDownloadPhase.idle);
    });

    test('langkah (step) berubah selama unduhan', () async {
      final svc = serviceWith(_SlowEngine());
      final steps = <String>[];
      svc.addListener(() => steps.add(svc.step));
      final run = svc.startDownload();
      await Future.delayed(const Duration(milliseconds: 50));
      svc.cancelDownload();
      await run;
      expect(steps.any((s) => s.contains('Langkah')), isTrue);
      expect(steps.any((s) => s.contains('Jepang')), isTrue);
    });
  });

  group('BergamotTranslator (model manual)', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('bergamot-test');
    });

    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('importFiles: .gz dikenali, di-decompress, status lengkap',
        () async {
      final t = BergamotTranslator(baseDir: Directory('${tmp.path}/bergamot'));
      // Buat file .gz palsu (isi kecil, valid gzip).
      final srcDir = Directory('${tmp.path}/src')..createSync();
      final files = <String>[];
      for (final entry in {
        'model.jaen.intgemm.alphas.bin.gz': 'ja-model',
        'vocab.jaen.spm.gz': 'ja-vocab',
        'lex.50.50.jaen.s2t.bin.gz': 'ja-lex',
        'model.enid.intgemm.alphas.bin.gz': 'en-model',
        'vocab.enid.spm.gz': 'en-vocab',
        'lex.50.50.enid.s2t.bin.gz': 'en-lex',
      }.entries) {
        final f = File('${srcDir.path}/${entry.key}');
        final bytes = gzip.encode(entry.value.codeUnits);
        await f.writeAsBytes(bytes);
        files.add(f.path);
      }
      final result = await t.importFiles(files);
      expect(result.skipped, isEmpty);
      expect(result.imported.length, 6);
      expect(await t.checkModels(), isTrue);
      final status = await t.status();
      expect(status['ja-en'], 'lengkap');
      expect(status['en-id'], 'lengkap');
      // Isi ter-decompress benar.
      final model = File(
        '${tmp.path}/bergamot/ja-en/model.jaen.intgemm.alphas.bin',
      );
      expect(await model.readAsString(), 'ja-model');
    });

    test('importFiles: file tidak dikenal dilewati', () async {
      final t = BergamotTranslator(baseDir: Directory('${tmp.path}/bergamot'));
      final f = File('${tmp.path}/random.txt')
        ..writeAsStringSync('bukan model');
      final result = await t.importFiles([f.path]);
      expect(result.imported, isEmpty);
      expect(result.skipped, contains('random.txt'));
      expect(await t.checkModels(), isFalse);
    });

    test('translateBatch: model belum lengkap -> null', () async {
      final t = BergamotTranslator(baseDir: Directory('${tmp.path}/bergamot'));
      expect(await t.translateBatch(['こんにちは']), isNull);
    });

    test('translateBatch: pivot via engine palsu', () async {
      final t = BergamotTranslator(
        baseDir: Directory('${tmp.path}/bergamot'),
        engine: _FakeMarianEngine(),
      );
      // Tandai model lengkap dengan file kosong.
      for (final key in ['ja-en', 'en-id']) {
        for (final name in BergamotTranslator.modelFiles[key]!.values) {
          final f = File('${tmp.path}/bergamot/$key/$name');
          await f.create(recursive: true);
        }
      }
      final out = await t.translateBatch(['こんにちは']);
      expect(out, ['[ja-en→en-id] こんにちは']);
    });

    test('configFor memuat path absolut model + vocab', () {
      final t = BergamotTranslator(baseDir: Directory('${tmp.path}/bergamot'));
      final cfg = t.configFor('ja-en');
      expect(cfg, contains('model.jaen.intgemm.alphas.bin'));
      expect(cfg, contains('vocab.jaen.spm'));
      expect(cfg, contains('beam-size: 1'));
    });

    test('downloadUrls: 9 URL .gz Mozilla (ja-en base-memory + '
        'zh-en base-memory + en-id)', () {
      final urls = BergamotTranslator.downloadUrls;
      expect(urls.length, 3);
      expect(urls.keys, ['ja-en', 'zh-en', 'en-id']);
      for (final dir in urls.values) {
        expect(dir.length, 3);
        for (final url in dir.values) {
          expect(url, startsWith('https://storage.googleapis.com/'));
          expect(url, endsWith('.gz'));
        }
      }
    });
  });

  group('OfflineTranslator fallback ke Bergamot', () {
    test('ML Kit belum siap + Bergamot siap -> pakai Bergamot', () async {
      final tmp = await Directory.systemTemp.createTemp('bergamot-fallback');
      try {
        final bergamot = BergamotTranslator(
          baseDir: Directory('${tmp.path}/bergamot'),
          engine: _FakeMarianEngine(),
        );
        for (final key in ['ja-en', 'en-id']) {
          for (final name in BergamotTranslator.modelFiles[key]!.values) {
            await File('${tmp.path}/bergamot/$key/$name')
                .create(recursive: true);
          }
        }
        final t = OfflineTranslator(
          engine: _CountingEngine(),
          bergamotFallback: bergamot,
        );
        // _CountingEngine: isModelDownloaded false -> ML Kit tidak siap.
        final out = await t.translateBatch(['こんにちは']);
        expect(out, ['[ja-en→en-id] こんにちは']);
      } finally {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      }
    });
  });
}

/// Engine yang isModelDownloaded-nya TIDAK PERNAH selesai
/// (simulasi Play Services menggantung — gejala v0.7.0).
class _HangingEngine implements OfflineTranslateEngine {
  @override
  Future<bool> isModelDownloaded(String bcpCode) =>
      Completer<bool>().future;

  @override
  Future<bool> downloadModel(String bcpCode, {bool isWifiRequired = false}) =>
      Future.value(true);

  @override
  Future<String> translateText(String text) async => text;

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async =>
      translateText(text);

  @override
  Future<void> close() async {}
}

/// Engine yang selalu melempar MissingPluginException — simulasi
/// plugin tidak terdaftar (gejala di HP Fiz v0.7.0).
class _MissingPluginEngine implements OfflineTranslateEngine {
  @override
  Future<bool> isModelDownloaded(String bcpCode) async {
    throw MissingPluginException(
      'No implementation found for method nlp#manageLanguageModelModels '
      'on channel google_mlkit_on_device_translator',
    );
  }

  @override
  Future<bool> downloadModel(String bcpCode, {bool isWifiRequired = false}) async {
    throw MissingPluginException(
      'No implementation found for method nlp#manageLanguageModelModels '
      'on channel google_mlkit_on_device_translator',
    );
  }

  @override
  Future<String> translateText(String text) async => text;

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async =>
      translateText(text);

  @override
  Future<void> close() async {}
}

/// Engine yang gagal [failTimes] kali pertama lalu sukses.
class _FlakyEngine implements OfflineTranslateEngine {
  _FlakyEngine({this.failTimes = 0});

  final int failTimes;
  int calls = 0;
  final _downloaded = <String>{};

  @override
  Future<bool> isModelDownloaded(String bcpCode) async =>
      _downloaded.contains(bcpCode);

  @override
  Future<bool> downloadModel(String bcpCode, {bool isWifiRequired = false}) async {
    calls++;
    if (calls <= failTimes) {
      throw const SocketException('jaringan putus');
    }
    _downloaded.add(bcpCode);
    return true;
  }

  @override
  Future<String> translateText(String text) async => text;

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async =>
      translateText(text);

  @override
  Future<void> close() async {}
}

/// Engine penghitung panggilan (untuk uji no-duplikat + siap).
class _CountingEngine implements OfflineTranslateEngine {
  _CountingEngine({this.alreadyDownloaded = false});

  final bool alreadyDownloaded;
  final downloadCalls = <String, int>{};
  final _downloaded = <String>{};

  @override
  Future<bool> isModelDownloaded(String bcpCode) async =>
      alreadyDownloaded || _downloaded.contains(bcpCode);

  @override
  Future<bool> downloadModel(String bcpCode, {bool isWifiRequired = false}) async {
    downloadCalls[bcpCode] = (downloadCalls[bcpCode] ?? 0) + 1;
    _downloaded.add(bcpCode);
    return true;
  }

  @override
  Future<String> translateText(String text) async => text;

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async =>
      translateText(text);

  @override
  Future<void> close() async {}
}

/// Engine lambat: downloadModel menunggu 500ms (untuk uji cancel).
class _SlowEngine implements OfflineTranslateEngine {
  @override
  Future<bool> isModelDownloaded(String bcpCode) async => false;

  @override
  Future<bool> downloadModel(String bcpCode, {bool isWifiRequired = false}) async {
    await Future.delayed(const Duration(milliseconds: 500));
    return true;
  }

  @override
  Future<String> translateText(String text) async => text;

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async =>
      translateText(text);

  @override
  Future<void> close() async {}
}

/// Marian engine palsu: pivot mengembalikan teks bertanda.
class _FakeMarianEngine implements MarianEngine {
  @override
  Future<void> initializeService() async {}

  @override
  Future<void> loadModel(String config, String key) async {}

  @override
  Future<List<String>> pivotMultiple(
    List<String> inputs,
    String firstKey,
    String secondKey,
  ) async =>
      inputs.map((t) => '[$firstKey→$secondKey] $t').toList();
}
