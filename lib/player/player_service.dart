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
///
/// v0.9.3 — perbaikan player (item 2, 13, 15):
///
/// Item 2 ("Menyiapkan audio…" nempel): `isPreparing` kini dibersihkan
/// di SEMUA jalan keluar `_isStale` (lewat `_abandonStale`, yang hanya
/// membersihkan kalau percobaan yang kedaluwarsa itu pemiliknya —
/// `_preparingGen`), dan begitu `playerStateStream` melaporkan
/// `playing == true`, `isPreparing` dipaksa `false` (lihat
/// `_onPlayerState`). UI memakai turunan `isLoading`
/// (`isPreparing && !playing`) untuk spinner/banner, jadi indikator
/// tidak bisa lagi nempel sementara audio sudah bunyi (mis. audio
/// jalan lewat `togglePlayPause` sementara percobaan lama menggantung).
///
/// Item 13 (sleep timer): tambah mode "Akhir lagu" —
/// `setSleepTimerEndOfTrack` — yang mematikan audio begitu track yang
/// sedang diputar selesai (`processingState == completed`, lihat
/// `_onPlayerState`). Saling meniadakan dengan timer durasi; ganti
/// track membatalkannya.
///
/// Item 15 (notifikasi): `PlayerService` TIDAK tahu soal
/// audio_service — handler-nya (`lib/player/audio_handler.dart`)
/// mengamati service ini (ChangeNotifier + stream player) dan
/// meneruskan perintah notifikasi lewat metode publik `play()` /
/// `pause()` / `skipToNext()` / `skipToPrevious()` /
/// `playIndexStored()` di bawah, yang semuanya memakai callback
/// pemutaran yang sudah diingat dari `playQueue` terakhir.
///
/// Item 20 (kualitas streaming — saklar PERILAKU, bukan file):
/// `streamingQuality` ('quality'/'smooth', default 'smooth' sama
/// seperti web) + [setStreamingQuality]. 'quality' = urutan lama
/// (stream dulu, unduh-dulu paling akhir). 'smooth' = kalau stream
/// gagal, langsung unduh-dulu-lalu-putar tanpa ronde login ulang.
/// Stream URL SAMA di kedua mode (terverifikasi browser 2026-12-07:
/// file asli lewat 302 ke CDN; tidak ada transcode). Ganti mode di
/// tengah lagu me-reload sumber dengan posisi dipertahankan.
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
    _playerStateSub = created.playerStateStream.listen(_onPlayerState);
    return created;
  }

  /// v0.9.3 (item 2 + 13): satu-satunya pendengar playerStateStream
  /// di service.
  ///
  /// Item 2: begitu player melaporkan `playing == true`, audio
  /// SUDAH bunyi — paksa `isPreparing = false` apa pun yang sedang
  /// dilakukan percobaan `_runPlayCurrent` yang menggantung (inilah
  /// jalur yang dulu menempel: audio jalan lewat `togglePlayPause`
  /// sementara percobaan lama masih loading).
  ///
  /// Item 13: begitu track selesai (`completed`) dan mode sleep
  /// "Akhir lagu" dipersenjatai, matikan audio + panggil callback
  /// sekali, lalu lucuti modenya.
  void _onPlayerState(PlayerState state) {
    if (state.playing && isPreparing) {
      isPreparing = false;
      _preparingGen = -1;
      notifyListeners();
    }
    if (state.processingState == ProcessingState.completed &&
        _sleepAtTrackEnd) {
      _sleepAtTrackEnd = false;
      final onDone = _sleepEndOfTrackCallback;
      _sleepEndOfTrackCallback = null;
      unawaited(_player?.pause());
      onDone?.call();
      notifyListeners();
    }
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

  /// Langganan playerStateStream (v0.9.3): memaksa `isPreparing =
  /// false` begitu audio benar-benar bunyi + pemicu sleep "Akhir
  /// lagu" (lihat `_onPlayerState`).
  StreamSubscription<PlayerState>? _playerStateSub;

  /// Generasi yang sedang memiliki `isPreparing` (v0.9.3, item 2):
  /// di-set bersamaan dengan `isPreparing = true` di awal
  /// `_runPlayCurrent`, dibersihkan di `_finishOk` / jalan error /
  /// `stop()`. `_abandonStale` hanya membersihkan `isPreparing`
  /// kalau pemiliknya percobaan yang kedaluwarsa itu — percobaan
  /// baru yang masih loading tidak boleh kehilangan indikatornya.
  int _preparingGen = -1;

  /// Sleep "Akhir lagu" (v0.9.3, item 13): true = berhenti begitu
  /// track yang sedang diputar selesai.
  bool _sleepAtTrackEnd = false;
  VoidCallback? _sleepEndOfTrackCallback;

  /// True kalau mode sleep "Akhir lagu" sedang dipersenjatai.
  bool get sleepEndOfTrack => _sleepAtTrackEnd;

  /// true saat track sedang disiapkan (setAudioSource berjalan).
  /// UI menampilkan spinner, bukan tombol play mati.
  bool isPreparing = false;

  /// Status loading TURUNAN dari state player asli (v0.9.3, item 2):
  /// true hanya kalau sedang menyiapkan DAN audio belum bunyi.
  /// Dipakai UI untuk spinner/banner — jadi indikator tidak bisa
  /// nempel sementara audio sudah jalan.
  bool get isLoading => isPreparing && !(_player?.playing ?? false);

  /// Kualitas streaming (v0.9.3, item 20 — saklar PERILAKU pemutar,
  /// bukan kualitas file: URL stream SAMA di kedua mode, terverifikasi
  /// browser 2026-12-07: file asli (WAV) lewat redirect 302 ke CDN;
  /// tidak ada endpoint transcode/bitrate rendah, jangan mengarang).
  ///  - 'quality' ("Quality first"): stream file asli langsung;
  ///    unduh-dulu-lalu-putar hanya sebagai fallback terakhir.
  ///  - 'smooth' ("Smooth first", DEFAULT — sama seperti web):
  ///    kalau stream langsung gagal, langsung ke jalur
  ///    unduh-dulu-lalu-putar tanpa mengulang kandidat lewat login
  ///    ulang, supaya pemutaran yang jalan dijamin dari file lokal.
  /// Nilai disimpan persisten di AppStore (`streamingQuality`,
  /// dibuat agen Pengaturan) dan disalurkan ke sini lewat
  /// [setStreamingQuality] — service ini TIDAK membaca AppStore
  /// langsung (tidak ada akses store di service ini sebelumnya).
  String _streamingQuality = 'smooth';

  /// Mode kualitas streaming saat ini ('quality' / 'smooth').
  String get streamingQuality => _streamingQuality;

  bool get _isSmooth => _streamingQuality == 'smooth';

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
    _preparingGen = -1;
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
    _cancelSleepEndOfTrack(silent: true);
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

  /// Dipanggil integrasi (v0.9.3, item 18) begitu satu track BERHASIL
  /// mulai diputar — dipakai main() untuk mengunduh track itu ke cache
  /// audio di background (`AudioCache.maybeCacheTrack`). Null = tidak
  /// ada yang mendengarkan (mis. di test). Dipanggil dari [_finishOk],
  /// satu-satunya jalan keluar sukses `_runPlayCurrent`, jadi
  /// mencakup playQueue / next / previous / playIndexStored /
  /// tombol notifikasi — tanpa mengubah logika putar apa pun.
  void Function(QueueItem item)? onTrackStarted;

  void _finishOk(int gen) {
    // Percobaan kedaluwarsa tidak boleh menimpa state percobaan baru.
    if (_isStale(gen)) return;
    isPreparing = false;
    _preparingGen = -1;
    playbackError = null;
    notifyListeners();
    final started = _current;
    if (started != null) onTrackStarted?.call(started);
  }

  /// Nomor generasi pemutaran (v0.9.0): tiap `_playCurrent` menaikkan
  /// nomor ini; percobaan dengan nomor lama dianggap kedaluwarsa dan
  /// harus abort — tidak boleh memanggil play() atau menimpa state
  /// setelah percobaan baru dimulai.
  int _playGeneration = 0;

  bool _isStale(int gen) => gen != _playGeneration;

  /// v0.9.3 (item 2): jalan keluar percobaan kedaluwarsa. Mengembalikan
  /// true kalau [gen] sudah kedaluwarsa — dan DALAM kasus itu,
  /// membersihkan `isPreparing` HANYA kalau percobaan inilah yang
  /// memilikinya (`_preparingGen == gen`). Percobaan baru yang masih
  /// loading sudah menimpa `_preparingGen` dengan nomornya sendiri di
  /// awal `_runPlayCurrent`, jadi pembersihan di sini tidak akan
  /// pernah mematikan indikator percobaan baru. Tanpa pemilik
  /// (mis. `stop()` sudah membersihkan), tidak ada yang dilakukan.
  bool _abandonStale(int gen) {
    if (!_isStale(gen)) return false;
    if (_preparingGen == gen) {
      isPreparing = false;
      _preparingGen = -1;
      notifyListeners();
    }
    return true;
  }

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
    _preparingGen = gen;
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
      if (_abandonStale(gen)) return;
      isPreparing = false;
      _preparingGen = -1;
      playbackError = _friendlyPlaybackError(e);
      notifyListeners();
      return;
    }
    if (_abandonStale(gen)) return;

    Future<bool> tryPlayUri(String url) async {
      if (url.isEmpty || _abandonStale(gen)) return false;
      try {
        await _setSourceUri(url, item, player);
        if (_abandonStale(gen)) return false;
        await player.play();
        if (_abandonStale(gen)) return false;
        return true;
      } catch (e) {
        lastError = e;
        return false;
      }
    }

    // 4. Unduh dulu (Dio, jalur yang sama dengan katalog yang terbukti
    //    jalan), lalu putar file lokal. Dipakai di dua tempat (lihat
    //    langkah 2b + 4 di bawah) — urutannya tergantung mode
    //    streaming (v0.9.3, item 20).
    Future<bool> tryDownloadFirst() async {
      if (_lastDownloadLocalFor == null) return false;
      try {
        final path = await _lastDownloadLocalFor!(item);
        if (_abandonStale(gen)) return false;
        if (path != null && path.isNotEmpty) {
          await _setSourceFile(path, item, player);
          if (_abandonStale(gen)) return false;
          await player.play();
          if (_abandonStale(gen)) return false;
          _finishOk(gen);
          return true;
        }
      } catch (e) {
        lastError = e;
      }
      return false;
    }

    // 1. File lokal kalau track sudah diunduh.
    _localPathOverride = _lastLocalPathFor?.call(item);
    final local = _localPathOverride;
    if (local != null) {
      try {
        await _setSourceFile(local, item, player);
        if (_abandonStale(gen)) return;
        await player.play();
        if (_abandonStale(gen)) return;
        _finishOk(gen);
        return;
      } catch (e) {
        lastError = e;
      }
    }
    if (_abandonStale(gen)) return;

    // 2. Kandidat stream berurutan (CDN langsung, lalu URL API).
    final candidates = _lastStreamCandidates?.call(item) ?? const <String>[];
    for (final url in candidates) {
      if (await tryPlayUri(url)) {
        _finishOk(gen);
        return;
      }
      if (_abandonStale(gen)) return;
    }

    // 2b. "Smooth first" (v0.9.3, item 20): kalau stream langsung
    // gagal, JANGAN buang waktu mengulang kandidat lewat login
    // ulang (langkah 3) — langsung ke jalur unduh-dulu-lalu-putar
    // yang sudah ada, supaya pemutaran yang jalan dijamin dari file
    // lokal tanpa stall jaringan. Stream tetap dicoba dulu (langkah
    // 2) di kedua mode — jalur streaming yang terbukti jalan di
    // v0.9.2 tidak diubah.
    if (_isSmooth) {
      if (await tryDownloadFirst()) return;
      if (_abandonStale(gen)) return;
    }

    // 3. Login guest ulang (token bisa basi/kosong), lalu ulangi
    //    kandidat sekali — URL API dibangun ulang dengan token baru.
    if (_lastEnsureLoggedIn != null) {
      try {
        await _lastEnsureLoggedIn!();
      } catch (_) {}
      if (_abandonStale(gen)) return;
      for (final url in _lastStreamCandidates?.call(item) ?? const <String>[]) {
        if (await tryPlayUri(url)) {
          _finishOk(gen);
          return;
        }
        if (_abandonStale(gen)) return;
      }
    }

    // 4. "Quality first" (v0.9.3, item 20): unduh-dulu baru dipakai
    //    di sini — sesudah semua kandidat stream + login ulang
    //    gagal. Di mode smooth langkah ini sudah dicoba di 2b dan
    //    tidak diulang.
    if (!_isSmooth) {
      if (await tryDownloadFirst()) return;
      if (_abandonStale(gen)) return;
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
      if (_abandonStale(gen)) return;
      await _runPlayCurrent(gen, allowRecovery: false);
      return;
    }

    // 5. Semua jalur gagal: catat error, jangan diam.
    if (_abandonStale(gen)) return;
    isPreparing = false;
    _preparingGen = -1;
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
    _cancelSleepEndOfTrack(silent: true);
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

  /// Putar track ke-[index] dengan callback pemutaran yang sudah
  /// diingat dari `playQueue` terakhir (v0.9.3, item 5 + 15: dipakai
  /// panel antrean di UI dan tombol next/prev notifikasi — pemanggil
  /// tidak perlu mengulang callback yang sama). No-op kalau belum
  /// pernah ada `playQueue`.
  Future<void> playIndexStored(int index) async {
    final candidates = _lastStreamCandidates;
    if (candidates == null) return;
    await playIndex(
      index,
      streamCandidatesFor: candidates,
      localPathFor: _lastLocalPathFor,
      downloadLocalFor: _lastDownloadLocalFor,
      ensureLoggedIn: _lastEnsureLoggedIn,
    );
  }

  /// Track berikutnya dengan callback yang diingat (tombol notifikasi).
  Future<void> skipToNext() async {
    if (_lastStreamCandidates == null) return;
    if (_index + 1 < _queue.length) {
      await playIndexStored(_index + 1);
    }
  }

  /// Track sebelumnya dengan callback yang diingat (tombol notifikasi).
  Future<void> skipToPrevious() async {
    if (_lastStreamCandidates == null) return;
    if (_index > 0) {
      await playIndexStored(_index - 1);
    }
  }

  /// Putar (v0.9.3, item 15: perintah play dari notifikasi).
  /// Kalau pemutaran terakhir error, tombol play = coba lagi, bukan
  /// diam: player tanpa source tidak bisa di-play.
  Future<void> play() async {
    if (playbackError != null) {
      await retryCurrent();
      return;
    }
    final player = _player;
    if (player == null) return;
    try {
      await player.play();
    } catch (e) {
      playbackError = _friendlyPlaybackError(e);
      notifyListeners();
    }
  }

  /// Jeda (v0.9.3, item 15: perintah pause dari notifikasi).
  Future<void> pause() async {
    final player = _player;
    if (player == null) return;
    try {
      await player.pause();
    } catch (e) {
      playbackError = _friendlyPlaybackError(e);
      notifyListeners();
    }
  }

  Future<void> togglePlayPause() async {
    // Kalau pemutaran terakhir error, tombol play = coba lagi, bukan
    // diam (jalur lama dipertahankan: retry bisa membuat player
    // kalau player belum ada).
    if (playbackError != null) {
      await retryCurrent();
      return;
    }
    // v0.9.0: player belum dibuat (belum pernah play) -> tidak ada
    // yang bisa di-toggle.
    final player = _player;
    if (player == null) return;
    if (player.playing) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> seek(Duration position) async {
    await _player?.seek(position);
  }

  Future<void> setSpeed(double speed) async {
    await _player?.setSpeed(speed);
  }

  /// Ganti mode kualitas streaming (v0.9.3, item 20). Dipanggil
  /// saat preferensi berubah (dari Pengaturan — settings_page
  /// memanggil ini setelah menyimpan; main() memanggil sekali saat
  /// startup dengan nilai tersimpan). Nilai selain 'quality'
  /// dianggap 'smooth'.
  /// Kalau nilainya sama, tidak terjadi apa-apa. Kalau track sedang
  /// diputar/dijeda, sumber di-RELOAD dengan posisi + status
  /// putar/jeda dipertahankan (seperti perilaku web: ganti
  /// pengaturan di tengah lagu me-reload sumber).
  Future<void> setStreamingQuality(String value) async {
    final normalized = value == 'quality' ? 'quality' : 'smooth';
    if (normalized == _streamingQuality) return;
    _streamingQuality = normalized;
    notifyListeners();
    final player = _player;
    if (player == null || _current == null) return;
    final wasPlaying = player.playing;
    final position = player.position;
    await retryCurrent();
    if (playbackError != null) return;
    final duration = player.duration;
    if (duration != null && duration > Duration.zero) {
      final target = position < duration ? position : Duration.zero;
      if (target > Duration.zero) {
        await seek(target);
      }
    }
    if (!wasPlaying) {
      await player.pause();
    }
  }

  Future<void> setSleepTimer(Duration duration, VoidCallback onDone) async {
    _sleepTimer?.cancel();
    _cancelSleepEndOfTrack(silent: true);
    _sleepEndsAt = DateTime.now().add(duration);
    _sleepTimer = Timer(duration, () async {
      _sleepEndsAt = null;
      await _player?.pause();
      onDone();
      notifyListeners();
    });
    notifyListeners();
  }

  /// Persenjatai mode sleep "Akhir lagu" (v0.9.3, item 13): audio
  /// berhenti begitu track yang sedang diputar selesai (lihat
  /// `_onPlayerState`). Saling meniadakan dengan timer durasi —
  /// timer durasi yang sedang jalan dibatalkan. Ganti track
  /// membatalkannya (lihat `playQueue` / `playIndex`).
  void setSleepTimerEndOfTrack(VoidCallback onDone) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEndsAt = null;
    _sleepAtTrackEnd = true;
    _sleepEndOfTrackCallback = onDone;
    notifyListeners();
  }

  void _cancelSleepEndOfTrack({bool silent = false}) {
    if (!_sleepAtTrackEnd && _sleepEndOfTrackCallback == null) return;
    _sleepAtTrackEnd = false;
    _sleepEndOfTrackCallback = null;
    if (!silent) notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEndsAt = null;
    _cancelSleepEndOfTrack(silent: true);
    notifyListeners();
  }

  bool get hasSleepTimer => _sleepTimer?.isActive ?? false;

  /// True kalau ADA mode sleep apa pun yang aktif (timer durasi
  /// atau "Akhir lagu").
  bool get hasAnySleepMode => hasSleepTimer || _sleepAtTrackEnd;

  /// Berhenti total dan kosongkan antrean (tombol X di mini player).
  Future<void> stop() async {
    // v0.9.0: naikkan generasi supaya percobaan _playCurrent yang
    // mungkin masih in-flight abort dan tidak memutar lagi setelah
    // stop.
    _playGeneration++;
    clearSegment();
    _cancelSleepEndOfTrack(silent: true);
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEndsAt = null;
    await _player?.stop();
    _queue.clear();
    _index = -1;
    _current = null;
    _localPathOverride = null;
    isPreparing = false;
    _preparingGen = -1;
    playbackError = null;
    notifyListeners();
  }

  @override
  Future<void> dispose() async {
    _sleepTimer?.cancel();
    await _positionSub?.cancel();
    await _playerStateSub?.cancel();
    await _player?.dispose();
    super.dispose();
  }
}
