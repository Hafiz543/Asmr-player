import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/app_store.dart';
import 'offline_translator.dart';

/// Tahap unduhan model offline (v0.8.0).
enum ModelDownloadPhase {
  /// Tidak ada unduhan berjalan.
  idle,

  /// Memeriksa plugin / model yang sudah ada.
  checking,

  /// Mengunduh model (bisa berjam-jam di koneksi lambat).
  downloading,

  /// Kedua model siap.
  done,

  /// Gagal setelah semua percobaan / error registrasi.
  error,

  /// Dibatalkan pengguna.
  cancelled,
}

/// Unduhan model offline yang jalan DI LATAR BELAKANG (v0.8.0).
///
/// Masalah yang diperbaiki (gejala Fiz: "bahkan jalan pun enggak"):
/// 1. **Registrasi plugin** — v0.7.0 memakai plugin pihak ketiga
///    yang gagal terdaftar (MissingPluginException), jadi unduhan
///    tidak pernah mulai. Service ini membedakan error itu dari
///    gagal jaringan dan langsung berhenti dengan diagnosis yang
///    benar, bukan retry sia-sia.
/// 2. **Cek model menggantung** — `isModelDownloaded` tanpa timeout
///    bisa membekukan alur sebelum ada progres. Service ini memakai
///    cek ber-timeout 30 detik (lihat OfflineTranslator).
/// 3. **Timeout 5 menit** — di VPN 2–15 KB/s, model ~30 MB butuh
///    berjam-jam; timeout 5 menit membuat unduhan TIDAK PERNAH bisa
///    selesai. Service ini TIDAK memakai timeout unduhan: satu
///    percobaan dibiarkan berjalan selama yang dibutuhkan, dengan
///    retry ber-backoff kalau benar-benar gagal.
/// 4. **Tombol stuck** — status unduhan dulu disimpan di State
///    SettingsTab (`_downloadingModels`), jadi kalau Future
///    menggantung / pengguna pindah tab, tombol mati selamanya.
///    Service ini hidup selama aplikasi hidup (di AppDeps), jadi
///    keluar dari Pengaturan TIDAK membatalkan unduhan dan tombol
///    tidak pernah stuck: state selalu berasal dari service ini.
/// 5. **Lanjut antar restart** — flag `modelDownloadPending`
///    tersimpan di AppStore; saat aplikasi dibuka lagi dan model
///    belum siap, unduhan dilanjutkan otomatis di background.
///    Jujur: Google tidak menjamin unduhan parsial ML Kit
///    dilanjutkan dari titik yang sama — Play Services boleh
///    melanjutkan dari cache-nya atau mengulang dari awal; yang
///    dijamin service ini adalah unduhan DICOBA LAGI otomatis,
///    bukan diam.
///
/// Progres: ML Kit TIDAK memberi API progres persen/MB — yang
/// ditampilkan adalah langkah (cek plugin → cek model → unduh
/// Jepang → unduh Cina → unduh Indonesia), percobaan ke-n, dan
/// WAKTU BERLALU sejak unduhan dimulai, supaya Fiz tahu unduhannya
/// hidup. Model Cina (v0.9.0) bersifat OPSIONAL: kalau unduhannya
/// gagal setelah semua percobaan, unduhan Jepang + Indonesia tetap
/// diselesaikan dan aplikasi tetap jalan — hanya judul Cina yang
/// tidak bisa diterjemahkan offline.
class ModelDownloadService extends ChangeNotifier {
  ModelDownloadService({
    required this._translator,
    required this._store,
    List<Duration>? retryBackoffOverride,
  }) : _retryBackoff = retryBackoffOverride ?? retryBackoff;

  final OfflineTranslator _translator;
  final AppStore _store;

  ModelDownloadPhase _phase = ModelDownloadPhase.idle;
  ModelDownloadPhase get phase => _phase;

  /// Teks langkah saat ini ("Langkah 3/5: mengunduh model Cina…").
  String _step = 'Belum mengunduh.';
  String get step => _step;

  /// Model yang sedang diunduh ("Jepang"/"Indonesia"/null).
  String? _currentModel;
  String? get currentModel => _currentModel;

  /// Percobaan ke-n untuk model saat ini (1-based).
  int _attempt = 0;
  int get attempt => _attempt;

  /// Waktu mulai unduhan berjalan (null kalau tidak berjalan).
  DateTime? _startedAt;
  DateTime? get startedAt => _startedAt;

  /// Waktu berlalu sejak unduhan dimulai (diperbarui tiap detik).
  Duration _elapsed = Duration.zero;
  Duration get elapsed => _elapsed;

  /// Pesan diagnosis kegagalan yang bisa dibaca (null kalau sukses).
  String? _lastError;
  String? get lastError => _lastError;

  /// Exception mentah terakhir (ditampilkan di Pengaturan sebagai
  /// detail, supaya error registrasi tidak hilang).
  String? _lastRawError;
  String? get lastRawError => _lastRawError;

  /// True kalau unduhan sedang berjalan (checking/downloading).
  bool get isRunning =>
      _phase == ModelDownloadPhase.checking ||
      _phase == ModelDownloadPhase.downloading;

  bool get modelsReady => _translator.modelsReady;

  Timer? _elapsedTimer;
  bool _cancelRequested = false;
  Future<void>? _run;

  /// Jeda antar percobaan ulang (backoff): percobaan 1 langsung,
  /// lalu 30 dtk, 1 mnt, 2 mnt, 5 mnt. Maks 5 percobaan per model.
  /// Bisa di-override di test supaya retry tidak menunggu lama.
  static const maxAttemptsPerModel = 5;
  static const List<Duration> retryBackoff = [
    Duration.zero,
    Duration(seconds: 30),
    Duration(minutes: 1),
    Duration(minutes: 2),
    Duration(minutes: 5),
  ];

  final List<Duration> _retryBackoff;

  /// True kalau model Cina gagal diunduh (opsional, v0.9.0) —
  /// ditampilkan sebagai catatan di langkah akhir, bukan error.
  /// v0.9.5: dipakai player untuk menampilkan alasan jujur saat
  /// subtitle Cina tidak bisa diterjemahkan (bukan diam-diam
  /// menampilkan teks Cina sebagai "Indonesia").
  bool _chineseFailed = false;
  bool get chineseFailed => _chineseFailed;

  /// Mulai unduhan di background. Kalau sudah berjalan, tidak
  /// memulai yang kedua (no-op) — tidak ada unduhan ganda.
  /// Mengembalikan Future yang selesai saat unduhan selesai/gagal/
  /// dibatalkan; pemanggil BOLEH tidak menunggu (fire-and-forget).
  Future<void> startDownload() {
    if (isRunning) return _run ?? Future.value();
    _cancelRequested = false;
    _lastError = null;
    _lastRawError = null;
    _run = _runDownload();
    return _run!;
  }

  /// Minta batalkan unduhan. Unduhan ML Kit yang sedang berjalan di
  /// Play Services tidak bisa dipaksa berhenti dari sini — flag ini
  /// menghentikan retry dan menandai dibatalkan; kalau Play Services
  /// tetap menyelesaikan unduhannya di background, `checkModels`
  /// berikutnya akan menemukannya sebagai siap.
  void cancelDownload() {
    _cancelRequested = true;
    if (!isRunning) {
      _phase = ModelDownloadPhase.cancelled;
      _step = 'Unduhan dibatalkan.';
      notifyListeners();
    }
  }

  /// Lanjutkan unduhan tertunda saat aplikasi dibuka (dipanggil dari
  /// main() setelah AppDeps siap). Tidak melakukan apa-apa kalau
  /// tidak ada flag tertunda atau model sudah siap.
  Future<void> resumePending() async {
    if (!_store.modelDownloadPending) return;
    if (await _translator.checkModels()) {
      await _store.setModelDownloadPending(false);
      _phase = ModelDownloadPhase.done;
      _step = 'Model siap — terjemahan offline bisa dipakai.';
      notifyListeners();
      return;
    }
    await startDownload();
  }

  Future<void> _runDownload() async {
    _phase = ModelDownloadPhase.checking;
    _startedAt = DateTime.now();
    _elapsed = Duration.zero;
    _chineseFailed = false;
    _startElapsedTimer();
    await _store.setModelDownloadPending(true);
    _setStep('Langkah 1/5: memeriksa plugin penerjemah…');
    notifyListeners();

    // Langkah 1: self-test registrasi plugin native.
    final alive = await _translator.channelAlive();
    if (!alive) {
      await _fail(
        'Plugin penerjemah tidak terdaftar di build ini. '
        'Unduhan tidak bisa mulai — ini bug build, bukan jaringan '
        'atau VPN. Perbarui aplikasi ke versi yang sudah diperbaiki.',
        raw: 'MissingPluginException: no handler for channel '
            'suara_asmr_translator (ping gagal)',
        registrationError: true,
      );
      return;
    }
    if (_cancelRequested) {
      await _cancelled();
      return;
    }

    // Langkah 2–4: unduh Jepang, Cina, lalu Indonesia (v0.9.0).
    const order = [
      OfflineTranslator.sourceBcp,
      OfflineTranslator.chineseBcp,
      OfflineTranslator.targetBcp,
    ];
    for (var i = 0; i < order.length; i++) {
      final bcp = order[i];
      final name = switch (bcp) {
        OfflineTranslator.sourceBcp => 'Jepang',
        OfflineTranslator.chineseBcp => 'Cina',
        _ => 'Indonesia',
      };
      // Langkah per model: 2/5 Jepang, 3/5 Cina, 4/5 Indonesia.
      final stepLabel = 'Langkah ${2 + i}/5';
      _currentModel = name;
      _phase = ModelDownloadPhase.checking;
      _setStep('$stepLabel: memeriksa model $name…');
      notifyListeners();

      final already = await _translator.isModelDownloadedSafe(bcp);
      if (already) {
        _setStep('Model $name sudah ada — dilewati.');
        notifyListeners();
        continue;
      }
      if (_cancelRequested) {
        await _cancelled();
        return;
      }

      final ok = await _downloadOneModel(
        bcp,
        name,
        stepLabel: stepLabel,
        optional: bcp == OfflineTranslator.chineseBcp,
      );
      if (!ok) {
        // Cina opsional (v0.9.0): gagal di sini TIDAK menggagalkan
        // seluruh unduhan — lanjut ke Indonesia.
        if (bcp == OfflineTranslator.chineseBcp) {
          _chineseFailed = true;
          _setStep(
            'Model Cina gagal diunduh — judul Cina tidak bisa '
            'diterjemahkan offline. Model Jepang + Indonesia tetap '
            'diunduh.',
          );
          notifyListeners();
          continue;
        }
        return; // _fail/_cancelled sudah dipanggil di dalam.
      }
      if (_cancelRequested) {
        await _cancelled();
        return;
      }
    }

    _currentModel = null;
    _phase = ModelDownloadPhase.checking;
    _setStep('Langkah 5/5: memeriksa hasil unduhan…');
    notifyListeners();
    final ready = await _translator.checkModels();
    if (ready) {
      _stopElapsedTimer();
      _phase = ModelDownloadPhase.done;
      _step = 'Model siap — terjemahan offline bisa dipakai.'
          '${_chineseFailed ? ' Catatan: model Cina tidak terunduh — '
              'judul Cina tidak diterjemahkan offline.' : ''}';
      await _store.setModelDownloadPending(false);
      await _store.setOfflineModelsDownloaded(true);
      notifyListeners();
      return;
    }
    await _fail(
      'Model selesai diunduh tapi ML Kit tidak menemukannya. '
      'Tutup aplikasi lalu buka lagi; kalau tetap gagal, hapus data '
      'aplikasi (Pengaturan HP → Aplikasi → Suara ASMR → '
      'Penyimpanan → Hapus data) lalu unduh ulang.',
    );
  }

  /// Unduh satu model TANPA timeout, retry ber-backoff kalau gagal.
  /// Mengembalikan true kalau model akhirnya siap. Kalau
  /// [optional] true (model Cina, v0.9.0), kegagalan setelah semua
  /// percobaan hanya mengembalikan false TANPA menandai error —
  /// pemanggil yang memutuskan lanjut atau berhenti.
  Future<bool> _downloadOneModel(
    String bcp,
    String name, {
    required String stepLabel,
    bool optional = false,
  }) async {
    Object? lastError;
    for (var attempt = 1;
        attempt <= maxAttemptsPerModel && !_cancelRequested;
        attempt++) {
      _attempt = attempt;
      _phase = ModelDownloadPhase.downloading;
      _setStep(
        '$stepLabel: mengunduh model $name… '
        '(percobaan $attempt/$maxAttemptsPerModel) — '
        'biarkan berjalan, boleh keluar dari Pengaturan.',
      );
      notifyListeners();
      try {
        // TANPA timeout: di koneksi 2–15 KB/s, model ~30 MB butuh
        // berjam-jam — timeout 5 menit v0.7.0 membuat unduhan tidak
        // pernah bisa selesai. Unduhan dibiarkan jalan; pengguna
        // bisa membatalkan manual lewat tombol Batalkan.
        await _translator.engineDownloadModel(bcp);
        return true;
      } catch (e) {
        lastError = e;
        _lastRawError = e.toString();
        // Error registrasi: jangan retry sia-sia — kecuali model
        // opsional, yang kegagalannya ditangani pemanggil.
        if (_isMissingPlugin(e) && !optional) {
          return _failRegistration(
            'Plugin penerjemah tidak terdaftar di build ini '
            '(MissingPluginException saat mengunduh model $name). '
            'Unduhan tidak bisa mulai — ini bug build, bukan '
            'jaringan atau VPN. Perbarui aplikasi ke versi yang '
            'sudah diperbaiki.',
            raw: e.toString(),
          );
        }
        if (attempt >= maxAttemptsPerModel || _cancelRequested) break;
        final wait = _retryBackoff[(attempt - 1) % _retryBackoff.length];
        _phase = ModelDownloadPhase.downloading;
        _setStep(
          'Model $name gagal (percobaan $attempt/'
          '$maxAttemptsPerModel). Coba lagi dalam '
          '${_formatDuration(wait)}…',
        );
        notifyListeners();
        await _cancellableDelay(wait);
      }
    }
    if (_cancelRequested) return _cancelled();
    if (optional) return false;
    return _fail(
      _downloadErrorText(name, lastError),
      raw: lastError?.toString(),
    );
  }

  Future<void> _cancellableDelay(Duration d) async {
    final end = DateTime.now().add(d);
    while (DateTime.now().isBefore(end)) {
      if (_cancelRequested) return;
      final left = end.difference(DateTime.now());
      await Future.delayed(
        left < const Duration(seconds: 1)
            ? left
            : const Duration(seconds: 1),
      );
    }
  }

  bool _isMissingPlugin(Object? e) =>
      e.toString().contains('MissingPluginException');

  Future<bool> _failRegistration(String message, {String? raw}) async {
    _stopElapsedTimer();
    _phase = ModelDownloadPhase.error;
    _lastError = message;
    _lastRawError = raw ?? _lastRawError;
    _step = message;
    _currentModel = null;
    // Error registrasi tidak akan sembuh dengan retry — jangan
    // tandai tertunda, supaya startup berikutnya tidak mengulang
    // unduhan yang pasti gagal.
    await _store.setModelDownloadPending(false);
    notifyListeners();
    return false;
  }

  Future<bool> _fail(String message, {String? raw, bool registrationError = false}) async {
    if (registrationError) return _failRegistration(message, raw: raw);
    _stopElapsedTimer();
    _phase = ModelDownloadPhase.error;
    _lastError = message;
    _lastRawError = raw ?? _lastRawError;
    _step = message;
    _currentModel = null;
    notifyListeners();
    return false;
  }

  Future<bool> _cancelled() async {
    _stopElapsedTimer();
    _phase = ModelDownloadPhase.cancelled;
    _step = 'Unduhan dibatalkan.';
    _currentModel = null;
    await _store.setModelDownloadPending(false);
    notifyListeners();
    return false;
  }

  void _setStep(String s) {
    _step = s;
  }

  void _startElapsedTimer() {
    _elapsedTimer?.cancel();
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_startedAt == null) return;
      _elapsed = DateTime.now().difference(_startedAt!);
      notifyListeners();
    });
  }

  void _stopElapsedTimer() {
    _elapsedTimer?.cancel();
    _elapsedTimer = null;
    if (_startedAt != null) {
      _elapsed = DateTime.now().difference(_startedAt!);
    }
  }

  static String _formatDuration(Duration d) {
    if (d.inMinutes >= 1) return '${d.inMinutes} menit';
    return '${d.inSeconds} detik';
  }

  static String _downloadErrorText(String modelName, Object? e) {
    final raw = e?.toString() ?? 'error tidak diketahui';
    final s = raw.toLowerCase();
    final detail = raw.length > 160 ? '${raw.substring(0, 160)}…' : raw;
    if (s.contains('socketexception') ||
        s.contains('failed host lookup') ||
        s.contains('connection') ||
        s.contains('network') ||
        s.contains('unreachable')) {
      return 'Model $modelName: server Google tidak bisa dijangkau '
          'dari jaringan ini. Coba matikan VPN, lalu unduh lagi '
          'dengan Wi-Fi / data seluler.\n($detail)';
    }
    if (s.contains('play services') ||
        s.contains('googleplayservices') ||
        s.contains('not available') ||
        s.contains('api not available')) {
      return 'Model $modelName: Google Play Services tidak tersedia '
          'atau perlu diperbarui di HP ini. Perbarui Google Play '
          'Services di Play Store, lalu unduh lagi.\n($detail)';
    }
    if (s.contains('space') || s.contains('storage') || s.contains('disk')) {
      return 'Model $modelName: penyimpanan HP penuh. Kosongkan ruang '
          '(model butuh ~90 MB untuk Jepang + Cina + Indonesia).\n($detail)';
    }
    return 'Model $modelName gagal diunduh setelah '
        '$maxAttemptsPerModel percobaan. Coba lagi; kalau tetap '
        'gagal, periksa Google Play Services dan koneksi.\n($detail)';
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    super.dispose();
  }
}
