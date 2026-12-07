import 'dart:async';
import 'dart:io';

import 'package:asmr_player/api/asmr_api.dart';
import 'package:asmr_player/app_deps.dart';
import 'package:asmr_player/models/work.dart';
import 'package:asmr_player/player/player_service.dart';
import 'package:asmr_player/services/app_store.dart';
import 'package:asmr_player/services/download_service.dart';
import 'package:asmr_player/subtitle/bergamot_translator.dart';
import 'package:asmr_player/subtitle/model_download_service.dart';
import 'package:asmr_player/subtitle/offline_translator.dart';
import 'package:asmr_player/subtitle/translator.dart';
import 'package:asmr_player/ui/player_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tes v0.9.5 — unduh otomatis model Cina untuk subtitle Cina.
///
/// Akar masalah v0.9.4 (terbukti parent dari baca kode + tes live):
/// `checkModels()` hanya cek ja && id — Fiz punya model itu, jadi gate
/// lolos tanpa peringatan; `checkChineseModels()` (zh && id) hampir
/// pasti false di HP Fiz, dan `run('zh')` mengembalikan baris Cina apa
/// adanya, DIAM-DIAM, tanpa error dan tanpa peringatan. v0.9.5:
/// subtitle Cina memicu unduh otomatis model Cina, progres tampil
/// jujur di player, terjemah ulang otomatis setelah selesai, dan
/// kegagalan ditampilkan jujur + tombol coba lagi.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v0.9.5 — unduh otomatis model Cina', () {
    testWidgets(
      'subtitle Cina memicu unduh model Cina, banner progres tampil, '
      'terjemah ulang otomatis setelah selesai',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final engine = _DelayedZhEngine();
        final deps = await _depsForTest(engine: engine);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox());
          deps.modelDownloadService.dispose();
          await deps.player.dispose();
        });
        await _playTestQueue(deps);
        await tester.pumpWidget(
          MaterialApp(
            home: PlayerPage(
              deps: deps,
              work: const Work(id: _workId, title: 'Work tes Cina'),
            ),
          ),
        );
        await _pumpTimes(tester, 10);
        // Unduhan model Cina berjalan — tepat sekali dipicu.
        expect(engine.zhDownloadCalls, 1);
        expect(
          deps.modelDownloadService.phase,
          ModelDownloadPhase.downloading,
        );
        expect(find.text('Mengunduh model Cina…'), findsOneWidget);
        // Subtitle asli tampil dulu (belum ada terjemahan), tanpa
        // banner gagal — kegagalan tidak boleh ditandai selagi
        // unduhan berjalan.
        expect(find.text('啊啊…活过来了…'), findsWidgets);
        expect(find.textContaining('Terjemahan gagal'), findsNothing);
        // Selesaikan unduhan -> service done -> terjemah ulang
        // otomatis (listener ModelDownloadService).
        engine.completeZhDownload();
        await _pumpTimes(tester, 30);
        expect(
          deps.modelDownloadService.phase,
          ModelDownloadPhase.done,
        );
        expect(find.text('Mengunduh model Cina…'), findsNothing);
        expect(find.text('ID:啊啊…活过来了…'), findsWidgets);
        expect(find.text('ID:好久没呼吸到外面的空气了…'), findsWidgets);
        expect(find.textContaining('Terjemahan gagal'), findsNothing);
        // Hasil terjemahan asli BOLEH di-cache (bukan hasil
        // tak-berubah).
        final cache = deps.store.translationCache;
        expect(
          cache.get(
            '啊啊…活过来了…',
            'v2|offline|zh|Track01.vtt||好久没呼吸到外面的空气了…',
          ),
          'ID:啊啊…活过来了…',
        );
      },
    );

    testWidgets(
      'unduh model Cina hanya dipicu sekali — ganti mode tidak '
      'memicu lagi',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final engine = _ZhMissingEngine();
        final deps = await _depsForTest(engine: engine);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox());
          deps.modelDownloadService.dispose();
          await deps.player.dispose();
        });
        await _playTestQueue(deps);
        await tester.pumpWidget(
          MaterialApp(
            home: PlayerPage(
              deps: deps,
              work: const Work(id: _workId, title: 'Work tes Cina'),
            ),
          ),
        );
        await _pumpTimes(tester, 30);
        expect(engine.zhDownloadCalls, 1);
        expect(find.text('ID:啊啊…活过来了…'), findsWidgets);
        // Ganti mode ke Asli lalu kembali ke Indonesia: tidak ada
        // unduhan baru (guard sekali per track/mode). Pill mode ada
        // di bawah lipatan sheet — gulir dulu supaya bisa ditekan.
        await tester.ensureVisible(find.text('Asli'));
        await tester.tap(find.text('Asli'));
        await _pumpTimes(tester, 5);
        await tester.ensureVisible(find.text('Indonesia'));
        await tester.tap(find.text('Indonesia'));
        await _pumpTimes(tester, 20);
        expect(engine.zhDownloadCalls, 1);
        expect(find.text('ID:啊啊…活过来了…'), findsWidgets);
      },
    );

    testWidgets(
      'unduhan Cina gagal -> pesan jujur + tombol Unduh model Cina, '
      'hasil tak-berubah tidak di-cache',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final engine = _ZhDownloadFailsEngine();
        final deps = await _depsForTest(engine: engine);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox());
          deps.modelDownloadService.dispose();
          await deps.player.dispose();
        });
        await _playTestQueue(deps);
        await tester.pumpWidget(
          MaterialApp(
            home: PlayerPage(
              deps: deps,
              work: const Work(id: _workId, title: 'Work tes Cina'),
            ),
          ),
        );
        await _pumpTimes(tester, 30);
        // Unduhan dicoba 5x (backoff nol di tes) lalu gagal sebagai
        // model opsional — service selesai dengan catatan Cina gagal.
        expect(engine.zhDownloadCalls, 5);
        expect(deps.modelDownloadService.chineseFailed, isTrue);
        // Pesan gagal jujur + tombol unduh model.
        expect(
          find.textContaining('Terjemahan gagal dibuat'),
          findsOneWidget,
        );
        expect(find.text('Unduh model Cina'), findsOneWidget);
        // Teks asli tetap tampil sebagai aslinya (bukan sebagai
        // "Indonesia").
        expect(find.text('啊啊…活过来了…'), findsWidgets);
        // Hasil tak-berubah TIDAK di-cache sebagai terjemahan.
        final cache = deps.store.translationCache;
        expect(
          cache.get(
            '啊啊…活过来了…',
            'v2|offline|zh|Track01.vtt||好久没呼吸到外面的空气了…',
          ),
          isNull,
        );
        expect(
          cache.get(
            '好久没呼吸到外面的空气了…',
            'v2|offline|zh|Track01.vtt|啊啊…活过来了…|',
          ),
          isNull,
        );
        // Ganti mode lalu kembali: tidak ada unduhan otomatis baru
        // (guard), dan kegagalan tetap ditampilkan jujur.
        await tester.ensureVisible(find.text('Asli'));
        await tester.tap(find.text('Asli'));
        await _pumpTimes(tester, 5);
        await tester.ensureVisible(find.text('Indonesia'));
        await tester.tap(find.text('Indonesia'));
        await _pumpTimes(tester, 20);
        expect(engine.zhDownloadCalls, 5);
        expect(
          find.textContaining('Terjemahan gagal dibuat'),
          findsOneWidget,
        );
        // Tombol "Unduh model Cina" mencoba lagi secara eksplisit:
        // unduhan jalan lagi (5 percobaan) lalu gagal lagi dengan
        // pesan yang sama. Banner ada di bawah lipatan sheet — gulir
        // dulu supaya tombol bisa ditekan.
        await tester.ensureVisible(find.text('Unduh model Cina'));
        await tester.tap(find.text('Unduh model Cina'));
        await _pumpTimes(tester, 30);
        expect(engine.zhDownloadCalls, 10);
        expect(
          find.textContaining('Terjemahan gagal dibuat'),
          findsOneWidget,
        );
      },
    );
  });
}

const _workId = 1683351;

/// Isi .vtt asli RJ01683351 Track01 (Simplified Chinese, diambil
/// parent lewat API — 2 baris pertama).
const _vttChinese = '''
WEBVTT

00:00.000 --> 00:03.000
啊啊…活过来了…

00:03.000 --> 00:06.000
好久没呼吸到外面的空气了…
''';

Future<void> _pumpTimes(
  WidgetTester tester,
  int n, [
  Duration step = const Duration(milliseconds: 100),
]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(step);
  }
}

Future<void> _playTestQueue(AppDeps deps) async {
  await deps.player.playQueue(
    [
      QueueItem(
        work: const Work(id: _workId, title: 'Work tes Cina'),
        track: TrackNode(
          type: 'audio',
          title: 'Track01.mp3',
          hash: '1683351/1965833',
          mediaStreamUrl: 'https://cdn.example/a.mp3',
        ),
      ),
    ],
    0,
    streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
  );
}

Future<AppDeps> _depsForTest({
  required OfflineTranslateEngine engine,
}) async {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        final uri = options.uri;
        final path = uri.path;
        if (path.contains('/api/auth/me')) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'token': 'test-token'},
            ),
          );
          return;
        }
        if (path.contains('/api/tracks/')) {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: [
                {
                  'type': 'folder',
                  'title': 'ROOT',
                  'hash': '',
                  'children': [
                    {
                      'type': 'audio',
                      'title': 'Track01.mp3',
                      'hash': '1683351/1965833',
                      'mediaStreamUrl': 'https://cdn.example/a.mp3',
                    },
                    {
                      'type': 'text',
                      'title': 'Track01.vtt',
                      'hash': '1683351/1965844',
                      'mediaStreamUrl': 'https://cdn.example/sub.vtt',
                    },
                  ],
                },
              ],
            ),
          );
          return;
        }
        if (uri.toString() == 'https://cdn.example/sub.vtt') {
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: _vttChinese,
            ),
          );
          return;
        }
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: {
              'works': <dynamic>[],
              'pagination': {'totalCount': 0},
            },
          ),
        );
      },
    ),
  );
  final store = await AppStore.load();
  await store.setSubtitleMode('indonesia');
  final offlineTranslator = OfflineTranslator(engine: engine);
  return AppDeps(
    api: AsmrApi(dio: dio),
    store: store,
    player: PlayerService(playerFactory: () => _V095FakePlayer()),
    downloads: DownloadService(AsmrApi(dio: dio), dio: dio),
    translator: GeminiTranslator(dio: dio),
    offlineTranslator: offlineTranslator,
    modelDownloadService: ModelDownloadService(
      translator: offlineTranslator,
      store: store,
      // Retry tanpa jeda supaya tes tidak menunggu backoff 30 dtk+.
      retryBackoffOverride: [Duration.zero],
    ),
    bergamotTranslator: BergamotTranslator(
      baseDir: Directory.systemTemp.createTempSync('bergamot-v095'),
    ),
  );
}

/// Engine palsu: model Jepang + Indonesia ada, model Cina BELUM ada
/// tapi BISA diunduh (downloadModel('zh') menambahkannya). Jalur
/// bahasa seperti ML Kit asli: hanya jalur yang cocok yang
/// "menerjemahkan" (awalan ID:).
class _ZhMissingEngine implements OfflineTranslateEngine {
  final _downloaded = <String>{'ja', 'id'};
  int zhDownloadCalls = 0;

  @override
  Future<bool> isModelDownloaded(String bcpCode) async =>
      _downloaded.contains(bcpCode);

  @override
  Future<bool> downloadModel(
    String bcpCode, {
    bool isWifiRequired = true,
  }) async {
    if (bcpCode == 'zh') zhDownloadCalls++;
    _downloaded.add(bcpCode);
    return true;
  }

  @override
  Future<String> translateText(String text) async {
    if (OfflineTranslator.isChineseDominant(text)) return text;
    return 'ID:$text';
  }

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async {
    if (sourceBcp == 'zh') {
      if (OfflineTranslator.isChineseDominant(text)) return 'ID:$text';
      return text;
    }
    return translateText(text);
  }

  @override
  Future<void> close() async {}
}

/// Seperti [_ZhMissingEngine], tapi unduhan model Cina menunggu
/// sampai tes memanggil [completeZhDownload] — supaya banner progres
/// sempat diamati sebelum unduhan selesai.
class _DelayedZhEngine implements OfflineTranslateEngine {
  final _downloaded = <String>{'ja', 'id'};
  int zhDownloadCalls = 0;
  Completer<void>? _zhCompleter;
  bool _zhReleased = false;

  void completeZhDownload() {
    _zhReleased = true;
    _zhCompleter?.complete();
  }

  @override
  Future<bool> isModelDownloaded(String bcpCode) async =>
      _downloaded.contains(bcpCode);

  @override
  Future<bool> downloadModel(
    String bcpCode, {
    bool isWifiRequired = true,
  }) async {
    if (bcpCode == 'zh') {
      zhDownloadCalls++;
      if (!_zhReleased) {
        _zhCompleter ??= Completer<void>();
        await _zhCompleter!.future;
      }
      _downloaded.add('zh');
    }
    return true;
  }

  @override
  Future<String> translateText(String text) async {
    if (OfflineTranslator.isChineseDominant(text)) return text;
    return 'ID:$text';
  }

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async {
    if (sourceBcp == 'zh') {
      if (OfflineTranslator.isChineseDominant(text)) return 'ID:$text';
      return text;
    }
    return translateText(text);
  }

  @override
  Future<void> close() async {}
}

/// Seperti [_ZhMissingEngine], tapi unduhan model Cina SELALU gagal
/// (jaringan tidak bisa dijangkau) — untuk jalur kegagalan jujur.
class _ZhDownloadFailsEngine implements OfflineTranslateEngine {
  final _downloaded = <String>{'ja', 'id'};
  int zhDownloadCalls = 0;

  @override
  Future<bool> isModelDownloaded(String bcpCode) async =>
      _downloaded.contains(bcpCode);

  @override
  Future<bool> downloadModel(
    String bcpCode, {
    bool isWifiRequired = true,
  }) async {
    if (bcpCode == 'zh') {
      zhDownloadCalls++;
      throw Exception('SocketException: Failed host lookup');
    }
    _downloaded.add(bcpCode);
    return true;
  }

  @override
  Future<String> translateText(String text) async {
    if (OfflineTranslator.isChineseDominant(text)) return text;
    return 'ID:$text';
  }

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async {
    if (sourceBcp == 'zh') {
      if (OfflineTranslator.isChineseDominant(text)) return 'ID:$text';
      return text;
    }
    return translateText(text);
  }

  @override
  Future<void> close() async {}
}

/// Player palsu minimal untuk tes PlayerPage (hanya anggota yang
/// dipakai PlayerService + PlayerPage).
class _V095FakePlayer extends AudioPlayer {
  final _stateController = StreamController<PlayerState>.broadcast();
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();

  bool playingValue = false;
  Duration positionValue = Duration.zero;
  Duration? durationValue;
  PlayerState playerStateValue = PlayerState(false, ProcessingState.idle);

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  Stream<PlayerState> get playerStateStream => _stateController.stream;

  @override
  Stream<SequenceState> get sequenceStateStream =>
      const Stream<SequenceState>.empty();

  @override
  PlayerState get playerState => playerStateValue;

  @override
  Duration get position => positionValue;

  @override
  Duration? get duration => durationValue;

  @override
  Duration get bufferedPosition => positionValue;

  @override
  double get speed => 1.0;

  @override
  bool get playing => playingValue;

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async =>
      Duration.zero;

  @override
  Future<void> play() async {
    playingValue = true;
  }

  @override
  Future<void> pause() async {
    playingValue = false;
  }

  @override
  Future<void> stop() async {
    playingValue = false;
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    if (position != null) positionValue = position;
  }

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> dispose() async {
    await _stateController.close();
    await _positionController.close();
    await _durationController.close();
  }
}
