import 'dart:io';

import 'package:asmr_player/models/work.dart';
import 'package:asmr_player/player/player_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

/// v0.9.2 — LEPAS just_audio_background, pakai just_audio polos
/// (Fiz, v0.9.1 di HP: error "single player instance" PERSIS SAMA
/// untuk ketiga kalinya — v0.8.4, v0.9.0, v0.9.1).
///
/// Throw itu hanya ada di plugin just_audio_background sendiri
/// (`_JustAudioBackgroundPlugin.init()`), dan tiga perbaikan
/// struktural tidak mempan — jadi sumber error dicopot total:
/// dependensi dihapus dari pubspec, `JustAudioBackground.init()`
/// di main() dihapus, `MediaItem` dihapus, PlayerService tidak
/// lagi menunggu future init background apa pun.
///
/// Tradeoff (disetujui Fiz): tidak ada lagi putar di background /
/// kontrol notifikasi — audio berhenti kalau aplikasi diminimize.
/// Background play akan dikembalikan belakangan lewat
/// `audio_service` langsung kalau streaming terbukti jalan.
///
/// Tes di file ini membuktikan pelepasan itu tuntas dan perilaku
/// player tetap benar dengan just_audio polos.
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

  group('just_audio_background benar-benar lepas (v0.9.2)', () {
    test('pubspec.yaml tidak lagi mendeklarasikan dependensi '
        'just_audio_background', () async {
      final pubspec = await File('pubspec.yaml').readAsString();
      // Cek baris deklarasi dependensi (bukan komentar penjelasan
      // yang menyebut nama plugin itu sebagai riwayat).
      final declaresDep = pubspec.split('\n').any(
            (line) =>
                RegExp(r'^\s*just_audio_background\s*:').hasMatch(line),
          );
      expect(declaresDep, isFalse);
      // just_audio polos tetap ada.
      expect(pubspec, contains('just_audio:'));
    });

    test('tidak ada import just_audio_background di lib/', () async {
      for (final path in [
        'lib/main.dart',
        'lib/player/player_service.dart',
      ]) {
        final src = await File(path).readAsString();
        expect(
          src,
          isNot(contains('package:just_audio_background')),
          reason: '$path masih mengimpor just_audio_background',
        );
      }
    });

    test('tidak ada pemakaian MediaItem di player_service', () async {
      final src =
          await File('lib/player/player_service.dart').readAsString();
      // MediaItem hanya boleh muncul di komentar sejarah (baris
      // diawali //), bukan di kode: cek baris non-komentar.
      final codeLines = src.split('\n').where(
            (l) => !l.trimLeft().startsWith('//'),
          );
      for (final line in codeLines) {
        expect(line, isNot(contains('MediaItem')));
      }
    });
  });

  group('PlayerService jalan tanpa init background (v0.9.2)', () {
    test('PlayerService() tanpa argumen; ensurePlayer langsung '
        'membuat player (tidak menunggu init apa pun)', () async {
      var created = 0;
      final svc = PlayerService(
        playerFactory: () {
          created++;
          return _FakeAudioPlayer();
        },
      );
      expect(svc.hasPlayer, isFalse);
      final sw = Stopwatch()..start();
      final p = await svc.ensurePlayer();
      sw.stop();
      expect(p, isA<AudioPlayer>());
      expect(svc.hasPlayer, isTrue);
      expect(created, 1);
      // Tanpa init yang ditunggu, pembuatan harus instan.
      expect(sw.elapsed, lessThan(const Duration(seconds: 1)));
    });

    test('play + retry + error sekali -> tetap satu player polos, '
        'tanpa dispose', () async {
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
      await svc.retryCurrent();
      expect(svc.playbackError, isNull);
      // Jaminan v0.9.2: satu AudioPlayer polos seumur hidup app —
      // pemulihan (jaring pengaman) tetap stop() + retry di
      // instance yang sama, bukan dispose/recreate.
      expect(created, 1);
      expect(fake.disposed, isFalse);
      expect(fake.disposeCount, 0);
      expect(fake.stopCount, greaterThanOrEqualTo(1));
      // play() 2x: 1x dari play pasca-pemulihan + 1x dari
      // retryCurrent() (retry memang memutar ulang track).
      expect(fake.playCount, 2);
      expect(identical(svc.player, fake), isTrue);
    });
  });
}

/// Player palsu untuk uji PlayerService tanpa platform asli.
/// setAudioSource bisa melempar error "single player instance"
/// (simulasi error platform sementara — sumber aslinya, plugin
/// just_audio_background, sudah tidak ada di v0.9.2).
class _FakeAudioPlayer extends AudioPlayer {
  bool throwSingleInstanceOnce = false;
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
    if (throwSingleInstanceOnce) {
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
