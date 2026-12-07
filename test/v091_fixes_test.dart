import 'dart:async';

import 'package:asmr_player/models/work.dart';
import 'package:asmr_player/player/player_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

/// v0.9.1 — perbaikan pemutaran (Fiz, v0.9.0 di HP: error "single
/// player instance" PERSIS SAMA di putaran pertama).
///
/// Diagnosis (bukti kode, lihat doc PlayerService):
/// - Throw itu hanya ada di `_JustAudioBackgroundPlugin.init()`
///   (just_audio_background 0.0.1-beta.17): throw kalau `_playerId
///   != null`; hanya dibersihkan `disposePlayer` kalau id cocok.
/// - v0.9.0 `_recreatePlayer()` me-reset guard `_playerCreation`
///   SEBELUM `old.dispose()` selesai — `_playCurrent` lain yang
///   bersamaan bisa memulai `_createPlayer` kedua, sehingga DUA
///   AudioPlayer hidup dan aktivasi kedua kena throw itu.
/// - Perbaikan: SATU player seumur hidup aplikasi, `_recreatePlayer`
///   dihapus, pemulihan = `stop()` + `setAudioSource` ulang pada
///   instance YANG SAMA, timeout kandidat stream 45 -> 30 dtk.
///
/// v0.9.2: `just_audio_background` DILEPAS TOTAL (plugin itu sumber
/// errornya — lihat doc PlayerService). Tes-tes di file ini tetap
/// berlaku dan tetap diuji dengan `just_audio` polos: jaminan satu
/// player, pemulihan stop() pada instance sama, dan serialisasi
/// tidak bergantung pada plugin background apa pun. String error
/// "single player instance" di player palsu kini hanya simulasi
/// error platform sementara (jaring pengaman), bukan error yang
/// masih bisa dilempar plugin.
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

  group('Satu player seumur hidup aplikasi (v0.9.1)', () {
    test('play, ganti track, retry, error sekali -> factory dipanggil '
        'sekali, tanpa dispose', () async {
      var created = 0;
      _FakeAudioPlayer? createdPlayer;
      final svc = PlayerService(
        playerFactory: () {
          created++;
          // Hanya percobaan setAudioSource pertama yang melempar
          // "single player instance" (simulasi HP Fiz).
          createdPlayer = _FakeAudioPlayer()..throwSingleInstanceOnce = true;
          return createdPlayer!;
        },
      );
      final items = [item('a', 'Track A'), item('b', 'Track B')];
      // Putaran pertama: error sekali lalu pulih di instance sama.
      await svc.playQueue(
        items,
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      expect(svc.playbackError, isNull);
      // Ganti track (tap track lain saat/pasca load).
      await svc.playQueue(
        items,
        1,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      expect(svc.playbackError, isNull);
      expect(svc.current?.track.hash, 'b');
      // "Coba lagi".
      await svc.retryCurrent();
      expect(svc.playbackError, isNull);
      // JAMINAN v0.9.1: tepat satu AudioPlayer sepanjang semua itu.
      expect(created, 1);
      expect(createdPlayer!.disposed, isFalse);
      expect(identical(svc.player, createdPlayer), isTrue);
    });

    test('recovery single-instance memakai stop(), bukan dispose, '
        'dan instance yang sama', () async {
      var created = 0;
      late _FakeAudioPlayer fake;
      final svc = PlayerService(
        playerFactory: () {
          created++;
          fake = _FakeAudioPlayer()..throwSingleInstanceOnce = true;
          return fake;
        },
      );
      await svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      expect(svc.playbackError, isNull);
      expect(created, 1);
      // Pemulihan v0.9.1: stop() dipanggil (deaktivasi ->
      // disposePlayer membersihkan _playerId), dispose TIDAK
      // pernah dipanggil.
      expect(fake.stopCount, greaterThanOrEqualTo(1));
      expect(fake.disposed, isFalse);
      expect(fake.disposeCount, 0);
      expect(fake.playCount, 1);
    });

    test('error single-instance terus-menerus -> tetap satu player '
        'dan error jujur', () async {
      var created = 0;
      late _FakeAudioPlayer fake;
      final svc = PlayerService(
        playerFactory: () {
          created++;
          fake = _FakeAudioPlayer()..throwSingleInstanceAlways = true;
          return fake;
        },
      );
      await svc.playQueue(
        [item('a', 'Track A')],
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      expect(svc.playbackError, isNotNull);
      expect(svc.playbackError, contains('single player instance'));
      expect(created, 1);
      expect(fake.disposed, isFalse);
    });

    test('ensurePlayer dipanggil 5x bersamaan -> satu pembuatan',
        () async {
      var created = 0;
      final svc = PlayerService(
        playerFactory: () {
          created++;
          return _FakeAudioPlayer();
        },
      );
      final players = await Future.wait([
        svc.ensurePlayer(),
        svc.ensurePlayer(),
        svc.ensurePlayer(),
        svc.ensurePlayer(),
        svc.ensurePlayer(),
      ]);
      expect(created, 1);
      for (final p in players) {
        expect(identical(p, players.first), isTrue);
      }
      expect(identical(svc.player, players.first), isTrue);
    });

    test('dua playQueue bersamaan (ketuk ganda) saat pemulihan -> '
        'tetap satu player', () async {
      var created = 0;
      final svc = PlayerService(
        playerFactory: () {
          created++;
          return _FakeAudioPlayer()..throwSingleInstanceOnce = true;
        },
      );
      final items = [item('a', 'Track A'), item('b', 'Track B')];
      // Dua ketukan bersamaan: gen pertama dan kedua saling
      // menyusul seperti ketuk track lalu ketuk track lain saat
      // load pertama masih menggantung.
      final f1 = svc.playQueue(
        items,
        0,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      final f2 = svc.playQueue(
        items,
        1,
        streamCandidatesFor: (it) => [it.track.mediaStreamUrl!],
      );
      await Future.wait([f1, f2]);
      expect(svc.playbackError, isNull);
      expect(svc.current?.track.hash, 'b');
      // JAMINAN v0.9.1: tidak ada player kedua yang tercipta di
      // tengah balapan, bahkan saat salah satu percobaan masuk
      // jalur pemulihan.
      expect(created, 1);
    });
  });
}

/// Player palsu untuk uji PlayerService tanpa platform asli.
/// setAudioSource bisa melempar error "single player instance".
class _FakeAudioPlayer extends AudioPlayer {
  bool throwSingleInstanceOnce = false;
  bool throwSingleInstanceAlways = false;
  int playCount = 0;
  int stopCount = 0;
  int disposeCount = 0;
  bool disposed = false;
  bool _playing = false;

  @override
  Stream<Duration> get positionStream => const Stream<Duration>.empty();

  @override
  Stream<Duration?> get durationStream => const Stream<Duration?>.empty();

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
    if (throwSingleInstanceAlways || throwSingleInstanceOnce) {
      throwSingleInstanceOnce = false;
      throw PlatformException(
        code: 'error',
        message: 'just_audio_background supports only a single '
            'player instance',
      );
    }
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
    disposeCount++;
    disposed = true;
  }
}
