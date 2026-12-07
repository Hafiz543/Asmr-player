import 'dart:io';

import 'package:mariannmt_wrapper/mariannmt_wrapper.dart';
import 'package:path/path.dart' as p;

/// Penerjemah offline ALTERNATIF: Bergamot / Marian (Firefox
/// Translations) — v0.8.0, Track B.
///
/// Jawaban atas pertanyaan Fiz "bisakah model diunduh manual":
/// model ML Kit TIDAK bisa diunduh manual (Google tidak
/// mempublikasikan file-nya; hanya RemoteModelManager miliknya yang
/// boleh mengunduh). Tapi model Mozilla Firefox Translations BISA:
/// file-nya dipublikasikan bebas di registry Mozilla sebagai .gz,
/// dan bisa dijalankan di HP Android (arm64) lewat plugin Flutter
/// `mariannmt_wrapper` (FFI ke Bergamot/Marian).
///
/// Alur: Jepang -> Inggris -> Indonesia (pivot, karena Mozilla
/// tidak punya model ja->id langsung). Model yang dipakai:
/// - ja-en "base-memory" (Release Android, hemat memori HP):
///   model.jaen.intgemm.alphas.bin.gz ~32,6 MB + vocab ~0,7 MB +
///   lex ~4,8 MB.
/// - en-id "tiny" (Release):
///   model.enid.intgemm.alphas.bin.gz ~12,5 MB + vocab ~0,4 MB +
///   lex ~1,7 MB.
/// - zh-en "base-memory" (Release Android, v0.9.0 — fallback judul
///   Cina): model.zhen.intgemm.alphas.bin.gz (uncompressed
///   ~44,0 MB) + vocab.zhen.spm + lex.50.50.zhen.s2t.bin.
/// Total unduhan manual ~90 MB (.gz). Sumber: registry Mozilla
/// https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/db/models.json
/// (baseUrl di dalamnya). Model Mozilla berlisensi MPL-2.0.
///
/// Import di aplikasi: pengguna memilih ke-9 file .gz (atau file
/// yang sudah di-decompress), aplikasi men-decompress (gzip) dan
/// menyalinnya ke penyimpanan aplikasi
/// (`bergamot/ja-en/` + `bergamot/zh-en/` + `bergamot/en-id/`), lalu
/// memvalidasi. Saran untuk koneksi lambat: unduh file di laptop/PC
/// lalu pindahkan ke HP lewat kabel/USB, baru import di aplikasi.
///
/// Kualitas: model Mozilla (BLEU/chrF terukur di registry) umumnya
/// lebih natural daripada ML Kit per-baris-tanpa-konteks, tapi pivot
/// dua langkah bisa menambah kesalahan. Tetap kalah dari Gemini
/// (yang pakai konteks). Jujur soal ini di UI.
class BergamotTranslator {
  BergamotTranslator({
    required this.baseDir,
    MarianEngine? engine,
  }) : _engine = engine ?? RealMarianEngine();

  /// Folder dasar penyimpanan model (mis. .../app_docs/bergamot).
  /// Isinya: `ja-en/`, `zh-en/` dan `en-id/`, masing-masing berisi
  /// 3 file.
  final Directory baseDir;

  final MarianEngine _engine;

  static const String jaEnKey = 'ja-en';
  static const String enIdKey = 'en-id';

  /// Arah Cina→Inggris (v0.9.0): fallback judul track berbahasa
  /// Cina — pivot zh-en lalu en-id.
  static const String zhEnKey = 'zh-en';

  /// Nama file per arah (setelah di-decompress; .gz diterima saat import).
  static const Map<String, Map<String, String>> modelFiles = {
    jaEnKey: {
      'model': 'model.jaen.intgemm.alphas.bin',
      'vocab': 'vocab.jaen.spm',
      'lex': 'lex.50.50.jaen.s2t.bin',
    },
    zhEnKey: {
      'model': 'model.zhen.intgemm.alphas.bin',
      'vocab': 'vocab.zhen.spm',
      'lex': 'lex.50.50.zhen.s2t.bin',
    },
    enIdKey: {
      'model': 'model.enid.intgemm.alphas.bin',
      'vocab': 'vocab.enid.spm',
      'lex': 'lex.50.50.enid.s2t.bin',
    },
  };

  /// URL unduhan langsung (.gz) — ditampilkan di Pengaturan supaya
  /// Fiz bisa mengunduh sendiri. Varian ja-en dan zh-en yang dipakai
  /// adalah "base-memory" (Release Android, lebih kecil & hemat
  /// memori). URL disalin persis dari registry Mozilla
  /// (.../db/models.json, baseUrl di dalamnya) — JANGAN ditebak.
  static const Map<String, Map<String, String>> downloadUrls = {
    jaEnKey: {
      'model':
          'https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/models/ja-en/cjk_retrain_base-memory_NLRJLD_pQFyrvgKtbie2nA/exported/model.jaen.intgemm.alphas.bin.gz',
      'vocab':
          'https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/models/ja-en/cjk_retrain_base-memory_NLRJLD_pQFyrvgKtbie2nA/exported/vocab.jaen.spm.gz',
      'lex':
          'https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/models/ja-en/cjk_retrain_base-memory_NLRJLD_pQFyrvgKtbie2nA/exported/lex.50.50.jaen.s2t.bin.gz',
    },
    zhEnKey: {
      'model':
          'https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/models/zh-en/cjk_retrain_base-memory_cNY_yaJCStGwnTeXgW8A5w/exported/model.zhen.intgemm.alphas.bin.gz',
      'vocab':
          'https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/models/zh-en/cjk_retrain_base-memory_cNY_yaJCStGwnTeXgW8A5w/exported/vocab.zhen.spm.gz',
      'lex':
          'https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/models/zh-en/cjk_retrain_base-memory_cNY_yaJCStGwnTeXgW8A5w/exported/lex.50.50.zhen.s2t.bin.gz',
    },
    enIdKey: {
      'model':
          'https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/models/en-id/spring-2024_bbjDBFoDTNGSUo2if3ET_A/exported/model.enid.intgemm.alphas.bin.gz',
      'vocab':
          'https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/models/en-id/spring-2024_bbjDBFoDTNGSUo2if3ET_A/exported/vocab.enid.spm.gz',
      'lex':
          'https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/models/en-id/spring-2024_bbjDBFoDTNGSUo2if3ET_A/exported/lex.50.50.enid.s2t.bin.gz',
    },
  };

  Directory _dirFor(String key) => Directory(p.join(baseDir.path, key));

  /// File yang hilang untuk satu arah (kosong = lengkap).
  Future<List<String>> missingFiles(String key) async {
    final files = modelFiles[key]!;
    final missing = <String>[];
    for (final entry in files.entries) {
      final f = File(p.join(_dirFor(key).path, entry.value));
      if (!await f.exists()) missing.add(entry.value);
    }
    return missing;
  }

  /// Apakah kedua arah model lengkap di disk.
  Future<bool> checkModels() async {
    return (await missingFiles(jaEnKey)).isEmpty &&
        (await missingFiles(enIdKey)).isEmpty;
  }

  /// Apakah arah Cina lengkap di disk (zh-en + en-id, v0.9.0).
  Future<bool> checkChineseModels() async {
    return (await missingFiles(zhEnKey)).isEmpty &&
        (await missingFiles(enIdKey)).isEmpty;
  }

  /// Status singkat per arah untuk UI ("lengkap" / "kurang: ...").
  Future<Map<String, String>> status() async {
    final out = <String, String>{};
    for (final key in const [jaEnKey, zhEnKey, enIdKey]) {
      final missing = await missingFiles(key);
      out[key] = missing.isEmpty
          ? 'lengkap'
          : 'kurang: ${missing.join(', ')}';
    }
    return out;
  }

  /// Import file-file model yang dipilih pengguna.
  ///
  /// [paths] = path file yang dipilih (boleh .gz atau sudah
  /// di-decompress). File dikenali dari namanya: mengandung "jaen"
  /// -> ja-en, "zhen" -> zh-en, "enid" -> en-id; awalan
  /// "model."/"vocab."/"lex." menentukan jenisnya. File .gz
  /// di-decompress (streaming) ke folder model; file biasa disalin
  /// apa adanya.
  /// Mengembalikan daftar file yang berhasil diimport (nama tujuan);
  /// file yang tidak dikenali dilewati dan dicatat di [skipped].
  Future<BergamotImportResult> importFiles(
    List<String> paths, {
    List<String>? skipped,
  }) async {
    final imported = <String>[];
    final skippedOut = skipped ?? <String>[];
    for (final srcPath in paths) {
      final name = p.basename(srcPath);
      final match = _matchFile(name);
      if (match == null) {
        skippedOut.add(name);
        continue;
      }
      final (key, kind) = match;
      final destName = modelFiles[key]![kind]!;
      final destDir = _dirFor(key);
      await destDir.create(recursive: true);
      final dest = File(p.join(destDir.path, destName));
      final src = File(srcPath);
      if (!await src.exists()) {
        skippedOut.add('$name (tidak ditemukan)');
        continue;
      }
      if (name.endsWith('.gz')) {
        // Decompress streaming .gz -> file tujuan (hemat memori).
        final input = src.openRead().transform(gzip.decoder);
        final output = dest.openWrite();
        await input.pipe(output);
        await output.close();
      } else {
        await src.copy(dest.path);
      }
      imported.add('$key/$destName');
    }
    return BergamotImportResult(imported: imported, skipped: skippedOut);
  }

  /// Cocokkan nama file -> (arah, jenis) atau null kalau tidak dikenal.
  static (String, String)? _matchFile(String name) {
    final lower = name.toLowerCase();
    final String key;
    if (lower.contains('jaen')) {
      key = jaEnKey;
    } else if (lower.contains('zhen')) {
      key = zhEnKey;
    } else if (lower.contains('enid')) {
      key = enIdKey;
    } else {
      return null;
    }
    final String kind;
    if (lower.startsWith('model.')) {
      kind = 'model';
    } else if (lower.startsWith('vocab.')) {
      kind = 'vocab';
    } else if (lower.startsWith('lex.')) {
      kind = 'lex';
    } else {
      return null;
    }
    return (key, kind);
  }

  /// Konfigurasi YAML model untuk mariannmt_wrapper — formatnya
  /// mengikuti contoh resmi plugin (model + vocabs src/tgt,
  /// beam-size 1, int8shiftAlphaAll). Shortlist tidak dipakai
  /// contoh itu, jadi tidak dipakai di sini juga.
  String configFor(String key) {
    final dir = _dirFor(key).path;
    final files = modelFiles[key]!;
    return '''
models:
  - $dir/${files['model']}
vocabs:
  - $dir/${files['vocab']}
  - $dir/${files['vocab']}
beam-size: 1
normalize: 1.0
word-penalty: 0
max-length-break: 128
mini-batch-words: 1024
max-length-factor: 2.0
skip-cost: true
cpu-threads: 1
quiet: true
quiet-translation: true
gemm-precision: int8shiftAlphaAll
alignment: soft
''';
  }

  /// Arah model yang sudah dimuat ke engine (per kunci, v0.9.0 —
  /// dulu satu flag untuk ja-en + en-id; sekarang ada arah ketiga
  /// zh-en yang dimuat terpisah saat fallback Cina dipakai).
  final Set<String> _loadedKeys = {};

  Future<void> _loadKey(String key) async {
    if (_loadedKeys.contains(key)) return;
    await _engine.loadModel(configFor(key), key);
    _loadedKeys.add(key);
  }

  /// Terjemahkan [lines] Jepang -> Indonesia lewat pivot
  /// ja-en lalu en-id. Mengembalikan null kalau model belum lengkap.
  /// Baris kosong dikembalikan apa adanya; baris yang gagal
  /// diterjemahkan dikembalikan apa adanya (Jepang).
  Future<List<String>?> translateBatch(List<String> lines) =>
      translateBatchFrom(lines, 'ja');

  /// Terjemahkan [lines] dari bahasa sumber [sourceBcp] ('ja' atau
  /// 'zh', v0.9.0) ke Indonesia lewat pivot ke Inggris. 'zh' memakai
  /// model zh-en + en-id (fallback judul Cina). Mengembalikan null
  /// kalau model arah itu belum lengkap.
  Future<List<String>?> translateBatchFrom(
    List<String> lines,
    String sourceBcp,
  ) async {
    if (lines.isEmpty) return const [];
    final firstKey = sourceBcp == 'zh' ? zhEnKey : jaEnKey;
    if ((await missingFiles(firstKey)).isNotEmpty ||
        (await missingFiles(enIdKey)).isNotEmpty) {
      return null;
    }
    try {
      await _engine.initializeService();
      await _loadKey(firstKey);
      await _loadKey(enIdKey);
      final out = await _engine.pivotMultiple(lines, firstKey, enIdKey);
      if (out.length != lines.length) return null;
      return out;
    } catch (_) {
      return lines;
    }
  }

  /// Satu baris (dipakai tombol "Uji terjemahan" di Pengaturan).
  Future<String?> translateOne(String text) async {
    final out = await translateBatch([text]);
    if (out == null || out.isEmpty) return null;
    return out.first;
  }
}

/// Hasil import file model manual.
class BergamotImportResult {
  const BergamotImportResult({required this.imported, required this.skipped});

  /// Nama tujuan file yang berhasil diimport ("ja-en/model.…").
  final List<String> imported;

  /// Nama file yang dilewati (tidak dikenali / tidak ditemukan).
  final List<String> skipped;
}

/// Lapisan tipis di atas `MarianTranslator` (static) supaya bisa
/// diganti mock di test.
abstract class MarianEngine {
  Future<void> initializeService();
  Future<void> loadModel(String config, String key);
  Future<List<String>> pivotMultiple(
    List<String> inputs,
    String firstKey,
    String secondKey,
  );
}

/// Engine asli: plugin `mariannmt_wrapper` (Bergamot/Marian FFI).
class RealMarianEngine implements MarianEngine {
  @override
  Future<void> initializeService() =>
      MarianTranslator.initializeServiceAsync();

  @override
  Future<void> loadModel(String config, String key) =>
      MarianTranslator.loadModelAsync(config, key);

  @override
  Future<List<String>> pivotMultiple(
    List<String> inputs,
    String firstKey,
    String secondKey,
  ) =>
      MarianTranslator.pivotMultipleAsync(inputs, firstKey, secondKey);
}
