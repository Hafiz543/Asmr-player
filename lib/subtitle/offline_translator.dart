import 'package:google_mlkit_translation/google_mlkit_translation.dart';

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
/// BCP code: Jepang 'ja', Indonesia 'id'.
abstract class OfflineTranslateEngine {
  Future<bool> isModelDownloaded(String bcpCode);
  Future<bool> downloadModel(String bcpCode, {bool isWifiRequired});
  Future<String> translateText(String text);
  Future<void> close();
}

/// Engine asli: Google ML Kit On-Device Translation (Android/iOS saja).
class MlKitOfflineTranslateEngine implements OfflineTranslateEngine {
  final _manager = OnDeviceTranslatorModelManager();
  OnDeviceTranslator? _translator;

  OnDeviceTranslator get _t => _translator ??= OnDeviceTranslator(
        sourceLanguage: TranslateLanguage.japanese,
        targetLanguage: TranslateLanguage.indonesian,
      );

  @override
  Future<bool> isModelDownloaded(String bcpCode) =>
      _manager.isModelDownloaded(bcpCode);

  @override
  Future<bool> downloadModel(String bcpCode, {bool isWifiRequired = true}) =>
      _manager.downloadModel(bcpCode, isWifiRequired: isWifiRequired);

  @override
  Future<String> translateText(String text) => _t.translateText(text);

  @override
  Future<void> close() async {
    await _translator?.close();
  }
}

/// Penerjemah subtitle JP -> ID yang jalan sepenuhnya di HP (ML Kit).
///
/// - Tidak butuh kunci API dan tidak butuh internet saat menerjemahkan.
/// - Model Jepang + Indonesia diunduh sekali (butuh internet/VPN saat
///   mengunduh; unduhan memakai data seluler kalau tidak ada Wi-Fi).
/// - ML Kit tidak punya API batch: baris diterjemahkan satu per satu,
///   tanpa konteks baris tetangga — salah satu alasan hasilnya lebih
///   literal / kurang natural dibanding Gemini. Jujur soal ini di UI.
/// - Baris yang gagal diterjemahkan dikembalikan apa adanya (Jepang),
///   tidak pernah crash. Kalau model belum diunduh, translateBatch
///   mengembalikan null supaya pemanggil bisa menampilkan petunjuk
///   "Unduh model dulu", bukan diam-diam menampilkan Jepang.
class OfflineTranslator {
  OfflineTranslator({OfflineTranslateEngine? engine})
      : _engine = engine ?? MlKitOfflineTranslateEngine();

  final OfflineTranslateEngine _engine;

  static const String sourceBcp = 'ja';
  static const String targetBcp = 'id';

  bool _ready = false;

  /// Apakah kedua model sudah terunduh (dicek ke ML Kit, bukan ke flag).
  Future<bool> checkModels() async {
    try {
      final ja = await _engine.isModelDownloaded(sourceBcp);
      final id = await _engine.isModelDownloaded(targetBcp);
      _ready = ja && id;
      return _ready;
    } catch (_) {
      _ready = false;
      return false;
    }
  }

  bool get modelsReady => _ready;

  /// Unduh model Jepang lalu Indonesia. [onStatus] dipanggil dengan
  /// pesan progres ("Mengunduh model Jepang…"). Mengembalikan true
  /// kalau kedua model siap dipakai. Gagal (mis. tanpa internet)
  /// mengembalikan false, bukan throw.
  Future<bool> downloadModels({void Function(String)? onStatus}) async {
    try {
      onStatus?.call('Mengunduh model Jepang…');
      await _engine.downloadModel(sourceBcp, isWifiRequired: false);
      onStatus?.call('Mengunduh model Indonesia…');
      await _engine.downloadModel(targetBcp, isWifiRequired: false);
      return await checkModels();
    } catch (_) {
      _ready = false;
      return false;
    }
  }

  /// Terjemahkan [lines] satu per satu. Mengembalikan null kalau model
  /// belum siap; daftar kosong mengembalikan daftar kosong.
  Future<List<String>?> translateBatch(List<String> lines) async {
    if (lines.isEmpty) return const [];
    if (!await checkModels()) return null;
    final out = <String>[];
    for (final line in lines) {
      if (line.trim().isEmpty) {
        out.add(line);
        continue;
      }
      try {
        out.add(await _engine.translateText(line));
      } catch (_) {
        out.add(line);
      }
    }
    return out;
  }

  Future<void> dispose() => _engine.close();
}
