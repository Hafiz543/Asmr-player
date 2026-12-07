import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../models/work.dart';

/// Satu item antrean: satu track audio dari satu work.
class QueueItem {
  const QueueItem({required this.work, required this.track});
  final Work work;
  final TrackNode track;

  String get title => track.title;
  String get workTitle => work.title;
}

/// Layanan pemutar: just_audio + background.
///
/// v0.7.0 — perbaikan pemutaran total (Fiz: track terpilih tapi tidak
/// pernah bunyi, 0:00/0:00, tombol play mati, bahkan pakai VPN):
///
/// AKAR MASALAH yang ditemukan (bukan tebakan):
/// 1. `main()` v0.3–v0.5 menjalankan `JustAudioBackground.init()`
///    fire-and-forget, lalu LANGSUNG membuat `AudioPlayer()`.
///    Padahal `init()` menukar `JustAudioPlatform.instance` ke plugin
///    background — player yang dibuat SEBELUM penukaran selesai
///    terikat ke platform yang salah, dan `setAudioSource` dengan
///    tag MediaItem bisa gagal/diam. Dokumen just_audio_background
///    mewajibkan init SELESAI dulu baru membuat player. Di v0.7.0
///    main() menunggu init dengan timeout keras 5 detik sebelum
///    membuat PlayerService (kalau timeout, tetap jalan dengan
///    player biasa — bunyi tetap jalan, hanya notifikasi background
///    yang mungkin tidak muncul).
/// 2. `_playCurrent` lama hanya mencoba SATU URL sekali, tanpa
///    try/catch: kalau `setAudioSource` throw (URL/host/token
///    bermasalah), exception merambat ke UI tanpa pesan — `_current`
///    sudah ter-set sehingga mini player muncul, tapi durasi tetap
///    0:00 dan tombol play mati. Persis screenshot Fiz.
/// 3. URL stream sendiri SEHAT (terverifikasi live 2026-12-07:
///    `mediaStreamUrl` CDN mentah HTTP 200 audio/mpeg + Range 206;
///    URL API 302 ke CDN dengan `?verify=...`). Jadi yang rusak
///    adalah jalur di aplikasi, bukan servernya.
///
/// Jalur baru `_playCurrent` (berurutan, semua kegagalan ditangkap):
///  1. file lokal kalau track sudah diunduh;
///  2. kandidat stream: `mediaStreamUrl` (CDN langsung, tanpa token)
///     lalu URL API `api.streamUrl(hash)` (302 + verify);
///  3. login guest ulang (token bisa basi/kosong) lalu ulangi kandidat;
///  4. unduh track dulu (Dio, jalur yang sama dengan katalog yang
///     terbukti jalan) lalu putar file lokal;
///  5. kalau semua gagal: `playbackError` terisi pesan yang bisa
///     dibaca + tombol "Coba lagi" di UI — TIDAK PERNAH diam lagi.
class PlayerService extends ChangeNotifier {
  PlayerService() : _player = AudioPlayer() {
    _positionSub = _player.positionStream.listen(_onPosition);
  }

  final AudioPlayer _player;
  final List<QueueItem> _queue = [];
  int _index = -1;
  QueueItem? _current;
  Timer? _sleepTimer;
  DateTime? _sleepEndsAt;
  String? _localPathOverride;

  /// Segmen potong audio aktif (null = tidak ada segmen).
  Duration? segmentStart;
  Duration? segmentEnd;
  bool segmentLoop = false;

  StreamSubscription<Duration>? _positionSub;

  /// true saat track sedang disiapkan (setAudioSource berjalan).
  /// UI menampilkan spinner, bukan tombol play mati.
  bool isPreparing = false;

  /// Pesan error pemutaran terakhir (null = tidak ada error).
  /// Diisi kalau semua jalur (stream, login ulang, unduh) gagal.
  String? playbackError;

  /// Callback terakhir (disimpan supaya "Coba lagi" bisa mengulang
  /// dengan jalur yang sama tanpa memanggil ulang dari UI).
  List<String> Function(QueueItem item)? _lastStreamCandidates;
  String? Function(QueueItem item)? _lastLocalPathFor;
  Future<String?> Function(QueueItem item)? _lastDownloadLocalFor;
  Future<void> Function()? _lastEnsureLoggedIn;

  void clearPlaybackError() {
    if (playbackError == null && !isPreparing) return;
    playbackError = null;
    isPreparing = false;
    notifyListeners();
  }

  void _onPosition(Duration pos) {
    final end = segmentEnd;
    final start = segmentStart;
    if (end == null || start == null) return;
    if (pos >= end) {
      if (segmentLoop) {
        unawaited(_player.seek(start));
      } else {
        // Berhenti di akhir segmen, kembali ke awal segmen.
        unawaited(_player.pause().then((_) => _player.seek(start)));
      }
    }
  }

  void setSegment(Duration start, Duration end, {bool loop = false}) {
    segmentStart = start;
    segmentEnd = end;
    segmentLoop = loop;
    notifyListeners();
  }

  void clearSegment() {
    segmentStart = null;
    segmentEnd = null;
    segmentLoop = false;
    notifyListeners();
  }

  bool get hasSegment => segmentStart != null && segmentEnd != null;

  /// Sisa waktu sleep timer (null kalau tidak aktif).
  Duration? get sleepRemaining {
    final end = _sleepEndsAt;
    if (end == null || !hasSleepTimer) return null;
    final left = end.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  DateTime? get sleepEndsAt => _sleepEndsAt;

  AudioPlayer get player => _player;
  List<QueueItem> get queue => List.unmodifiable(_queue);
  int get currentIndex => _index;
  QueueItem? get current => _current;

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  Stream<SequenceState?> get sequenceStateStream =>
      _player.sequenceStateStream;

  Duration? get duration => _player.duration;

  Future<void> playQueue(
    List<QueueItem> items,
    int startIndex, {
    required List<String> Function(QueueItem item) streamCandidatesFor,
    String? Function(QueueItem item)? localPathFor,
    Future<String?> Function(QueueItem item)? downloadLocalFor,
    Future<void> Function()? ensureLoggedIn,
  }) async {
    _queue
      ..clear()
      ..addAll(items);
    _index = startIndex;
    _rememberCallbacks(
      streamCandidatesFor: streamCandidatesFor,
      localPathFor: localPathFor,
      downloadLocalFor: downloadLocalFor,
      ensureLoggedIn: ensureLoggedIn,
    );
    await _playCurrent();
  }

  void _rememberCallbacks({
    required List<String> Function(QueueItem item) streamCandidatesFor,
    String? Function(QueueItem item)? localPathFor,
    Future<String?> Function(QueueItem item)? downloadLocalFor,
    Future<void> Function()? ensureLoggedIn,
  }) {
    _lastStreamCandidates = streamCandidatesFor;
    _lastLocalPathFor = localPathFor;
    _lastDownloadLocalFor = downloadLocalFor;
    _lastEnsureLoggedIn = ensureLoggedIn;
  }

  MediaItem _mediaTag(QueueItem item) => MediaItem(
        id: '${item.work.id}/${item.track.hash}',
        title: item.track.title,
        album: item.work.title,
        artist: item.work.vas.isNotEmpty
            ? item.work.vas.map((v) => v.name).join(', ')
            : (item.work.circle?.name ?? ''),
      );

  Future<void> _setSourceUri(String url, QueueItem item) async {
    final uri = Uri.parse(url);
    await _player
        .setAudioSource(AudioSource.uri(uri, tag: _mediaTag(item)))
        .timeout(const Duration(seconds: 45));
  }

  Future<void> _setSourceFile(String path, QueueItem item) async {
    await _player
        .setAudioSource(AudioSource.file(path, tag: _mediaTag(item)))
        .timeout(const Duration(seconds: 30));
  }

  void _finishOk() {
    isPreparing = false;
    playbackError = null;
    notifyListeners();
  }

  /// Coba putar track saat ini lewat semua jalur (lihat doc kelas).
  /// TIDAK PERNAH throw ke pemanggil: kegagalan total dicatat di
  /// [playbackError] dan ditampilkan UI dengan tombol "Coba lagi".
  Future<void> _playCurrent() async {
    if (_index < 0 || _index >= _queue.length) return;
    final item = _queue[_index];
    _current = item;
    // Track baru: segmen potong tidak ikut pindah track.
    clearSegment();
    isPreparing = true;
    playbackError = null;
    notifyListeners();
    Object? lastError;

    Future<bool> tryPlayUri(String url) async {
      if (url.isEmpty) return false;
      try {
        await _setSourceUri(url, item);
        await _player.play();
        return true;
      } catch (e) {
        lastError = e;
        return false;
      }
    }

    // 1. File lokal kalau track sudah diunduh.
    _localPathOverride = _lastLocalPathFor?.call(item);
    final local = _localPathOverride;
    if (local != null) {
      try {
        await _setSourceFile(local, item);
        await _player.play();
        _finishOk();
        return;
      } catch (e) {
        lastError = e;
      }
    }

    // 2. Kandidat stream berurutan (CDN langsung, lalu URL API).
    final candidates = _lastStreamCandidates?.call(item) ?? const <String>[];
    for (final url in candidates) {
      if (await tryPlayUri(url)) {
        _finishOk();
        return;
      }
    }

    // 3. Login guest ulang (token bisa basi/kosong), lalu ulangi
    //    kandidat sekali — URL API dibangun ulang dengan token baru.
    if (_lastEnsureLoggedIn != null) {
      try {
        await _lastEnsureLoggedIn!();
      } catch (_) {}
      for (final url in _lastStreamCandidates?.call(item) ?? const <String>[]) {
        if (await tryPlayUri(url)) {
          _finishOk();
          return;
        }
      }
    }

    // 4. Unduh dulu (Dio, jalur yang sama dengan katalog yang terbukti
    //    jalan), lalu putar file lokal.
    if (_lastDownloadLocalFor != null) {
      try {
        final path = await _lastDownloadLocalFor!(item);
        if (path != null && path.isNotEmpty) {
          await _setSourceFile(path, item);
          await _player.play();
          _finishOk();
          return;
        }
      } catch (e) {
        lastError = e;
      }
    }

    // 5. Semua jalur gagal: catat error, jangan diam.
    isPreparing = false;
    playbackError = _friendlyPlaybackError(lastError);
    notifyListeners();
  }

  /// Ulangi pemutaran track saat ini (tombol "Coba lagi").
  Future<void> retryCurrent() async {
    if (_index < 0 || _index >= _queue.length) return;
    await _playCurrent();
  }

  /// Pesan error pemutaran yang bisa dibaca manusia (dipakai UI + test).
  static String friendlyPlaybackError(Object? e) =>
      _friendlyPlaybackError(e);

  static String _friendlyPlaybackError(Object? e) {
    final raw = e?.toString() ?? 'error tidak diketahui';
    final s = raw.toLowerCase();
    final detail = raw.length > 140 ? '${raw.substring(0, 140)}…' : raw;
    if (s.contains('timeoutexception') || s.contains('timed out')) {
      return 'Pemutaran timeout (45 dtk) — koneksi terlalu lambat atau '
          'server media tidak merespons. Coba lagi, atau unduh track '
          'dulu.\n($detail)';
    }
    if (s.contains('404')) {
      return 'File audio tidak ditemukan di server (404).';
    }
    if (s.contains('401') || s.contains('403')) {
      return 'Sesi habis / diblokir server (401/403). Tekan "Coba lagi" '
          '— aplikasi akan login ulang otomatis.\n($detail)';
    }
    if (s.contains('socketexception') ||
        s.contains('failed host lookup') ||
        s.contains('connection closed') ||
        s.contains('connection refused')) {
      return 'Tidak bisa terhubung ke server media. Periksa VPN / '
          'internet, lalu coba lagi.\n($detail)';
    }
    if (s.contains('player exception') ||
        s.contains('platformexception') ||
        s.contains('missingpluginexception')) {
      return 'Pemutar audio gagal disiapkan di HP ini. Coba lagi; kalau '
          'tetap gagal, tutup aplikasi lalu buka lagi.\n($detail)';
    }
    return 'Pemutaran gagal. Coba lagi.\n($detail)';
  }

  Future<void> playIndex(
    int index, {
    required List<String> Function(QueueItem item) streamCandidatesFor,
    String? Function(QueueItem item)? localPathFor,
    Future<String?> Function(QueueItem item)? downloadLocalFor,
    Future<void> Function()? ensureLoggedIn,
  }) async {
    if (index < 0 || index >= _queue.length) return;
    _index = index;
    _rememberCallbacks(
      streamCandidatesFor: streamCandidatesFor,
      localPathFor: localPathFor,
      downloadLocalFor: downloadLocalFor,
      ensureLoggedIn: ensureLoggedIn,
    );
    await _playCurrent();
  }

  Future<void> next({
    required List<String> Function(QueueItem item) streamCandidatesFor,
    String? Function(QueueItem item)? localPathFor,
    Future<String?> Function(QueueItem item)? downloadLocalFor,
    Future<void> Function()? ensureLoggedIn,
  }) async {
    if (_index + 1 < _queue.length) {
      await playIndex(_index + 1,
          streamCandidatesFor: streamCandidatesFor,
          localPathFor: localPathFor,
          downloadLocalFor: downloadLocalFor,
          ensureLoggedIn: ensureLoggedIn);
    }
  }

  Future<void> previous({
    required List<String> Function(QueueItem item) streamCandidatesFor,
    String? Function(QueueItem item)? localPathFor,
    Future<String?> Function(QueueItem item)? downloadLocalFor,
    Future<void> Function()? ensureLoggedIn,
  }) async {
    if (_index > 0) {
      await playIndex(_index - 1,
          streamCandidatesFor: streamCandidatesFor,
          localPathFor: localPathFor,
          downloadLocalFor: downloadLocalFor,
          ensureLoggedIn: ensureLoggedIn);
    }
  }

  Future<void> togglePlayPause() async {
    // Kalau pemutaran terakhir error, tombol play = coba lagi, bukan
    // diam: player tanpa source tidak bisa di-play.
    if (playbackError != null) {
      await retryCurrent();
      return;
    }
    try {
      if (_player.playing) {
        await _player.pause();
      } else {
        await _player.play();
      }
    } catch (e) {
      playbackError = _friendlyPlaybackError(e);
      notifyListeners();
    }
  }

  Future<void> seek(Duration position) => _player.seek(position);

  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  Future<void> setSleepTimer(Duration duration, VoidCallback onDone) async {
    _sleepTimer?.cancel();
    _sleepEndsAt = DateTime.now().add(duration);
    _sleepTimer = Timer(duration, () async {
      _sleepEndsAt = null;
      await _player.pause();
      onDone();
      notifyListeners();
    });
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEndsAt = null;
    notifyListeners();
  }

  bool get hasSleepTimer => _sleepTimer?.isActive ?? false;

  /// Berhenti total dan kosongkan antrean (tombol X di mini player).
  Future<void> stop() async {
    clearSegment();
    await _player.stop();
    _queue.clear();
    _index = -1;
    _current = null;
    _localPathOverride = null;
    isPreparing = false;
    playbackError = null;
    notifyListeners();
  }

  @override
  Future<void> dispose() async {
    _sleepTimer?.cancel();
    await _positionSub?.cancel();
    await _player.dispose();
    super.dispose();
  }
}
