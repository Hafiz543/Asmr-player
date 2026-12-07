import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../models/work.dart';

/// Satu item antrean: satu track audio dari satu work.
class QueueItem {
  const QueueItem({required this.work, required this.track});
  final Work work;
  final TrackNode track;

  String get title => track.title;
  String get workTitle => work.title;
}

/// Layanan pemutar: just_audio POLOS (tanpa background, v0.9.2).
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
///
/// v0.9.0 — perbaikan pemutaran (Fiz, v0.8.4 di HP: tap track ->
/// "just_audio_background supports only a single player instance";
/// file yang sudah diunduh bisa diputar, streaming tidak):
///
/// AKAR MASALAH (terbukti dari source package):
/// - `JustAudioBackground.init()` melempar error itu kalau
///   `_playerId != null` — dan `_playerId` HANYA dibersihkan oleh
///   `disposePlayer` kalau id-nya cocok; `disposeAllPlayers` TIDAK
///   membersihkannya. `AudioPlayer` baru selalu memanggil `init`
///   dengan id baru saat aktivasi pertama.
/// - v0.7.0 menunggu init max 5 detik di main(), lalu membuat
///   player. Kalau init belum selesai saat timeout habis, player
///   dibuat sementara init masih berjalan — platform bisa tertukar
///   DI BAWAH player yang hidup, dan aktivasi berikutnya (tap
///   track lain / "Coba lagi") melempar "single player instance".
///   Aktivasi PERTAMA berhasil (makanya file unduhan bisa diputar),
///   aktivasi berikutnya gagal.
/// - `.timeout(45s)` di `_setSourceUri` tidak membatalkan load
///   native yang sedang jalan, jadi percobaan berikutnya bisa
///   bertumpuk dengan load sebelumnya.
///
/// Perbaikan v0.9.0:
/// 1. Player MALAS dan TUNGGAL: `AudioPlayer` TIDAK dibuat di
///    constructor — dibuat sekali saat first play, SETELAH future
///    `JustAudioBackground.init()` selesai (main() memulai init
///    segera tapi tidak menunggu sebelum runApp; PlayerService
///    menunggu future itu max 10 detik di first play).
/// 2. Serialisasi `_playCurrent`: token generasi — percobaan lama
///    yang kedaluwarsa abort sebelum `setAudioSource` baru; load
///    in-flight dihentikan (`stop()`) sebelum source baru dipasang.
/// 3. Pemulihan satu kali: kalau error "single player instance"
///    muncul, dispose player lama (membersihkan `_playerId`), buat
///    player baru, ulangi track sekali; kalau tetap gagal, tampilkan
///    error jujur lewat `playbackError`.
///
/// v0.9.1 — perbaikan pemutaran (Fiz, v0.9.0 di HP: error PERSIS
/// SAMA di PUTARAN PERTAMA — ketuk track -> "memuat audio" LAMA ->
/// "just_audio_background supports only a single player instance";
/// file unduhan tetap bisa diputar, streaming tidak):
///
/// BUKTI KODE (bukan asumsi), diverifikasi dari source paket di pub
/// cache (just_audio_background 0.0.1-beta.17, just_audio 0.10.6):
/// - Throw itu HANYA ada di `_JustAudioBackgroundPlugin.init()`
///   (background, baris 130-136): throw kalau `_playerId != null`.
///   `_playerId` HANYA di-set oleh `init` yang sukses dan HANYA
///   dibersihkan `disposePlayer` kalau id-nya cocok;
///   `disposeAllPlayers` TIDAK membersihkannya (baris 154-160).
///   Jadi error ini = ADA AKTIVASI KEDUA tanpa dispose yang cocok.
/// - Grep seluruh lib/ membuktikan hanya ADA SATU situs konstruksi
///   `AudioPlayer` (`_playerFactory()` di sini), satu `PlayerService`
///   di main(), satu `JustAudioBackground.init()`. Trim, mini player,
///   riwayat, dan semua tab memakai player yang sama — tidak ada
///   player kedua dari jalur lain.
/// - LUBANG NYATA v0.9.0: `_recreatePlayer()` me-reset
///   `_playerCreation = null` SEBELUM `old.dispose()` selesai.
///   Kalau ada `_playCurrent` lain yang bersamaan (ketuk track
///   kedua / ketuk tombol play saat load menggantung / "Coba lagi"
///   saat percobaan lama masih jalan) memanggil `ensurePlayer()` di
///   jendela itu, `_createPlayer` KEDUA berjalan dan DUA AudioPlayer
///   hidup bersamaan — aktivasi kedua langsung kena throw ini, dan
///   "Coba lagi" pun gagal selamanya karena `_playerId` tidak pernah
///   dibersihkan. Inilah yang membuat error v0.9.0 tampak "permanen"
///   di HP Fiz.
/// - "Memuat audio" LAMA juga terjelaskan: tiap kandidat stream
///   timeout 45 dtk (2 URL x 2 ronde = sampai 180 dtk), lalu
///   fallback unduh-dulu memakai `Dio()` polos TANPA timeout —
///   di jaringan Fiz (VPN 4,9 KB/s) file bisa menggantung puluhan
///   menit dengan status "memuat audio".
///
/// Perbaikan v0.9.1 (struktural, bukan menambal gejala):
/// 1. SATU player seumur hidup aplikasi: `_recreatePlayer()`
///    DIHAPUS total. Tidak ada lagi dispose/recreate player di
///    jalur playback. Guard `_playerCreation` tidak pernah di-reset
///    saat pembuatan masih berjalan, jadi dua AudioPlayer tidak
///    bisa lagi tercipta bersamaan.
/// 2. Pemulihan "single player instance" dilakukan pada instance
///    YANG SAMA: `player.stop()` dulu (deaktivasi -> just_audio
///    memanggil `disposePlayer` dengan id player ini, yang
///    membersihkan `_playerId` kalau id itu memang milik player
///    ini), lalu `setAudioSource` ulang — aktivasi baru di instance
///    yang sama. Sekali per percobaan; kalau tetap gagal, error
///    jujur lewat `playbackError`.
/// 3. Timeout kandidat stream 45 dtk -> 30 dtk supaya "memuat
///    audio" tidak menggantung selama itu sebelum fallback.
///    Fallback unduh-dulu TIDAK diberi timeout — di jaringan lambat
///    itu satu-satunya jalur yang terbukti jalan (file unduhan bisa
///    diputar), memotongnya justru merusak.
///
/// v0.9.2 — LEPAS just_audio_background (Fiz, v0.9.1 di HP: error
/// PERSIS SAMA untuk ketiga kalinya — v0.8.4, v0.9.0, v0.9.1;
/// "memuat audio" lama lalu "single player instance"):
///
/// Throw itu HANYA ada di plugin just_audio_background sendiri
/// (`_JustAudioBackgroundPlugin.init()`, baris 130-136): throw
/// kalau `_playerId != null`. Tiga perbaikan struktural di kode
/// kita (player malas, serialisasi, hapus _recreatePlayer, satu
/// player seumur hidup) tidak mempan — jadi sumber error dicopot
/// total: dependensi `just_audio_background` dihapus dari pubspec,
/// `JustAudioBackground.init()` di main() dihapus, `MediaItem`
/// (tag source) dihapus, dan `PlayerService` tidak lagi menunggu
/// future init background apa pun — `AudioPlayer` polos dibuat
/// langsung saat first play.
///
/// Tradeoff (sudah disetujui Fiz): TIDAK ADA lagi putar di
/// background / kontrol dari notifikasi — audio berhenti kalau
/// aplikasi diminimize. Background play akan dikembalikan
/// belakangan lewat `audio_service` langsung kalau streaming
/// terbukti jalan di v0.9.2.
///
/// Yang DIPERTAHANKAN dari v0.9.1 (bukan gejala background):
/// SATU AudioPlayer seumur hidup aplikasi (lazy, guard
/// `_playerCreation` tidak pernah di-reset saat pembuatan
/// berjalan), serialisasi `_playCurrent` dengan generation token,
/// pemulihan `stop()` + `setAudioSource` ulang pada instance yang
/// sama kalau error "single player instance" muncul (kini hanya
/// jaring pengaman — sumber errornya sudah tidak ada), dan timeout
/// kandidat stream 30 dtk.
class PlayerService extends ChangeNotifier {
  PlayerService({
    AudioPlayer Function()? playerFactory,
  }) : _playerFactory = playerFactory ?? AudioPlayer.new;

  /// Factory player (default `AudioPlayer.new`; di-override di test
  /// dengan player palsu supaya serialisasi/pemulihan bisa diuji
  /// tanpa platform asli).
  final AudioPlayer Function() _playerFactory;

  /// Player tunggal (null = belum dibuat; malas, v0.9.0).
  AudioPlayer? _player;

  /// Future pembuatan player yang sedang berjalan (supaya dua
  /// pemanggil bersamaan tidak membuat dua player). v0.9.1: guard
  /// ini TIDAK PERNAH di-reset saat pembuatan masih berjalan —
  /// v0.9.0 me-resetnya di `_recreatePlayer()` SEBELUM dispose
  /// selesai, dan itulah lubang yang memungkinkan dua AudioPlayer
  /// hidup bersamaan (aktivasi kedua -> "single player instance").
  /// Satu-satunya reset adalah di `ensurePlayer` kalau pembuatan
  /// sudah SELESAI dengan error — bukan saat masih in-flight.
  Future<AudioPlayer>? _playerCreation;

  /// True kalau player sudah dibuat.
  bool get hasPlayer => _player != null;

  /// Buat (atau kembalikan) player tunggal. v0.9.2: tidak ada lagi
  /// init background yang ditunggu — `just_audio` polos, player
  /// dibuat langsung saat first play.
  Future<AudioPlayer> ensurePlayer() async {
    final existing = _player;
    if (existing != null) return existing;
    final creating = _playerCreation;
    if (creating != null) return creating;
    final future = _createPlayer();
    _playerCreation = future;
    try {
      return await future;
    } catch (e) {
      // Pembuatan gagal: kosongkan lagi supaya percobaan berikutnya
      // boleh mencoba lagi, bukan melempar error lama selamanya.
      _playerCreation = null;
      rethrow;
    }
  }

  Future<AudioPlayer> _createPlayer() async {
    final created = _playerFactory();
    _player = created;
    _positionSub = created.positionStream.listen(_onPosition);
    return created;
  }

  /// v0.9.1: `_recreatePlayer()` DIHAPUS. Player TIDAK PERNAH
  /// di-dispose lalu dibuat ulang di jalur playback — SATU instance
  /// seumur hidup aplikasi. Pemulihan "single player instance"
  /// dilakukan pada instance yang sama (lihat langkah 5a di
  /// `_runPlayCurrent`): `stop()` lalu `setAudioSource` ulang.
  /// Alasan: dispose + recreate adalah jalur yang melahirkan player
  /// kedua (guard `_playerCreation` di-reset sebelum dispose
  /// selesai), dan justru itulah yang membuat error v0.9.0
  /// permanen di HP Fiz.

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
    final player = _player;
    if (player == null) return;
    if (pos >= end) {
      if (segmentLoop) {
        unawaited(player.seek(start));
      } else {
        // Berhenti di akhir segmen, kembali ke awal segmen.
        unawaited(player.pause().then((_) => player.seek(start)));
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

  /// Player mentah (null sebelum first play, v0.9.0 — player malas).
  /// Pemakai di UI memakai `?.` (lihat player_page.dart).
  AudioPlayer? get player => _player;
  List<QueueItem> get queue => List.unmodifiable(_queue);
  int get currentIndex => _index;
  QueueItem? get current => _current;

  /// Stream-stream player — kosong sampai player dibuat (v0.9.0).
  /// PlayerPage hanya dibuka saat track sedang diputar (player sudah
  /// ada), jadi stream kosong di sini hanya pengaman, bukan jalur
  /// normal.
  Stream<Duration> get positionStream =>
      _player?.positionStream ?? const Stream<Duration>.empty();
  Stream<Duration?> get durationStream =>
      _player?.durationStream ?? const Stream<Duration?>.empty();
  Stream<PlayerState> get playerStateStream =>
      _player?.playerStateStream ?? const Stream<PlayerState>.empty();
  Stream<SequenceState?> get sequenceStateStream =>
      _player?.sequenceStateStream ?? const Stream<SequenceState?>.empty();

  Duration? get duration => _player?.duration;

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

  Future<void> _setSourceUri(
    String url,
    QueueItem item,
    AudioPlayer player,
  ) async {
    // v0.9.1: hentikan load sebelumnya yang mungkin masih in-flight
    // di native SEBELUM memasang source baru — timeout Dart (30 dtk)
    // tidak membatalkan load native, jadi tanpa stop() ini load lama
    // bisa bertumpuk dengan load baru dan mengacaukan aktivasi.
    try {
      await player.stop();
    } catch (_) {}
    final uri = Uri.parse(url);
    await player
        .setAudioSource(AudioSource.uri(uri))
        .timeout(const Duration(seconds: 30));
  }

  Future<void> _setSourceFile(
    String path,
    QueueItem item,
    AudioPlayer player,
  ) async {
    try {
      await player.stop();
    } catch (_) {}
    await player
        .setAudioSource(AudioSource.file(path))
        .timeout(const Duration(seconds: 30));
  }

  void _finishOk(int gen) {
    // Percobaan kedaluwarsa tidak boleh menimpa state percobaan baru.
    if (_isStale(gen)) return;
    isPreparing = false;
    playbackError = null;
    notifyListeners();
  }

  /// Nomor generasi pemutaran (v0.9.0): tiap `_playCurrent` menaikkan
  /// nomor ini; percobaan dengan nomor lama dianggap kedaluwarsa dan
  /// harus abort — tidak boleh memanggil play() atau menimpa state
  /// setelah percobaan baru dimulai.
  int _playGeneration = 0;

  bool _isStale(int gen) => gen != _playGeneration;

  /// True kalau [e] adalah error "single player instance" — dulu
  /// dilempar plugin just_audio_background (dihapus v0.9.2, jadi
  /// error ini seharusnya tidak muncul lagi). Dipertahankan sebagai
  /// jaring pengaman: pemicu pemulihan di `_runPlayCurrent`.
  static bool isSinglePlayerInstanceError(Object? e) =>
      e.toString().toLowerCase().contains('single player instance');

  /// Coba putar track saat ini lewat semua jalur (lihat doc kelas).
  /// TIDAK PERNAH throw ke pemanggil: kegagalan total dicatat di
  /// [playbackError] dan ditampilkan UI dengan tombol "Coba lagi".
  /// v0.9.0: tiap panggilan menaikkan generasi — percobaan lama
  /// yang kedaluwarsa abort (lihat [_runPlayCurrent]).
  Future<void> _playCurrent() async {
    if (_index < 0 || _index >= _queue.length) return;
    final gen = ++_playGeneration;
    await _runPlayCurrent(gen, allowRecovery: true);
  }

  /// Satu percobaan pemutaran (lihat doc kelas untuk urutan jalur).
  /// [allowRecovery]: kalau error "single player instance" muncul
  /// dan ini masih true, player di-`stop()` lalu percobaan diulang
  /// satu kali PADA INSTANCE YANG SAMA (v0.9.1 — tidak ada lagi
  /// dispose/recreate player; lihat langkah 5a).
  Future<void> _runPlayCurrent(
    int gen, {
    required bool allowRecovery,
  }) async {
    if (_index < 0 || _index >= _queue.length) return;
    final item = _queue[_index];
    _current = item;
    // Track baru: segmen potong tidak ikut pindah track.
    clearSegment();
    isPreparing = true;
    playbackError = null;
    notifyListeners();
    Object? lastError;

    // Player malas (v0.9.0): dibuat di sini, langsung — bukan di
    // constructor. v0.9.2: tidak ada lagi init background yang
    // ditunggu.
    AudioPlayer player;
    try {
      player = await ensurePlayer();
    } catch (e) {
      if (_isStale(gen)) return;
      isPreparing = false;
      playbackError = _friendlyPlaybackError(e);
      notifyListeners();
      return;
    }
    if (_isStale(gen)) return;

    Future<bool> tryPlayUri(String url) async {
      if (url.isEmpty || _isStale(gen)) return false;
      try {
        await _setSourceUri(url, item, player);
        if (_isStale(gen)) return false;
        await player.play();
        if (_isStale(gen)) return false;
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
        await _setSourceFile(local, item, player);
        if (_isStale(gen)) return;
        await player.play();
        if (_isStale(gen)) return;
        _finishOk(gen);
        return;
      } catch (e) {
        lastError = e;
      }
    }
    if (_isStale(gen)) return;

    // 2. Kandidat stream berurutan (CDN langsung, lalu URL API).
    final candidates = _lastStreamCandidates?.call(item) ?? const <String>[];
    for (final url in candidates) {
      if (await tryPlayUri(url)) {
        _finishOk(gen);
        return;
      }
      if (_isStale(gen)) return;
    }

    // 3. Login guest ulang (token bisa basi/kosong), lalu ulangi
    //    kandidat sekali — URL API dibangun ulang dengan token baru.
    if (_lastEnsureLoggedIn != null) {
      try {
        await _lastEnsureLoggedIn!();
      } catch (_) {}
      if (_isStale(gen)) return;
      for (final url in _lastStreamCandidates?.call(item) ?? const <String>[]) {
        if (await tryPlayUri(url)) {
          _finishOk(gen);
          return;
        }
        if (_isStale(gen)) return;
      }
    }

    // 4. Unduh dulu (Dio, jalur yang sama dengan katalog yang terbukti
    //    jalan), lalu putar file lokal.
    if (_lastDownloadLocalFor != null) {
      try {
        final path = await _lastDownloadLocalFor!(item);
        if (_isStale(gen)) return;
        if (path != null && path.isNotEmpty) {
          await _setSourceFile(path, item, player);
          if (_isStale(gen)) return;
          await player.play();
          if (_isStale(gen)) return;
          _finishOk(gen);
          return;
        }
      } catch (e) {
        lastError = e;
      }
    }

    // 5a. Pemulihan "single player instance" (v0.9.1, dipertahankan
    // v0.9.2 sebagai jaring pengaman — sumber errornya, plugin
    // just_audio_background, sudah dihapus, jadi jalur ini
    // seharusnya tidak terpicu lagi): TIDAK ADA dispose/recreate
    // player. `player.stop()` lalu percobaan diulang pada instance
    // YANG SAMA. Dibatasi sekali per pemanggilan _playCurrent;
    // kalau tetap gagal, jatuh ke error jujur di bawah.
    if (allowRecovery && isSinglePlayerInstanceError(lastError)) {
      try {
        await player.stop();
      } catch (_) {
        // Stop gagal pun tetap coba ulang: setAudioSource berikut
        // memanggil stop() lagi di awal (_setSourceUri/_setSourceFile).
      }
      if (_isStale(gen)) return;
      await _runPlayCurrent(gen, allowRecovery: false);
      return;
    }

    // 5. Semua jalur gagal: catat error, jangan diam.
    if (_isStale(gen)) return;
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
      return 'Pemutaran timeout (30 dtk) — koneksi terlalu lambat atau '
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
    // v0.9.0: player belum dibuat (belum pernah play) -> tidak ada
    // yang bisa di-toggle.
    final player = _player;
    if (player == null) return;
    try {
      if (player.playing) {
        await player.pause();
      } else {
        await player.play();
      }
    } catch (e) {
      playbackError = _friendlyPlaybackError(e);
      notifyListeners();
    }
  }

  Future<void> seek(Duration position) async {
    await _player?.seek(position);
  }

  Future<void> setSpeed(double speed) async {
    await _player?.setSpeed(speed);
  }

  Future<void> setSleepTimer(Duration duration, VoidCallback onDone) async {
    _sleepTimer?.cancel();
    _sleepEndsAt = DateTime.now().add(duration);
    _sleepTimer = Timer(duration, () async {
      _sleepEndsAt = null;
      await _player?.pause();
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
    // v0.9.0: naikkan generasi supaya percobaan _playCurrent yang
    // mungkin masih in-flight abort dan tidak memutar lagi setelah
    // stop.
    _playGeneration++;
    clearSegment();
    await _player?.stop();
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
    await _player?.dispose();
    super.dispose();
  }
}
