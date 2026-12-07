import 'dart:async';
import 'dart:io';

import 'package:asmr_player/models/work.dart';
import 'package:asmr_player/player/audio_handler.dart';
import 'package:asmr_player/player/player_service.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

/// v0.9.3 — perbaikan player + notifikasi (item 2, 4, 5, 13, 15, 20).
///
/// Item 2: `isPreparing` tidak boleh nempel — paksa false begitu
/// player melaporkan playing==true, dan jalan keluar `_isStale`
/// membersihkannya hanya kalau percobaan kedaluwarsa itu pemiliknya.
/// Item 13: sleep timer "Akhir lagu". Item 15: notifikasi via
/// audio_service langsung (SATU player seumur hidup — handler tidak
/// pernah membuat player). Item 20: saklar perilaku streaming
/// 'quality'/'smooth' (URL sama di kedua mode — tidak ada transcode).
///
/// Item 4 (tombol CC) + item 5 (DraggableScrollableSheet + antrean)
/// + item 13 (slider UI) adalah perubahan UI `player_page.dart`
/// yang tidak punya harness widget test di repo ini — verifikasinya
/// lewat `flutter analyze` + tes HP Fiz (lihat laporan).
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

  /// Biarkan microtask/stream event terkirim.
  Future<void> pump([int n = 3]) async {
    for (var i = 0; i < n; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  group('item 2 — loading tidak nempel', () {
    test('playing=true memaksa isPreparing=false walau percobaan '
        'masih menggantung', () async {
      late _V093FakePlayer fake;
      final svc = PlayerService(
        playerFactory: () => fake = _V093FakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      // Buat player dulu supaya `fake` terisi sebelum dikonfigurasi.
      await svc.ensurePlayer();
      // setAudioSource pertama menggantung (jaringan lambat).
      final gate = Completer<Duration?>();
      fake.onSetSource = (_) => gate.future;
      final playFut = svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      await pump();
      expect(svc.isPreparing, isTrue);
      expect(svc.isLoading, isTrue);
      // Audio ternyata bunyi lewat jalur lain (togglePlayPause) —
      // playerStateStream melaporkan playing=true.
      fake.emitState(PlayerState(true, ProcessingState.ready));
      await pump();
      expect(svc.isPreparing, isFalse);
      expect(svc.isLoading, isFalse);
      // Lepas percobaan yang menggantung; isPreparing tidak boleh
      // hidup lagi.
      fake.onSetSource = null;
      gate.complete(Duration.zero);
      await playFut;
      expect(svc.playbackError, isNull);
      expect(svc.isPreparing, isFalse);
    });

    test('percobaan kedaluwarsa tidak mematikan isPreparing '
        'percobaan baru', () async {
      late _V093FakePlayer fake;
      final svc = PlayerService(
        playerFactory: () => fake = _V093FakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      await svc.ensurePlayer();
      final gate1 = Completer<Duration?>();
      fake.onSetSource = (_) => gate1.future;
      final fut1 = svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      await pump();
      expect(svc.isPreparing, isTrue);
      // Percobaan baru (retry) — setAudioSource-nya juga menggantung.
      final gate2 = Completer<Duration?>();
      fake.onSetSource = (_) => gate2.future;
      final fut2 = svc.retryCurrent();
      await pump();
      expect(svc.isPreparing, isTrue);
      // Percobaan 1 selesai belakangan -> jalan keluar _isStale.
      // isPreparing milik percobaan 2 HARUS tetap true.
      gate1.complete(Duration.zero);
      await pump();
      await fut1;
      expect(svc.isPreparing, isTrue);
      // Percobaan 2 selesai -> bunyi, isPreparing mati.
      gate2.complete(Duration.zero);
      await fut2;
      expect(svc.isPreparing, isFalse);
      expect(svc.playbackError, isNull);
    });

    test('isLoading turunan: false kalau audio sudah bunyi', () async {
      late _V093FakePlayer fake;
      final svc = PlayerService(
        playerFactory: () => fake = _V093FakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      await svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      expect(svc.isPreparing, isFalse);
      expect(svc.isLoading, isFalse);
      // Simulasi: sedang menyiapkan tapi player sudah bunyi.
      fake.playingValue = true;
      svc.isPreparing = true;
      expect(svc.isLoading, isFalse);
      fake.playingValue = false;
      expect(svc.isLoading, isTrue);
    });
  });

  group('item 13 — sleep timer Akhir lagu', () {
    test('berhenti saat track selesai (completed)', () async {
      late _V093FakePlayer fake;
      final svc = PlayerService(
        playerFactory: () => fake = _V093FakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      await svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      var done = false;
      svc.setSleepTimerEndOfTrack(() => done = true);
      expect(svc.sleepEndOfTrack, isTrue);
      fake.emitState(PlayerState(false, ProcessingState.completed));
      await pump();
      expect(done, isTrue);
      expect(svc.sleepEndOfTrack, isFalse);
      expect(fake.pauseCount, greaterThanOrEqualTo(1));
    });

    test('timer durasi dan Akhir lagu saling meniadakan', () async {
      final svc = PlayerService(
        playerFactory: () => _V093FakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      svc.setSleepTimerEndOfTrack(() {});
      expect(svc.sleepEndOfTrack, isTrue);
      await svc.setSleepTimer(const Duration(minutes: 30), () {});
      expect(svc.sleepEndOfTrack, isFalse);
      expect(svc.hasSleepTimer, isTrue);
      svc.setSleepTimerEndOfTrack(() {});
      expect(svc.hasSleepTimer, isFalse);
      expect(svc.sleepEndOfTrack, isTrue);
      svc.cancelSleepTimer();
      expect(svc.sleepEndOfTrack, isFalse);
      expect(svc.hasSleepTimer, isFalse);
    });

    test('ganti track membatalkan Akhir lagu', () async {
      final svc = PlayerService(
        playerFactory: () => _V093FakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      await svc.playQueue(
        [item('a', 'Track A'), item('b', 'Track B')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      svc.setSleepTimerEndOfTrack(() {});
      expect(svc.sleepEndOfTrack, isTrue);
      await svc.playIndexStored(1);
      expect(svc.sleepEndOfTrack, isFalse);
      expect(svc.currentIndex, 1);
    });
  });

  group('item 20 — saklar perilaku streaming quality/smooth', () {
    test('default smooth (sama seperti web)', () {
      final svc = PlayerService(playerFactory: () => _V093FakePlayer());
      addTearDown(() async => svc.dispose());
      expect(svc.streamingQuality, 'smooth');
    });

    test('setStreamingQuality menormalisasi nilai; nilai sama '
        'tidak me-reload', () async {
      late _V093FakePlayer fake;
      final svc = PlayerService(
        playerFactory: () => fake = _V093FakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      await svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      final callsBefore = fake.setSourceCount;
      await svc.setStreamingQuality('smooth'); // sudah smooth
      expect(fake.setSourceCount, callsBefore);
      await svc.setStreamingQuality('quality');
      expect(svc.streamingQuality, 'quality');
      expect(fake.setSourceCount, greaterThan(callsBefore));
      await svc.setStreamingQuality('aneh');
      expect(svc.streamingQuality, 'smooth');
    });

    test('smooth: stream gagal -> unduh-dulu SEBELUM login ulang',
        () async {
      late _V093FakePlayer fake;
      final svc = PlayerService(
        playerFactory: () => fake = _V093FakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      await svc.ensurePlayer();
      // Stream (https) selalu gagal; file lokal selalu jalan.
      fake.onSetSource = (source) {
        final uri = (source as UriAudioSource).uri;
        if (uri.scheme == 'file') return Future.value(Duration.zero);
        throw Exception('stream gagal');
      };
      var reloginCount = 0;
      var downloadCount = 0;
      await svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (_) => [
          'https://cdn.example/a.mp3',
          'https://api.example/stream/a',
        ],
        downloadLocalFor: (_) async {
          downloadCount++;
          return '/tmp/a.mp3';
        },
        ensureLoggedIn: () async {
          reloginCount++;
        },
      );
      expect(svc.playbackError, isNull);
      expect(downloadCount, 1);
      expect(reloginCount, 0,
          reason: 'smooth: jangan buang waktu login ulang, '
              'langsung unduh-dulu');
      expect(fake.fileSourceCount, 1);
    });

    test('quality: stream gagal -> login ulang dulu, unduh-dulu '
        'terakhir', () async {
      late _V093FakePlayer fake;
      final svc = PlayerService(
        playerFactory: () => fake = _V093FakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      await svc.setStreamingQuality('quality');
      await svc.ensurePlayer();
      var uriAttempts = 0;
      fake.onSetSource = (source) {
        final uri = (source as UriAudioSource).uri;
        if (uri.scheme == 'file') return Future.value(Duration.zero);
        uriAttempts++;
        throw Exception('stream gagal');
      };
      var reloginCount = 0;
      var downloadCount = 0;
      await svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (_) => ['https://cdn.example/a.mp3'],
        downloadLocalFor: (_) async {
          downloadCount++;
          return '/tmp/a.mp3';
        },
        ensureLoggedIn: () async {
          reloginCount++;
        },
      );
      expect(svc.playbackError, isNull);
      expect(reloginCount, 1);
      expect(uriAttempts, 2, reason: 'ronde 1 + ronde 2 (login ulang)');
      expect(downloadCount, 1);
    });

    test('ganti mode di tengah lagu: reload, posisi dipertahankan, '
        'status putar dipertahankan', () async {
      late _V093FakePlayer fake;
      final svc = PlayerService(
        playerFactory: () => fake = _V093FakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      await svc.ensurePlayer();
      fake.durationValue = const Duration(minutes: 5);
      await svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      expect(fake.playingValue, isTrue);
      fake.positionValue = const Duration(seconds: 90);
      final callsBefore = fake.setSourceCount;
      await svc.setStreamingQuality('quality');
      expect(fake.setSourceCount, greaterThan(callsBefore));
      expect(fake.lastSeek, const Duration(seconds: 90));
      expect(fake.playingValue, isTrue);
      expect(fake.pauseCount, 0);
    });

    test('ganti mode saat dijeda: tetap jeda setelah reload', () async {
      late _V093FakePlayer fake;
      final svc = PlayerService(
        playerFactory: () => fake = _V093FakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      await svc.ensurePlayer();
      fake.durationValue = const Duration(minutes: 5);
      await svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      await svc.pause();
      expect(fake.playingValue, isFalse);
      fake.positionValue = const Duration(seconds: 45);
      await svc.setStreamingQuality('quality');
      expect(fake.lastSeek, const Duration(seconds: 45));
      expect(fake.playingValue, isFalse);
      expect(fake.pauseCount, 2,
          reason: '1x pause manual + 1x pemulih status jeda');
    });

    test('ganti mode tanpa track: hanya menyimpan mode', () async {
      final svc = PlayerService(playerFactory: () => _V093FakePlayer());
      addTearDown(() async => svc.dispose());
      await svc.setStreamingQuality('quality');
      expect(svc.streamingQuality, 'quality');
      expect(svc.hasPlayer, isFalse);
    });
  });

  group('item 15 — notifikasi via audio_service langsung', () {
    test('pubspec: audio_service ada, just_audio_background '
        'tetap TIDAK ada', () async {
      final pubspec = await File('pubspec.yaml').readAsString();
      final declaresAudioService = pubspec.split('\n').any(
            (line) => RegExp(r'^\s*audio_service\s*:').hasMatch(line),
          );
      expect(declaresAudioService, isTrue);
      final declaresBackground = pubspec.split('\n').any(
            (line) =>
                RegExp(r'^\s*just_audio_background\s*:').hasMatch(line),
          );
      expect(declaresBackground, isFalse);
    });

    test('AndroidManifest mendeklarasikan POST_NOTIFICATIONS', () async {
      final manifest = await File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsString();
      expect(manifest, contains('POST_NOTIFICATIONS'));
    });

    test('main.dart init AudioService (bukan just_audio_background)',
        () async {
      final main = await File('lib/main.dart').readAsString();
      expect(main, contains('initAsmrAudioService'));
      // Nama plugin lama hanya boleh muncul di komentar sejarah,
      // bukan di kode (pola yang sama seperti tes MediaItem v0.9.2).
      final codeLines = main.split('\n').where(
            (l) => !l.trimLeft().startsWith('//'),
          );
      for (final line in codeLines) {
        expect(line, isNot(contains('JustAudioBackground')));
      }
    });

    test('tidak ada import just_audio_background di file player',
        () async {
      for (final path in [
        'lib/player/player_service.dart',
        'lib/player/audio_handler.dart',
        'lib/main.dart',
      ]) {
        final src = await File(path).readAsString();
        expect(
          src,
          isNot(contains('package:just_audio_background')),
          reason: '$path masih mengimpor just_audio_background',
        );
        final codeLines = src.split('\n').where(
              (l) => !l.trimLeft().startsWith('//'),
            );
        for (final line in codeLines) {
          expect(line, isNot(contains('just_audio_background')),
              reason: '$path memakai just_audio_background di kode');
        }
      }
    });

    test('handler mencerminkan mediaItem + playbackState service',
        () async {
      late _V093FakePlayer fake;
      final svc = PlayerService(
        playerFactory: () => fake = _V093FakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      await svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      final handler = AsmrAudioHandler(
        svc,
        artUriFor: (_) => Uri.parse('https://example/cover.jpg'),
      );
      addTearDown(() => handler.dispose());
      expect(handler.mediaItem.value?.title, 'Track A');
      expect(handler.mediaItem.value?.album, 'Work tes');
      fake.emitState(PlayerState(true, ProcessingState.ready));
      await pump();
      expect(handler.playbackState.value.playing, isTrue);
      expect(
        handler.playbackState.value.controls,
        contains(MediaControl.pause),
      );
      fake.emitState(PlayerState(false, ProcessingState.ready));
      await pump();
      expect(handler.playbackState.value.playing, isFalse);
      expect(
        handler.playbackState.value.controls,
        contains(MediaControl.play),
      );
    });

    test('handler skip/play/pause/stop memakai SATU player service',
        () async {
      var created = 0;
      late _V093FakePlayer fake;
      final svc = PlayerService(
        playerFactory: () {
          created++;
          fake = _V093FakePlayer();
          return fake;
        },
      );
      addTearDown(() async => svc.dispose());
      await svc.playQueue(
        [item('a', 'Track A'), item('b', 'Track B')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      final handler = AsmrAudioHandler(
        svc,
        artUriFor: (_) => Uri.parse('https://example/cover.jpg'),
      );
      addTearDown(() => handler.dispose());
      await handler.skipToNext();
      expect(svc.currentIndex, 1);
      await handler.skipToPrevious();
      expect(svc.currentIndex, 0);
      await handler.pause();
      expect(fake.playingValue, isFalse);
      await handler.play();
      expect(fake.playingValue, isTrue);
      await handler.stop();
      expect(svc.current, isNull);
      expect(svc.queue, isEmpty);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
      expect(created, 1,
          reason: 'handler tidak boleh membuat player kedua');
      expect(identical(svc.player, fake), isTrue);
    });

    test('requestNotificationPermission tidak throw tanpa '
        'channel native', () async {
      await AsmrAudioHandler.requestNotificationPermission();
    });

    test('initAsmrAudioService mengembalikan handler (tidak throw)', () async {
      // AudioService.init membuat DefaultCacheManager, yang di
      // konstruktornya memanggil path_provider.getTemporaryDirectory
      // secara async — di test env channel itu tidak ada, jadi
      // di-mock ke folder temp supaya tidak jadi uncaught async error.
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method.startsWith('get') &&
            call.method.endsWith('Directory')) {
          return Directory.systemTemp.path;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(channel, null),
      );
      final svc = PlayerService(playerFactory: () => _V093FakePlayer());
      addTearDown(() async => svc.dispose());
      final handler = await initAsmrAudioService(
        svc,
        artUriFor: (_) => Uri.parse('https://example/cover.jpg'),
      );
      // Di VM Linux, platform audio_service adalah no-op — init
      // berhasil dan mengembalikan handler (di perangkat Android,
      // handler inilah yang menampilkan notifikasi). Yang penting:
      // init tidak pernah throw, jadi main() yang memanggilnya
      // fire-and-forget selalu aman.
      expect(handler, isA<AsmrAudioHandler>());
      handler?.dispose();
    });
  });

  group('item 5 — panel antrean (service)', () {
    test('playIndexStored memakai callback yang diingat', () async {
      final svc = PlayerService(
        playerFactory: () => _V093FakePlayer(),
      );
      addTearDown(() async => svc.dispose());
      await svc.playQueue(
        [item('a', 'Track A'), item('b', 'Track B'), item('c', 'Track C')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      await svc.playIndexStored(2);
      expect(svc.currentIndex, 2);
      expect(svc.current?.title, 'Track C');
      await svc.skipToPrevious();
      expect(svc.currentIndex, 1);
      await svc.skipToNext();
      expect(svc.currentIndex, 2);
      // Di ujung antrean, skipToNext diam (tidak throw / tidak loncat).
      await svc.skipToNext();
      expect(svc.currentIndex, 2);
    });

    test('playIndexStored no-op kalau belum pernah playQueue',
        () async {
      final svc = PlayerService(playerFactory: () => _V093FakePlayer());
      addTearDown(() async => svc.dispose());
      await svc.playIndexStored(0);
      expect(svc.currentIndex, -1);
      await svc.skipToNext();
      expect(svc.currentIndex, -1);
    });
  });
}

/// Player palsu untuk uji PlayerService + AsmrAudioHandler tanpa
/// platform asli. Stream dibuat broadcast karena service DAN handler
/// sama-sama mendengarkan playerState/position.
class _V093FakePlayer extends AudioPlayer {
  final _stateController = StreamController<PlayerState>.broadcast();
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();

  /// Hook setAudioSource (null = selalu sukses).
  Future<Duration?> Function(AudioSource source)? onSetSource;

  int setSourceCount = 0;
  int fileSourceCount = 0;
  int pauseCount = 0;
  Duration? lastSeek;

  bool playingValue = false;
  Duration positionValue = Duration.zero;
  Duration? durationValue;
  PlayerState playerStateValue =
      PlayerState(false, ProcessingState.idle);

  void emitState(PlayerState state) {
    playerStateValue = state;
    playingValue = state.playing;
    _stateController.add(state);
  }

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
  }) async {
    setSourceCount++;
    final uri = (audioSource as UriAudioSource).uri;
    if (uri.scheme == 'file') fileSourceCount++;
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
    pauseCount++;
    playingValue = false;
  }

  @override
  Future<void> stop() async {
    playingValue = false;
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    if (position != null) {
      lastSeek = position;
      positionValue = position;
    }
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
