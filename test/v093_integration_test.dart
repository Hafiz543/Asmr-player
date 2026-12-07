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
import 'package:asmr_player/ui/gallery_page.dart';
import 'package:asmr_player/ui/theme.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.9.3 — TAHAP INTEGRASI.
///
/// - Item 6: dialog drawer Tags/VAs/Circles menyelesaikan nama -> ID
///   (resolveVaByName / resolveCircleByName, pasangan resolveTagByName
///   dari agen Terjemahan) — persis dulu, sebagian hanya kalau tepat
///   satu kandidat, tidak ketemu = null (pesan jujur, bukan acak).
/// - Item 11: themeModeFromString ('system' | 'light' | 'dark').
/// - Item 18: hook PlayerService.onTrackStarted — dipanggil sekali
///   saat track BERHASIL mulai diputar (dipakai main() untuk cache
///   otomatis), TIDAK dipanggil kalau semua jalur gagal.
/// - Item 19: galeri — isGalleryImage / groupGalleryImages:
///   gambar tanpa URL atau ekstensi bukan gambar dilewati; frame
///   Live2D (ribuan node) hanya jadi SATU grup per folder.
/// - Wiring (source-level, pola yang sama dipakai tes lain di repo):
///   main() menyambung tema + streamingQuality + migrasi unduhan,
///   settings_page menyalurkan streamingQuality ke player, home_page
///   memakai PopScope (item 14).
///
/// Semua tes memakai Dio / player palsu — tanpa jaringan.

/// Player palsu minimal (pola yang sama seperti _V093FakePlayer di
/// v093_player_test.dart): setAudioSource + play() selalu sukses
/// kecuali onSetSource di-override.
class _IntFakePlayer extends AudioPlayer {
  final _stateController = StreamController<PlayerState>.broadcast();
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();

  Future<Duration?> Function(AudioSource source)? onSetSource;

  bool playingValue = false;
  Duration positionValue = Duration.zero;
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
  Duration? get duration => null;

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
  }) async {
    final hook = onSetSource;
    if (hook != null) return hook(audioSource);
    return Duration.zero;
  }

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

/// Dio mock: login guest + daftar VA / circle canned.
Dio _mockDioForRefs() {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        if (options.path.contains('/api/auth/me')) {
          return handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'token': 'guest-jwt-test'},
            ),
          );
        }
        if (options.path.contains('/api/vas')) {
          return handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: [
                {
                  'id': 'uuid-yui',
                  'name': 'ゆい',
                  'count': 42,
                  'i18n': {},
                },
                {
                  'id': 'uuid-aino',
                  'name': 'あいの みもり',
                  'count': 7,
                  'i18n': {},
                },
              ],
            ),
          );
        }
        if (options.path.contains('/api/circles')) {
          return handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: [
                {'id': 1006034, 'name': 'Circle Tes', 'count': 7},
                {'id': 1006035, 'name': 'Circle Lain', 'count': 3},
              ],
            ),
          );
        }
        return handler.resolve(
          Response(requestOptions: options, statusCode: 200, data: []),
        );
      },
    ),
  );
  return dio;
}

Future<AppDeps> _depsForTest(Dio dio) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  final offlineTranslator = OfflineTranslator();
  return AppDeps(
    api: AsmrApi(baseUrl: 'https://api.asmr-200.com', dio: dio),
    store: store,
    player: PlayerService(),
    downloads: DownloadService(AsmrApi(dio: dio), dio: dio),
    translator: GeminiTranslator(dio: dio),
    offlineTranslator: offlineTranslator,
    modelDownloadService: ModelDownloadService(
      translator: offlineTranslator,
      store: store,
    ),
    bergamotTranslator: BergamotTranslator(
      baseDir: Directory.systemTemp.createTempSync('bergamot-int'),
    ),
  );
}

TrackNode _img(String title, {bool noUrl = false}) => TrackNode(
      type: 'image',
      title: title,
      hash: 'h/$title',
      mediaStreamUrl: noUrl ? null : 'https://cdn.example/$title',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('themeModeFromString (item 11)', () {
    test('system / light / dark dipetakan, sisanya system', () {
      expect(themeModeFromString('system'), ThemeMode.system);
      expect(themeModeFromString('light'), ThemeMode.light);
      expect(themeModeFromString('dark'), ThemeMode.dark);
      expect(themeModeFromString(''), ThemeMode.system);
      expect(themeModeFromString('gelap'), ThemeMode.system);
    });
  });

  group('resolveVaByName / resolveCircleByName (item 6)', () {
    test('VA: cocok persis (tidak case-sensitive)', () async {
      final deps = await _depsForTest(_mockDioForRefs());
      final va = await deps.resolveVaByName('ゆい');
      expect(va?.id, 'uuid-yui');
      expect(va?.name, 'ゆい');
    });

    test('VA: cocok sebagian hanya kalau tepat satu kandidat', () async {
      final deps = await _depsForTest(_mockDioForRefs());
      // 'みもり' hanya ada di satu nama.
      final va = await deps.resolveVaByName('みもり');
      expect(va?.id, 'uuid-aino');
      // 'い' ada di kedua nama -> ambigu -> null (bukan acak).
      expect(await deps.resolveVaByName('い'), isNull);
    });

    test('VA: tidak ketemu -> null', () async {
      final deps = await _depsForTest(_mockDioForRefs());
      expect(await deps.resolveVaByName('tidak ada'), isNull);
      expect(await deps.resolveVaByName('  '), isNull);
    });

    test('Circle: cocok persis + sebagian unik + tidak ketemu', () async {
      final deps = await _depsForTest(_mockDioForRefs());
      final circle = await deps.resolveCircleByName('Circle Tes');
      expect(circle?.id, '1006034');
      final partial = await deps.resolveCircleByName('Lain');
      expect(partial?.id, '1006035');
      expect(await deps.resolveCircleByName('Circle'), isNull);
      expect(await deps.resolveCircleByName('tidak ada'), isNull);
    });
  });

  group('Galeri (item 19)', () {
    test('isGalleryImage: butuh node image + ekstensi umum + URL', () {
      expect(isGalleryImage(_img('a.jpg')), isTrue);
      expect(isGalleryImage(_img('b.png')), isTrue);
      expect(
        isGalleryImage(_img('c.jpg', noUrl: true)),
        isFalse,
        reason: 'tanpa URL tidak bisa dibuka — dilewati',
      );
      expect(
        isGalleryImage(
          const TrackNode(
            type: 'image',
            title: 'd.txt',
            hash: 'h/d',
            mediaStreamUrl: 'https://cdn.example/d.txt',
          ),
        ),
        isFalse,
        reason: 'ekstensi bukan gambar',
      );
      expect(
        isGalleryImage(
          const TrackNode(type: 'audio', title: 'e.mp3', hash: 'h/e'),
        ),
        isFalse,
      );
    });

    test('TrackNode.allImages rekursif', () {
      const root = TrackNode(
        type: 'folder',
        title: 'root',
        hash: 'h/root',
        children: [
          TrackNode(type: 'image', title: 'a.jpg', hash: 'h/a'),
          TrackNode(
            type: 'folder',
            title: 'sub',
            hash: 'h/sub',
            children: [
              TrackNode(type: 'image', title: 'b.png', hash: 'h/b'),
              TrackNode(type: 'audio', title: 'c.mp3', hash: 'h/c'),
            ],
          ),
        ],
      );
      expect(root.allImages.map((n) => n.title), ['a.jpg', 'b.png']);
    });

    test('groupGalleryImages: dikelompokkan per folder induk', () {
      final roots = [
        TrackNode(
          type: 'folder',
          title: 'CG',
          hash: 'h/cg',
          children: [_img('a.jpg'), _img('b.jpg')],
        ),
        TrackNode(
          type: 'folder',
          title: 'Live2D',
          hash: 'h/l2d',
          children: [_img('f1.png'), _img('f2.png'), _img('f3.png')],
        ),
        _img('cover.jpg'),
      ];
      final groups = groupGalleryImages(roots);
      expect(groups.keys.toList(), ['CG', 'Live2D', 'Gambar']);
      expect(groups['CG']!.length, 2);
      expect(groups['Live2D']!.length, 3);
      expect(groups['Gambar']!.length, 1);
    });

    test('groupGalleryImages: 3.046 frame Live2D = SATU grup', () {
      final frames = List.generate(
        3046,
        (i) => _img('frame_$i.png'),
      );
      final roots = [
        TrackNode(
          type: 'folder',
          title: 'Live2D',
          hash: 'h/l2d',
          children: frames,
        ),
      ];
      final groups = groupGalleryImages(roots);
      expect(groups.keys.toList(), ['Live2D']);
      expect(groups['Live2D']!.length, 3046);
    });
  });

  group('PlayerService.onTrackStarted (item 18)', () {
    QueueItem item(String hash, String title) => QueueItem(
          work: const Work(id: 276179, title: 'Work tes'),
          track: TrackNode(
            type: 'audio',
            title: title,
            hash: hash,
            mediaStreamUrl: 'https://cdn.example/$hash.mp3',
          ),
        );

    test('dipanggil sekali saat track berhasil mulai diputar', () async {
      final svc = PlayerService(
        playerFactory: () => _IntFakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      final started = <QueueItem>[];
      svc.onTrackStarted = started.add;
      await svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      expect(svc.playbackError, isNull);
      expect(started.length, 1);
      expect(started.first.track.hash, 'a');
    });

    test('TIDAK dipanggil kalau semua jalur gagal', () async {
      late _IntFakePlayer fake;
      final svc = PlayerService(
        playerFactory: () => fake = _IntFakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      await svc.ensurePlayer();
      fake.onSetSource = (_) => throw Exception('boom');
      var called = 0;
      svc.onTrackStarted = (_) => called++;
      await svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      expect(svc.playbackError, isNotNull);
      expect(called, 0);
    });
  });

  group('Wiring integrasi (source-level)', () {
    test('main(): tema + streamingQuality + cache + migrasi', () async {
      final src = await File('lib/main.dart').readAsString();
      expect(src, contains('darkTheme: webThemeDark()'));
      expect(
        src,
        contains('themeModeFromString(deps.store.themeMode)'),
      );
      expect(
        src,
        contains('player.setStreamingQuality(loadedStore.streamingQuality)'),
      );
      expect(src, contains('AudioCache(api)'));
      expect(src, contains('player.onTrackStarted = '));
      expect(src, contains('migrateLegacyDownloads()'));
      expect(src, contains('audioCache: audioCache'));
    });

    test('settings_page: ganti streamingQuality -> player', () async {
      final src = await File('lib/ui/settings_page.dart').readAsString();
      expect(
        src,
        contains('deps.player.setStreamingQuality(m.\$1)'),
      );
    });

    test('home_page: PopScope back + drawer tanpa duplikat', () async {
      final src = await File('lib/ui/home_page.dart').readAsString();
      expect(src, contains('PopScope('));
      expect(src, contains('canPop: _tab == 0'));
      expect(src, isNot(contains("'Library'")));
      expect(src, isNot(contains("'My Favourites'")));
      expect(src, isNot(contains("'Playlists'")));
      expect(src, isNot(contains('Tidak tersedia di versi ini')));
    });

    test('MainActivity: channel izin notifikasi native ada', () async {
      final src = await File(
        'android/app/src/main/kotlin/com/fiz/asmrplayer/asmr_player/MainActivity.kt',
      ).readAsString();
      expect(
        src,
        contains('com.fiz.asmrplayer/notification_permission'),
      );
      expect(src, contains('requestPostNotifications'));
      expect(src, contains('POST_NOTIFICATIONS'));
    });

    test('just_audio_background tetap tidak ada', () async {
      // Komentar penanda "DIHAPUS" / pelajaran v0.1 boleh menyebut
      // namanya; yang dilarang adalah pemakaian di kode — karena itu
      // baris komentar dicopot dulu sebelum diperiksa.
      String codeOnly(String src) => src
          .split('\n')
          .where(
            (line) =>
                !line.trimLeft().startsWith('//') &&
                !line.trimLeft().startsWith('#'),
          )
          .join('\n');
      final pubspec = codeOnly(await File('pubspec.yaml').readAsString());
      expect(pubspec, isNot(contains('just_audio_background')));
      final mainSrc = codeOnly(await File('lib/main.dart').readAsString());
      expect(mainSrc, isNot(contains('JustAudioBackground')));
      expect(mainSrc, isNot(contains('just_audio_background')));
    });
  });
}
