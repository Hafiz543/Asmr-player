import 'bergamot_translator.dart';
import 'native_translator_engine.dart';

/// Mode terjemahan subtitle (dipilih di Pengaturan, tersimpan lokal).
enum TranslationMode { auto, offline, gemini }

TranslationMode parseTranslationMode(String? raw) => switch (raw) {
      'offline' => TranslationMode.offline,
      'gemini' => TranslationMode.gemini,
      _ => TranslationMode.auto,
    };

/// Aturan pilih mesin: mode Offline selalu ML Kit; mode Otomatis pakai
/// Gemini kalau ada kunci, kalau tidak ada kunci pakai ML Kit.
bool useOfflineTranslator({
  required TranslationMode mode,
  required bool hasGeminiKey,
}) =>
    mode == TranslationMode.offline ||
    (mode == TranslationMode.auto && !hasGeminiKey);

/// Lapisan tipis di atas ML Kit supaya bisa diganti mock di test.
/// BCP code: Jepang 'ja', Cina 'zh', Indonesia 'id'.
abstract class OfflineTranslateEngine {
  Future<bool> isModelDownloaded(String bcpCode);
  Future<bool> downloadModel(String bcpCode, {bool isWifiRequired});
  Future<String> translateText(String text);

  /// Terjemahkan [text] dari bahasa sumber [sourceBcp] ('ja' atau
  /// 'zh'). Implementasi default memakai [translateText] (Jepang)
  /// supaya engine lama / mock di test tidak rusak — engine asli
  /// (ML Kit native) meng-override ini dan meneruskan bahasa
  /// sumbernya ke plugin.
  Future<String> translateTextFrom(String text, String sourceBcp) =>
      translateText(text);

  Future<void> close();
}

/// Engine asli v0.8.0: plugin native MILIK APLIKASI SENDIRI
/// (MethodChannel `suara_asmr_translator`, lihat
/// native_translator_engine.dart). Menggantikan
/// `google_mlkit_translation` yang gagal terdaftar di build release
/// (MissingPluginException — unduhan tidak pernah mulai sama sekali).
typedef MlKitOfflineTranslateEngine = NativeTranslatorEngine;

/// Penerjemah subtitle JP -> ID yang jalan sepenuhnya di HP (ML Kit).
///
/// - Tidak butuh kunci API dan tidak butuh internet saat menerjemahkan.
/// - Model Jepang + Indonesia diunduh sekali (butuh internet/VPN saat
///   mengunduh; unduhan memakai data seluler kalau tidak ada Wi-Fi).
/// - ML Kit tidak punya API batch: baris diterjemahkan satu per satu,
///   tanpa konteks baris tetangga — salah satu alasan hasilnya lebih
///   literal / kurang natural dibanding Gemini. Jujur soal ini di UI.
/// - Baris yang gagal diterjemahkan dikembalikan apa adanya (Jepang),
///   tidak pernah crash. Kalau model belum siap, translateBatch
///   mengembalikan null supaya pemanggil bisa menampilkan petunjuk
///   "Unduh model dulu", bukan diam-diam menampilkan Jepang.
///
/// v0.8.0: pemeriksaan model dibungkus timeout — `isModelDownloaded`
/// TANPA timeout di v0.7.0 bisa menggantung selamanya kalau Play
/// Services tidak menjawab, sehingga unduhan tidak pernah mulai dan
/// tidak ada progres/status sama sekali (gejala yang dilaporkan Fiz:
/// "bahkan jalan pun enggak").
class OfflineTranslator {
  OfflineTranslator({OfflineTranslateEngine? engine, this.bergamotFallback})
      : _engine = engine ?? MlKitOfflineTranslateEngine();

  final OfflineTranslateEngine _engine;

  /// Penerjemah cadangan (model manual Bergamot, v0.8.0): dipakai
  /// kalau model ML Kit belum siap tapi model Bergamot sudah
  /// diimport. Di-set dari AppDeps; null = tidak ada cadangan.
  final BergamotTranslator? bergamotFallback;

  static const String sourceBcp = 'ja';

  /// Bahasa sumber kedua (v0.9.0): Cina — judul track kebanyakan
  /// berbahasa Cina (mis. 视频1 相爱.mp3), bukan Jepang. Jalur utama
  /// tetap Jepang; Cina hanya dipakai sebagai fallback per judul
  /// kalau jalur Jepang mengembalikan judul tidak berubah.
  static const String chineseBcp = 'zh';
  static const String targetBcp = 'id';

  bool _ready = false;

  /// Pesan diagnosis unduhan terakhir (null = belum pernah gagal /
  /// unduhan terakhir sukses). Ditampilkan di Pengaturan supaya Fiz
  /// tahu kenapa model tidak terunduh — bukan sekadar "gagal".
  String? lastDownloadError;

  /// Self-test registrasi plugin native (v0.8.0): true kalau channel
  /// `suara_asmr_translator` merespons. False = plugin tidak
  /// terdaftar di build ini (BUKAN masalah jaringan) — Settings
  /// menampilkan pesan yang benar, bukan "periksa Play Services".
  Future<bool> channelAlive() async {
    final engine = _engine;
    if (engine is NativeTranslatorEngine) return engine.ping();
    return true;
  }

  /// Batas waktu pemeriksaan model (v0.8.0). Tanpa ini, satu panggilan
  /// `isModelDownloaded` yang menggantung (Play Services tidak
  /// menjawab) membekukan SELURUH alur unduhan sebelum ada progres.
  static const checkTimeout = Duration(seconds: 30);

  /// Cek satu model dengan timeout: timeout / exception = dianggap
  /// BELUM terunduh (bukan hang), supaya alur unduhan tetap jalan
  /// dan diagnosisnya tercatat di [lastDownloadError].
  /// [timeout] bisa di-override di test (default [checkTimeout]).
  Future<bool> isModelDownloadedSafe(
    String bcpCode, {
    Duration? timeout,
  }) async {
    try {
      return await _engine
          .isModelDownloaded(bcpCode)
          .timeout(timeout ?? checkTimeout);
    } catch (e) {
      lastDownloadError = _checkError(bcpCode, e);
      return false;
    }
  }

  static String _checkError(String bcpCode, Object e) {
    if (e.toString().contains('MissingPluginException')) {
      return 'Plugin penerjemah tidak terdaftar di build ini '
          '(MissingPluginException saat cek model $bcpCode). Ini bug '
          'build, bukan jaringan — laporkan ke developer.';
    }
    return 'Cek model $bcpCode tidak menjawab dalam '
        '${checkTimeout.inSeconds} detik (Play Services lambat / '
        'tidak merespons). Dianggap belum terunduh; unduhan tetap '
        'dicoba. ($e)';
  }

  /// Apakah kedua model sudah terunduh (dicek ke ML Kit, bukan ke flag).
  Future<bool> checkModels() async {
    try {
      final ja = await isModelDownloadedSafe(sourceBcp);
      final id = await isModelDownloadedSafe(targetBcp);
      _ready = ja && id;
      return _ready;
    } catch (_) {
      _ready = false;
      return false;
    }
  }

  /// Apakah model Cina + Indonesia sudah terunduh (untuk fallback
  /// judul Cina, v0.9.0). Dipisah dari [checkModels] supaya pengguna
  /// yang hanya punya model Jepang + Indonesia tetap bisa memakai
  /// terjemahan subtitle Jepang — Cina bersifat tambahan, bukan
  /// penghalang.
  Future<bool> checkChineseModels() async {
    try {
      final zh = await isModelDownloadedSafe(chineseBcp);
      final id = await isModelDownloadedSafe(targetBcp);
      return zh && id;
    } catch (_) {
      return false;
    }
  }

  /// Apakah SEMUA model (Jepang + Cina + Indonesia) sudah terunduh.
  Future<bool> checkAllModels() async {
    final primary = await checkModels();
    final chinese = await checkChineseModels();
    return primary && chinese;
  }

  bool get modelsReady => _ready;

  /// Batas waktu PER MODEL (v0.7.0). Tanpa timeout, unduhan model
  /// menggantung selamanya dan tampak "tidak bisa diunduh".
  static const modelDownloadTimeout = Duration(minutes: 5);

  /// Unduh model Jepang lalu Cina lalu Indonesia. [onStatus] dipanggil
  /// dengan pesan progres ("Mengunduh model Jepang…"). Mengembalikan
  /// true kalau kedua model siap dipakai. Gagal (mis. tanpa internet)
  /// mengembalikan false, bukan throw.
  Future<bool> downloadModels({void Function(String)? onStatus}) async {
    final result = await downloadModelsDetailed(onStatus: onStatus);
    return result.ok;
  }

  /// Versi lengkap unduhan model (v0.7.0) — perbaikan nyata, bukan
  /// sekadar pesan error:
  ///
  /// AKAR MASALAH lama: `downloadModels()` memanggil
  /// `downloadModel()` TANPA timeout, TANPA retry, dan menelan
  /// exception-nya (`catch (_)`) — jadi kalau unduhan macet
  /// (koneksi VPN Fiz 2–15 KB/s; model ~25–30 MB per bahasa =
  /// berjam-jam di kecepatan itu, atau Play Services tidak
  /// merespons), aplikasi diam saja dan pengguna hanya melihat
  /// "tidak bisa diunduh" tanpa tahu kenapa, dan tombol unduh
  /// tidak pernah dicoba ulang secara otomatis.
  ///
  /// Yang diubah:
  /// 1. Cek dulu apakah model SUDAH ada (isModelDownloaded) —
  ///    jangan unduh ulang model yang sebenarnya sudah siap.
  /// 2. Timeout 5 menit per model: kalau macet, batalkan dan coba
  ///    lagi, jangan menggantung selamanya.
  /// 3. Retry otomatis 1× per model sebelum menyerah.
  /// 4. `isWifiRequired: false` diteruskan dengan benar, jadi
  ///    unduhan memakai data seluler (4.5G) kalau tidak ada Wi-Fi.
  /// 5. Setiap kegagalan dicatat di [lastDownloadError] dengan
  ///    diagnosis yang bisa dibaca (bukan exception mentah).
  ///
  /// Catatan jujur yang tidak bisa di-code-away: ML Kit mengunduh
  /// model dari server Google lewat Google Play Services. Kalau
  /// Play Services tidak ada/rusak di HP, atau server Google tidak
  /// bisa dijangkau dari jaringan Fiz, unduhan TETAP tidak bisa
  /// jalan — dan Settings kini menampilkan itu beserta langkah
  /// perbaikannya (perbarui Play Services, coba tanpa VPN di
  /// Wi-Fi/data cepat). Terjemahan Gemini tetap tersedia sebagai
  /// jalan lain selama model offline belum siap.
  Future<ModelDownloadResult> downloadModelsDetailed({
    void Function(String)? onStatus,
    int retries = 1,
  }) async {
    for (final bcp in const [sourceBcp, chineseBcp, targetBcp]) {
      final name = switch (bcp) {
        sourceBcp => 'Jepang',
        chineseBcp => 'Cina',
        _ => 'Indonesia',
      };
      // 1. Model sudah ada? Lewati — jangan unduh ulang.
      // v0.8.0: pakai cek ber-timeout supaya alur tidak membeku
      // di sini kalau Play Services tidak menjawab.
      bool already = false;
      try {
        already = await isModelDownloadedSafe(bcp);
      } catch (_) {}
      if (already) {
        onStatus?.call('Model $name sudah ada.');
        continue;
      }
      // 2+3. Unduh dengan timeout + retry.
      Object? lastError;
      var done = false;
      for (var attempt = 0; attempt <= retries && !done; attempt++) {
        try {
          onStatus?.call(
            attempt == 0
                ? 'Mengunduh model $name…'
                : 'Mengunduh model $name… (coba lagi)',
          );
          await _engine
              .downloadModel(bcp, isWifiRequired: false)
              .timeout(modelDownloadTimeout);
          done = true;
        } catch (e) {
          lastError = e;
        }
      }
      if (!done) {
        _ready = false;
        lastDownloadError = _modelDownloadError(name, lastError);
        return ModelDownloadResult(ok: false, error: lastDownloadError);
      }
    }
    final ok = await checkModels();
    if (!ok) {
      _ready = false;
      lastDownloadError =
          'Model selesai diunduh tapi ML Kit tidak menemukannya. '
          'Coba tutup aplikasi lalu buka lagi; kalau tetap gagal, '
          'hapus data aplikasi (Pengaturan HP → Aplikasi → Suara ASMR '
          '→ Penyimpanan → Hapus data) lalu unduh ulang.';
      return ModelDownloadResult(ok: false, error: lastDownloadError);
    }
    lastDownloadError = null;
    return const ModelDownloadResult(ok: true);
  }

  static String _modelDownloadError(String modelName, Object? e) {
    final raw = e?.toString() ?? 'error tidak diketahui';
    final s = raw.toLowerCase();
    final detail = raw.length > 160 ? '${raw.substring(0, 160)}…' : raw;
    if (s.contains('timeoutexception') || s.contains('timed out')) {
      return 'Model $modelName: unduhan macet lebih dari 5 menit '
          '(koneksi terlalu lambat — di VPN 2–15 KB/s, model ~25 MB '
          'butuh berjam-jam). Coba lagi dengan VPN MATI di Wi-Fi / '
          'data cepat, atau biarkan berjalan lebih lama.\n($detail)';
    }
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
    return 'Model $modelName gagal diunduh. Coba lagi; kalau tetap '
        'gagal, periksa Google Play Services dan koneksi.\n($detail)';
  }

  /// Unduh satu model TANPA timeout (dipakai ModelDownloadService).
  /// Berbeda dengan [downloadModelsDetailed] yang memakai timeout
  /// 5 menit: di koneksi lambat (VPN 2–15 KB/s, model ~30 MB),
  /// timeout itu membuat unduhan tidak pernah bisa selesai.
  Future<bool> engineDownloadModel(String bcpCode) =>
      _engine.downloadModel(bcpCode, isWifiRequired: false);

  /// Terjemahkan [lines] satu per satu. Mengembalikan null kalau model
  /// belum siap; daftar kosong mengembalikan daftar kosong.
  /// v0.8.0: kalau model ML Kit belum siap tapi model manual Bergamot
  /// sudah diimport, pakai Bergamot sebagai cadangan.
  ///
  /// v0.9.0 — fallback Cina ([tryChineseFallback], default mati):
  /// judul track kebanyakan berbahasa CINA, sedangkan jalur utama
  /// hanya Jepang→Indonesia. Kalau [tryChineseFallback] true, baris
  /// yang dikembalikan jalur Jepang APA ADANYA (tidak berubah)
  /// dicoba lagi lewat jalur Cina→Indonesia (ML Kit model Cina
  /// kalau siap, kalau tidak Bergamot zh-en→en-id); dipakai hasil
  /// Cina kalau berubah. Dipakai untuk judul track
  /// (AppDeps.translateTrackTitles), BUKAN untuk subtitle — baris
  /// subtitle yang tidak berubah (seruan, nama) tidak boleh
  /// diterjemahkan ulang sebagai bahasa Cina.
  Future<List<String>?> translateBatch(
    List<String> lines, {
    bool tryChineseFallback = false,
  }) async {
    if (lines.isEmpty) return const [];
    List<String>? primary;
    if (!await checkModels()) {
      final fallback = bergamotFallback;
      if (fallback != null) {
        primary = await fallback.translateBatch(lines);
        if (primary == null) return null;
      } else {
        return null;
      }
    } else {
      primary = <String>[];
      for (final line in lines) {
        if (line.trim().isEmpty) {
          primary.add(line);
          continue;
        }
        try {
          primary.add(await _engine.translateText(line));
        } catch (_) {
          primary.add(line);
        }
      }
    }
    if (!tryChineseFallback) return primary;
    // Fallback Cina: hanya baris yang tidak berubah oleh jalur Jepang.
    final unchangedIdx = <int>[];
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].trim().isNotEmpty &&
          primary[i].trim() == lines[i].trim()) {
        unchangedIdx.add(i);
      }
    }
    if (unchangedIdx.isEmpty) return primary;
    final zhLines = unchangedIdx.map((i) => lines[i]).toList();
    final zhOut = await _translateChinese(zhLines);
    if (zhOut == null) return primary;
    final out = List<String>.from(primary);
    for (var k = 0; k < unchangedIdx.length && k < zhOut.length; k++) {
      final t = zhOut[k].trim();
      if (t.isNotEmpty && t != lines[unchangedIdx[k]].trim()) {
        out[unchangedIdx[k]] = zhOut[k];
      }
    }
    return out;
  }

  /// Terjemahkan [lines] dari Cina ke Indonesia: ML Kit model Cina
  /// dulu (kalau siap), kalau tidak Bergamot zh-en→en-id (model
  /// manual). Mengembalikan null kalau tidak ada jalur Cina yang
  /// siap — pemanggil memakai hasil jalur Jepang apa adanya.
  Future<List<String>?> _translateChinese(List<String> lines) async {
    if (await checkChineseModels()) {
      final out = <String>[];
      for (final line in lines) {
        try {
          out.add(await _engine.translateTextFrom(line, chineseBcp));
        } catch (_) {
          out.add(line);
        }
      }
      return out;
    }
    final fallback = bergamotFallback;
    if (fallback != null) {
      return fallback.translateBatchFrom(lines, chineseBcp);
    }
    return null;
  }

  Future<void> dispose() => _engine.close();
}

/// Hasil unduhan model offline (v0.7.0): `ok` + pesan diagnosis
/// yang bisa dibaca (`error` null kalau sukses).
class ModelDownloadResult {
  const ModelDownloadResult({required this.ok, this.error});

  final bool ok;

  /// Pesan diagnosis kegagalan (null kalau sukses).
  final String? error;
}
