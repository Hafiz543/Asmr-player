import 'dart:async';
import 'dart:io';

import 'package:asmr_player/api/asmr_api.dart';
import 'package:asmr_player/app_deps.dart';
import 'package:asmr_player/models/work.dart';
import 'package:asmr_player/player/player_service.dart';
import 'package:asmr_player/services/app_store.dart';
import 'package:asmr_player/services/download_service.dart';
import 'package:asmr_player/services/file_access.dart';
import 'package:asmr_player/subtitle/bergamot_translator.dart';
import 'package:asmr_player/subtitle/model_download_service.dart';
import 'package:asmr_player/subtitle/offline_translator.dart';
import 'package:asmr_player/subtitle/translator.dart';
import 'package:asmr_player/ui/home_page.dart';
import 'package:asmr_player/ui/player_page.dart';
import 'package:asmr_player/ui/widgets.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tes v0.9.4 — 5 bug dari tes HP Fiz v0.9.3.
///
/// A. Subtitle tetap Cina walau mode Indonesia.
/// B. Pill tag/VA di detail tidak bisa dipencet.
/// C. Kartu katalog memotong baris tag ketiga.
/// D. Mini player tidak bisa di-swipe ke atas ke full player.
/// E. Fitur file lokal tidak bisa dipakai (tidak ada izin file).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Bug A — subtitle Cina harus lewat jalur Cina', () {
    test('tanpa tryChineseFallback baris Cina kembali apa adanya '
        '(perilaku bug v0.9.3)', () async {
      final t = OfflineTranslator(engine: _LangAwareEngine());
      final out = await t.translateBatch(['經紀人先生工作到這麼晚辛苦啦']);
      expect(out, ['經紀人先生工作到這麼晚辛苦啦']);
    });

    test('dengan tryChineseFallback baris Cina diterjemahkan', () async {
      final t = OfflineTranslator(engine: _LangAwareEngine());
      final out = await t.translateBatch(
        ['經紀人先生工作到這麼晚辛苦啦'],
        tryChineseFallback: true,
      );
      expect(out, ['ID:經紀人先生工作到這麼晚辛苦啦']);
    });

    test('baris Jepang tetap lewat jalur Jepang di kedua mode', () async {
      final t = OfflineTranslator(engine: _LangAwareEngine());
      const line = 'こんにちは、元気ですか';
      expect(await t.translateBatch([line]), ['ID:$line']);
      expect(
        await t.translateBatch([line], tryChineseFallback: true),
        ['ID:$line'],
      );
    });

    test('isChineseDominant: Cina murni true, Jepang berkana false',
        () {
      expect(OfflineTranslator.isChineseDominant('經紀人先生'), isTrue);
      expect(OfflineTranslator.isChineseDominant('こんにちは世界'), isFalse);
      expect(OfflineTranslator.isChineseDominant('私は学生です'), isFalse);
      // Kanji murni tanpa kana — tidak bisa dibedakan dari Cina.
      expect(OfflineTranslator.isChineseDominant('了解'), isTrue);
      expect(OfflineTranslator.isChineseDominant('abc'), isFalse);
      expect(OfflineTranslator.isChineseDominant(''), isFalse);
    });

    test('isRealTranslation: hasil tak-berubah bukan terjemahan', () {
      expect(OfflineTranslator.isRealTranslation('abc', 'abc'), isFalse);
      expect(OfflineTranslator.isRealTranslation('abc', ' abc '), isFalse);
      expect(OfflineTranslator.isRealTranslation('abc', ''), isFalse);
      expect(OfflineTranslator.isRealTranslation('abc', 'xyz'), isTrue);
      expect(
        OfflineTranslator.isRealTranslation('經紀人', 'ID:經紀人'),
        isTrue,
      );
    });

    test('cjkRatio: 0 untuk latin, 1 untuk CJK murni', () {
      expect(OfflineTranslator.cjkRatio('abc'), 0);
      expect(OfflineTranslator.cjkRatio('中文'), 1);
      expect(OfflineTranslator.cjkRatio('中文ab'), 0.5);
    });
  });

  group('Bug B — pill tag/VA di detail', () {
    testWidgets('tagPill: tap -> request + pop halaman detail',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final deps = await _depsForTest();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => Scaffold(
                        body: Center(
                          child: tagPill(
                            context,
                            deps,
                            const TagRef(id: '122', name: 'Test Tag'),
                          ),
                        ),
                      ),
                    ),
                  ),
                  child: const Text('Buka detail'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Buka detail'));
      await tester.pumpAndSettle();
      expect(find.text('Test Tag'), findsOneWidget);
      await tester.tap(find.text('Test Tag'));
      await tester.pumpAndSettle();
      // Detail tertutup, kembali ke halaman sebelumnya.
      expect(find.text('Test Tag'), findsNothing);
      expect(find.text('Buka detail'), findsOneWidget);
      final req = deps.catalogRefRequest.value;
      expect(req, isNotNull);
      expect(req!.kind, 'tag');
      expect(req.id, '122');
    });

    testWidgets('vaPill: tap -> request + pop halaman detail',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final deps = await _depsForTest();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => Scaffold(
                        body: Center(
                          child: vaPill(
                            context,
                            deps,
                            const NamedRef(id: 'uuid-va', name: 'VA Tes'),
                            0,
                          ),
                        ),
                      ),
                    ),
                  ),
                  child: const Text('Buka detail'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Buka detail'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('VA Tes'));
      await tester.pumpAndSettle();
      expect(find.text('VA Tes'), findsNothing);
      final req = deps.catalogRefRequest.value;
      expect(req, isNotNull);
      expect(req!.kind, 'va');
      expect(req.id, 'uuid-va');
    });

    testWidgets('HomePage pindah ke tab Katalog saat ada '
        'catalogRefRequest', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final deps = await _depsForTest();
      await tester.pumpWidget(MaterialApp(home: HomePage(deps: deps)));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      // Pindah ke Favorit dulu (destinasi ke-2).
      await tester.tap(find.byType(NavigationDestination).at(1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar))
            .selectedIndex,
        1,
      );
      // Permintaan dari pill (seolah dari detail yang dibuka dari
      // Favorit) — HomePage harus pindah ke Katalog, dan CatalogTab
      // yang baru mount harus mengonsumsi permintaannya.
      deps.catalogRefRequest.value = const CatalogRefRequest(
        kind: 'tag',
        id: '122',
        name: 'Test Tag',
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar))
            .selectedIndex,
        0,
      );
      expect(deps.catalogRefRequest.value, isNull);
    });
  });

  group('Bug C — kartu katalog tidak memotong tag', () {
    testWidgets('maks 2 tag + chip +n, 1 VA + chip +n', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final deps = await _depsForTest();
      const work = Work(
        id: 1707990,
        title: 'Work tes',
        tags: [
          TagRef(id: '1', name: 'Tag Satu'),
          TagRef(id: '2', name: 'Tag Dua'),
          TagRef(id: '3', name: 'Tag Tiga'),
          TagRef(id: '4', name: 'Tag Empat'),
          TagRef(id: '5', name: 'Tag Lima'),
        ],
        vas: [
          NamedRef(id: 'va1', name: 'VA Satu'),
          NamedRef(id: 'va2', name: 'VA Dua'),
          NamedRef(id: 'va3', name: 'VA Tiga'),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 180,
              child: WorkCard(deps: deps, work: work, onTap: () {}),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Tag Satu'), findsOneWidget);
      expect(find.text('Tag Dua'), findsOneWidget);
      expect(find.text('Tag Tiga'), findsNothing);
      expect(find.text('Tag Empat'), findsNothing);
      expect(find.text('+3'), findsOneWidget);
      expect(find.text('VA Satu'), findsOneWidget);
      expect(find.text('VA Dua'), findsNothing);
      expect(find.text('+2'), findsOneWidget);
    });
  });

  group('Bug D — mini player fling ke atas', () {
    testWidgets('fling ke atas membuka full player', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final svc = PlayerService(playerFactory: () => _V094FakePlayer());
      addTearDown(() async => svc.dispose());
      final deps = await _depsForTest(player: svc);
      await svc.playQueue(
        [
          QueueItem(
            work: const Work(id: 1707990, title: 'Work tes'),
            track: TrackNode(
              type: 'audio',
              title: 'Track A',
              hash: 'a',
              mediaStreamUrl: 'https://cdn.example/a.mp3',
            ),
          ),
        ],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: MiniPlayer(deps: deps))),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(find.byType(PlayerPage), findsNothing);
      await tester.fling(
        find.byType(MiniPlayer),
        const Offset(0, -500),
        1000,
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(PlayerPage), findsOneWidget);
    });
  });

  group('Bug E — FileAccess tidak pernah throw', () {
    test('di luar Android: izin dianggap diberikan, buka folder / '
        'pengaturan aplikasi false', () async {
      expect(await FileAccess.isFilePermissionGranted(), isTrue);
      expect(await FileAccess.requestFilePermission(), isTrue);
      expect(
        await FileAccess.openDownloadFolder(
          '/storage/emulated/0/Android/data/x/files/Downloads',
        ),
        isFalse,
      );
      expect(await FileAccess.openAppSettings(), isFalse);
    });
  });
}

Future<AppDeps> _depsForTest({PlayerService? player}) async {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        handler.resolve(
          Response<Map<String, dynamic>>(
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
  final offlineTranslator = OfflineTranslator(engine: _LangAwareEngine());
  return AppDeps(
    api: AsmrApi(dio: dio),
    store: store,
    player: player ?? PlayerService(),
    downloads: DownloadService(AsmrApi(dio: dio), dio: dio),
    translator: GeminiTranslator(dio: dio),
    offlineTranslator: offlineTranslator,
    modelDownloadService: ModelDownloadService(
      translator: offlineTranslator,
      store: store,
    ),
    bergamotTranslator: BergamotTranslator(
      baseDir: Directory.systemTemp.createTempSync('bergamot-v094'),
    ),
  );
}

/// Engine palsu yang membedakan jalur bahasa seperti ML Kit asli:
/// model Jepang diberi teks Cina mengembalikannya apa adanya, model
/// Cina diberi teks Jepang juga begitu — hanya jalur yang cocok yang
/// "menerjemahkan" (awalan ID:).
class _LangAwareEngine implements OfflineTranslateEngine {
  final _downloaded = <String>{'ja', 'zh', 'id'};

  @override
  Future<bool> isModelDownloaded(String bcpCode) async =>
      _downloaded.contains(bcpCode);

  @override
  Future<bool> downloadModel(
    String bcpCode, {
    bool isWifiRequired = true,
  }) async {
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

/// Player palsu minimal untuk tes MiniPlayer (hanya anggota yang
/// dipakai PlayerService + MiniPlayer).
class _V094FakePlayer extends AudioPlayer {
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
