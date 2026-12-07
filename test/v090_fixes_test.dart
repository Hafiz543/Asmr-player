import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:asmr_player/models/work.dart';
import 'package:asmr_player/player/player_service.dart';
import 'package:asmr_player/services/app_store.dart';
import 'package:asmr_player/subtitle/bergamot_translator.dart';
import 'package:asmr_player/subtitle/model_download_service.dart';
import 'package:asmr_player/subtitle/offline_translator.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.9.0 — perbaikan dua laporan Fiz di HP (APK v0.8.4):
/// 1. Pemutaran gagal "just_audio_background supports only a single
///    player instance" (P0): player malas + tunggal, serialisasi
///    _playCurrent (generasi), pemulihan satu kali.
/// 2. Terjemahan offline judul track (P1): fallback Cina zh→id di
///    ML Kit + Bergamot, import multi-file, urutan unduhan 3 model.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  QueueItem item(String hash, String title) => QueueItem(
        work: const Work(id: 1707990, title: 'Work tes'),
        track: TrackNode(
          type: 'audio',
          title: title,
          hash: hash,
          mediaStreamUrl: 'https://cdn.example/$hash.mp3',
        ),
      );

  group('PlayerService malas + tunggal (v0.9.0)', () {
    test('player belum dibuat sebelum first play', () async {
      var created = 0;
      final svc = PlayerService(
        backgroundInitFuture: Future.value(),
        playerFactory: () {
          created++;
          return _FakeAudioPlayer();
        },
      );
      expect(svc.hasPlayer, isFalse);
      expect(svc.player, isNull);
      final p1 = await svc.ensurePlayer();
      final p2 = await svc.ensurePlayer();
      expect(svc.hasPlayer, isTrue);
      expect(identical(p1, p2), isTrue);
      // Factory hanya dipanggil sekali — tidak ada player kedua.
      expect(created, 1);
    });

    test('init background gagal -> player tetap dibuat', () async {
      final svc = PlayerService(
        backgroundInitFuture:
            Future<void>.error(Exception('init gagal')),
        playerFactory: _FakeAudioPlayer.new,
      );
      final p = await svc.ensurePlayer();
      expect(p, isA<AudioPlayer>());
      expect(svc.hasPlayer, isTrue);
    });

    test('init background menggantung -> timeout lalu player dibuat',
        () async {
      final svc = PlayerService(
        backgroundInitFuture: Completer<void>().future,
        initWaitTimeout: const Duration(milliseconds: 50),
        playerFactory: _FakeAudioPlayer.new,
      );
      final sw = Stopwatch()..start();
      await svc.ensurePlayer();
      sw.stop();
      expect(svc.hasPlayer, isTrue);
      // Tidak menunggu init selamanya (jauh di bawah 10 detik).
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
    });
  });

  group('Serialisasi _playCurrent (generasi, v0.9.0)', () {
    test('tap track baru saat load lama jalan -> hanya track baru '
        'yang di-play', () async {
      final fake = _FakeAudioPlayer()..setSourceDelayMs = 100;
      final svc = PlayerService(
        backgroundInitFuture: Future.value(),
        playerFactory: () => fake,
      );
      final items = [item('a', 'Track A'), item('b', 'Track B')];
      // Percobaan A (track A) dimulai, TIDAK ditunggu; beri waktu
      // 20 mdtk supaya A benar-benar sedang load (setAudioSource
      // 100 mdtk) saat B menyusul.
      final fA = svc.playQueue(
        items,
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      await Future.delayed(const Duration(milliseconds: 20));
      // Percobaan B (track B) langsung menyusul.
      final fB = svc.playQueue(
        items,
        1,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      await Future.wait([fA, fB]);
      expect(svc.current?.track.hash, 'b');
      expect(svc.playbackError, isNull);
      // play() hanya dipanggil sekali — untuk track B. Percobaan A
      // yang kedaluwarsa abort sebelum play().
      expect(fake.playCount, 1);
      expect(fake.lastPlayedUri, contains('b.mp3'));
      // setAudioSource dipanggil untuk kedua percobaan (A sempat
      // mulai load), tapi hanya B yang sampai ke play().
      expect(fake.setSourceUris, ['https://cdn.example/a.mp3',
        'https://cdn.example/b.mp3']);
    });

    test('Coba lagi (retry) membatalkan percobaan lama', () async {
      final fake = _FakeAudioPlayer()..setSourceDelayMs = 100;
      final svc = PlayerService(
        backgroundInitFuture: Future.value(),
        playerFactory: () => fake,
      );
      final items = [item('a', 'Track A')];
      final f1 = svc.playQueue(
        items,
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      final f2 = svc.retryCurrent();
      await Future.wait([f1, f2]);
      expect(svc.playbackError, isNull);
      expect(fake.playCount, 1);
    });
  });

  group('Pemulihan single player instance (v0.9.0, diubah v0.9.1)', () {
    // v0.9.1: pemulihan TIDAK LAGI dispose + buat player baru —
    // _recreatePlayer() dihapus karena justru melahirkan player
    // kedua (lihat doc PlayerService). Pemulihan kini stop() lalu
    // setAudioSource ulang pada instance YANG SAMA.
    test('isSinglePlayerInstanceError mengenali pesannya', () {
      expect(
        PlayerService.isSinglePlayerInstanceError(
          PlatformException(
            code: 'error',
            message: 'just_audio_background supports only a single '
                'player instance',
          ),
        ),
        isTrue,
      );
      expect(
        PlayerService.isSinglePlayerInstanceError(
          PlatformException(code: 'error', message: 'lain'),
        ),
        isFalse,
      );
      expect(
        PlayerService.isSinglePlayerInstanceError(Exception('gagal')),
        isFalse,
      );
    });

    test('error sekali -> stop + setAudioSource ulang di instance '
        'yang sama, track jalan (v0.9.1)', () async {
      final fakes = <_FakeAudioPlayer>[];
      var created = 0;
      final svc = PlayerService(
        backgroundInitFuture: Future.value(),
        playerFactory: () {
          created++;
          // Hanya percobaan setAudioSource PERTAMA yang melempar;
          // percobaan ulang pada instance yang sama harus sukses.
          final f = _FakeAudioPlayer()
            ..throwSingleInstanceOnce = created == 1;
          fakes.add(f);
          return f;
        },
      );
      final items = [item('a', 'Track A')];
      await svc.playQueue(
        items,
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      expect(svc.playbackError, isNull);
      // v0.9.1: TETAP SATU player — tidak ada dispose, tidak ada
      // player kedua. Pemulihan memakai stop() + retry.
      expect(created, 1);
      expect(fakes.length, 1);
      expect(fakes[0].disposed, isFalse);
      expect(fakes[0].stopCount, greaterThanOrEqualTo(1));
      expect(fakes[0].playCount, 1);
      expect(svc.hasPlayer, isTrue);
    });

    test('error terus-menerus -> pulih sekali saja lalu error jujur, '
        'tetap satu player (v0.9.1)', () async {
      var created = 0;
      final svc = PlayerService(
        backgroundInitFuture: Future.value(),
        playerFactory: () {
          created++;
          return _FakeAudioPlayer()..throwSingleInstanceAlways = true;
        },
      );
      final items = [item('a', 'Track A')];
      await svc.playQueue(
        items,
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      expect(svc.playbackError, isNotNull);
      // v0.9.1: tepat 1 player — pemulihan tidak pernah membuat
      // player baru, berapa pun kegagalannya.
      expect(created, 1);
    });
  });

  group('Bergamot zh-en (v0.9.0)', () {
    test('downloadUrls zh-en persis dari registry Mozilla', () {
      const base = 'https://storage.googleapis.com/'
          'moz-fx-translations-data--303e-prod-translations-data';
      const variant =
          'models/zh-en/cjk_retrain_base-memory_cNY_yaJCStGwnTeXgW8A5w'
          '/exported';
      final urls = BergamotTranslator.downloadUrls[BergamotTranslator.zhEnKey]!;
      expect(urls['model'], '$base/$variant/model.zhen.intgemm.alphas.bin.gz');
      expect(urls['vocab'], '$base/$variant/vocab.zhen.spm.gz');
      expect(urls['lex'], '$base/$variant/lex.50.50.zhen.s2t.bin.gz');
    });

    test('modelFiles zh-en + configFor memakai nama zhen', () {
      expect(
        BergamotTranslator.modelFiles[BergamotTranslator.zhEnKey],
        {
          'model': 'model.zhen.intgemm.alphas.bin',
          'vocab': 'vocab.zhen.spm',
          'lex': 'lex.50.50.zhen.s2t.bin',
        },
      );
      final tmp = Directory.systemTemp.createTempSync();
      try {
        final t = BergamotTranslator(baseDir: tmp);
        expect(
          t.configFor(BergamotTranslator.zhEnKey),
          contains('model.zhen.intgemm.alphas.bin'),
        );
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });

    test('import ke-9 file sekaligus -> semua arah lengkap', () async {
      final tmp = Directory.systemTemp.createTempSync();
      try {
        final t = BergamotTranslator(baseDir: tmp);
        final src = Directory('${tmp.path}/src')..createSync();
        final names = <String>[
          'model.jaen.intgemm.alphas.bin.gz',
          'vocab.jaen.spm.gz',
          'lex.50.50.jaen.s2t.bin.gz',
          'model.zhen.intgemm.alphas.bin.gz',
          'vocab.zhen.spm.gz',
          'lex.50.50.zhen.s2t.bin.gz',
          'model.enid.intgemm.alphas.bin.gz',
          'vocab.enid.spm.gz',
          'lex.50.50.enid.s2t.bin.gz',
        ];
        final paths = <String>[];
        for (final name in names) {
          final f = File('${src.path}/$name');
          await f.writeAsBytes(gzip.encode(utf8.encode('isi $name')));
          paths.add(f.path);
        }
        final result = await t.importFiles(paths);
        expect(result.imported, hasLength(9));
        expect(result.skipped, isEmpty);
        final status = await t.status();
        expect(status[BergamotTranslator.jaEnKey], 'lengkap');
        expect(status[BergamotTranslator.zhEnKey], 'lengkap');
        expect(status[BergamotTranslator.enIdKey], 'lengkap');
        expect(await t.checkModels(), isTrue);
        expect(await t.checkChineseModels(), isTrue);
      } finally {
        await tmp.delete(recursive: true);
      }
    });

    test('translateBatchFrom zh memakai pivot zh-en -> en-id', () async {
      final tmp = Directory.systemTemp.createTempSync();
      try {
        final engine = _FakeMarianEngine();
        final t = BergamotTranslator(baseDir: tmp, engine: engine);
        // Tulis file model Cina + Inggris langsung (tanpa .gz).
        for (final entry in {
          'zh-en': BergamotTranslator.modelFiles[BergamotTranslator.zhEnKey]!,
          'en-id': BergamotTranslator.modelFiles[BergamotTranslator.enIdKey]!,
        }.entries) {
          final dir = Directory('${tmp.path}/${entry.key}')..createSync(recursive: true);
          for (final name in entry.value.values) {
            await File('${dir.path}/$name').writeAsString('x');
          }
        }
        final out = await t.translateBatchFrom(
          ['视频1 相爱'],
          'zh',
        );
        expect(out, ['[zh→id] 视频1 相爱']);
        expect(engine.pivotCalls, [
          ('zh-en', 'en-id'),
        ]);
        // Tanpa model Cina -> null (bukan crash).
        final t2 = BergamotTranslator(
          baseDir: Directory.systemTemp.createTempSync(),
          engine: engine,
        );
        expect(await t2.translateBatchFrom(['视频'], 'zh'), isNull);
      } finally {
        await tmp.delete(recursive: true);
      }
    });
  });

  group('translateBatch fallback Cina (v0.9.0)', () {
    test('ja tidak berubah -> zh dipakai; tanpa flag tetap asli',
        () async {
      final engine = _ZhFallbackEngine();
      final t = OfflineTranslator(engine: engine);
      const title = '视频1 相爱.mp3';
      expect(
        await t.translateBatch([title], tryChineseFallback: true),
        ['[zh] $title'],
      );
      expect(
        await t.translateBatch([title]),
        [title],
      );
    });

    test('ja sudah berubah -> zh TIDAK dipanggil ulang', () async {
      final engine = _ZhFallbackEngine();
      final t = OfflineTranslator(engine: engine);
      final out = await t.translateBatch(
        ['こんにちは', '视频1 相爱.mp3'],
        tryChineseFallback: true,
      );
      expect(out, ['[ja] こんにちは', '[zh] 视频1 相爱.mp3']);
      expect(engine.zhCalls, ['视频1 相爱.mp3']);
    });

    test('zh lewat Bergamot kalau model ML Kit Cina belum siap',
        () async {
      final tmp = Directory.systemTemp.createTempSync();
      try {
        // ML Kit: ja+id siap, zh belum. translateText (ja) tidak
        // mengubah judul Cina.
        final engine = _JaOnlyEngine();
        final bergamot = BergamotTranslator(
          baseDir: tmp,
          engine: _FakeMarianEngine(),
        );
        for (final entry in {
          'zh-en': BergamotTranslator.modelFiles[BergamotTranslator.zhEnKey]!,
          'en-id': BergamotTranslator.modelFiles[BergamotTranslator.enIdKey]!,
        }.entries) {
          final dir = Directory('${tmp.path}/${entry.key}')..createSync(recursive: true);
          for (final name in entry.value.values) {
            await File('${dir.path}/$name').writeAsString('x');
          }
        }
        final t = OfflineTranslator(
          engine: engine,
          bergamotFallback: bergamot,
        );
        expect(
          await t.translateBatch(
            ['视频1 相爱.mp3'],
            tryChineseFallback: true,
          ),
          ['[zh→id] 视频1 相爱.mp3'],
        );
      } finally {
        await tmp.delete(recursive: true);
      }
    });
  });

  group('ModelDownloadService urutan 3 model (v0.9.0)', () {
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

    test('unduh berurutan Jepang -> Cina -> Indonesia', () async {
      final engine = _OrderEngine();
      final svc = serviceWith(engine);
      await svc.startDownload();
      expect(svc.phase, ModelDownloadPhase.done);
      expect(engine.downloadOrder, ['ja', 'zh', 'id']);
      expect(svc.step, contains('Model siap'));
    });

    test('Cina gagal -> tetap done, Jepang + Indonesia siap', () async {
      final engine = _OrderEngine(failZh: true);
      final svc = serviceWith(engine);
      await svc.startDownload();
      expect(svc.phase, ModelDownloadPhase.done);
      expect(svc.step, contains('model Cina tidak terunduh'));
    });
  });
}

/// Player palsu untuk uji PlayerService tanpa platform asli.
/// setAudioSource menunda [setSourceDelayMs] (simulasi load
/// in-flight) dan bisa melempar error "single player instance".
class _FakeAudioPlayer extends AudioPlayer {
  int setSourceDelayMs = 0;
  bool throwSingleInstanceOnce = false;
  bool throwSingleInstanceAlways = false;
  final List<String> setSourceUris = [];
  int playCount = 0;
  String? lastPlayedUri;
  int stopCount = 0;
  bool disposed = false;
  bool _playing = false;

  @override
  Stream<Duration> get positionStream => const Stream<Duration>.empty();

  @override
  Stream<Duration?> get durationStream =>
      const Stream<Duration?>.empty();

  @override
  Stream<PlayerState> get playerStateStream =>
      const Stream<PlayerState>.empty();

  @override
  Stream<SequenceState> get sequenceStateStream =>
      const Stream<SequenceState>.empty();

  @override
  Duration? get duration => null;

  @override
  bool get playing => _playing;

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    final uri = (audioSource as UriAudioSource).uri.toString();
    setSourceUris.add(uri);
    if (throwSingleInstanceAlways ||
        throwSingleInstanceOnce) {
      throwSingleInstanceOnce = false;
      throw PlatformException(
        code: 'error',
        message: 'just_audio_background supports only a single '
            'player instance',
      );
    }
    if (setSourceDelayMs > 0) {
      await Future.delayed(Duration(milliseconds: setSourceDelayMs));
    }
    lastPlayedUri = uri;
    return Duration.zero;
  }

  @override
  Future<void> play() async {
    playCount++;
    _playing = true;
  }

  @override
  Future<void> pause() async {
    _playing = false;
  }

  @override
  Future<void> stop() async {
    stopCount++;
    _playing = false;
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

/// Engine ML Kit palsu: ja mengembalikan input apa adanya untuk
/// judul Cina dan '[ja] ...' untuk Jepang; zh mengembalikan
/// '[zh] ...'. Semua model dilaporkan siap.
class _ZhFallbackEngine implements OfflineTranslateEngine {
  final List<String> zhCalls = [];

  @override
  Future<bool> isModelDownloaded(String bcpCode) async => true;

  @override
  Future<bool> downloadModel(String bcpCode,
          {bool isWifiRequired = false}) async =>
      true;

  @override
  Future<String> translateText(String text) async {
    if (text.contains('视频')) return text;
    return '[ja] $text';
  }

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async {
    zhCalls.add(text);
    if (sourceBcp == 'zh') return '[zh] $text';
    return text;
  }

  @override
  Future<void> close() async {}
}

/// Engine ML Kit palsu: hanya ja+id siap (zh belum); translateText
/// tidak pernah mengubah teks (simulasi judul Cina yang tidak
/// dikenal jalur Jepang).
class _JaOnlyEngine implements OfflineTranslateEngine {
  @override
  Future<bool> isModelDownloaded(String bcpCode) async =>
      bcpCode == 'ja' || bcpCode == 'id';

  @override
  Future<bool> downloadModel(String bcpCode,
          {bool isWifiRequired = false}) async =>
      true;

  @override
  Future<String> translateText(String text) async => text;

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async =>
      translateText(text);

  @override
  Future<void> close() async {}
}

/// Engine Marian palsu: pivot mengembalikan '[zh→id] ...' untuk
/// arah zh-en dan '[ja-en→en-id] ...' untuk ja-en.
class _FakeMarianEngine implements MarianEngine {
  final List<(String, String)> pivotCalls = [];

  @override
  Future<void> initializeService() async {}

  @override
  Future<void> loadModel(String config, String key) async {}

  @override
  Future<List<String>> pivotMultiple(
    List<String> inputs,
    String firstKey,
    String secondKey,
  ) async {
    pivotCalls.add((firstKey, secondKey));
    final prefix = firstKey == 'zh-en' ? '[zh→id]' : '[ja-en→en-id]';
    return inputs.map((t) => '$prefix $t').toList();
  }
}

/// Engine penghitung urutan unduhan (opsional gagal di 'zh').
class _OrderEngine implements OfflineTranslateEngine {
  _OrderEngine({this.failZh = false});

  final bool failZh;
  final List<String> downloadOrder = [];
  final _downloaded = <String>{};

  @override
  Future<bool> isModelDownloaded(String bcpCode) async =>
      _downloaded.contains(bcpCode);

  @override
  Future<bool> downloadModel(String bcpCode,
      {bool isWifiRequired = false}) async {
    downloadOrder.add(bcpCode);
    if (failZh && bcpCode == 'zh') {
      throw const SocketException('gagal unduh zh');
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
