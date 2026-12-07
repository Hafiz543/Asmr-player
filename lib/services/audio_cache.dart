import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../api/asmr_api.dart';
import '../models/work.dart';

/// Cache audio otomatis (v0.9.3, item 18): track yang sudah diputar
/// diunduh di background ke folder cache terpisah, supaya pemutaran
/// berikutnya tidak load ulang dan unduhan eksplisit bisa mengambil
/// dari cache tanpa unduh ulang.
///
/// Folder: `<penyimpanan eksternal aplikasi>/audio_cache`, di samping
/// folder unduhan (`.../Downloads`). Ditulis juga `.nomedia` kosong
/// supaya media scanner melewati folder ini.
///
/// TIDAK ADA batas ukuran cache (tidak diminta Fiz — jangan ditambah
/// diam-diam). Pembersihan dilakukan manual dari Pengaturan lewat
/// [clearAudioCache], yang menjaga file milik karya favorit dan file
/// yang sudah di-download.
///
/// Service ini TIDAK disambungkan sendiri ke player — integrasi
/// (memanggil [maybeCacheTrack] setelah track diputar dan memakai
/// [cachePathFor] sebagai `localPathFor`) dilakukan tahap integrasi.
/// Penamaan file SAMA dengan unduhan eksplisit (`{workId}_{nama asli}`)
/// supaya pencocokan di [clearAudioCache] dan di DownloadService bisa
/// lewat nama file / DownloadRecord.
class AudioCache {
  AudioCache(this.api, {Dio? dio, Future<Directory> Function()? cacheDirResolver})
      : _dio = dio ?? Dio() {
    // Penugasan di badan konstruktor (bukan initializer list) supaya
    // nama parameter publik `cacheDirResolver` tetap bisa dipakai
    // pemanggil dari luar library — initializing formal privat tidak
    // bisa dipakai lintas library.
    _cacheDirResolver = cacheDirResolver;
  }

  final AsmrApi api;
  final Dio _dio;
  Future<Directory> Function()? _cacheDirResolver;

  /// Path file yang sedang diunduh ke cache (v0.9.3, integrasi item
  /// 18): dua pemanggil bersamaan untuk track yang sama tidak boleh
  /// menulis file yang sama sekaligus (mis. hook onTrackStarted yang
  /// terpanggil dua kali lewat jalur pemulihan) — pemanggil kedua
  /// langsung mengembalikan null, unduhan pertama yang jalan.
  final Set<String> _inFlight = <String>{};

  /// Siapkan satu folder (cache / unduhan): buat kalau belum ada dan
  /// tulis file `.nomedia` kosong supaya media scanner melewatinya.
  /// Dipakai [cacheDir] dan `DownloadService.downloadDir`.
  static Future<Directory> ensureDirWithNomedia(Directory dir) async {
    if (!await dir.exists()) await dir.create(recursive: true);
    final nomedia = File('${dir.path}/.nomedia');
    if (!await nomedia.exists()) await nomedia.writeAsString('');
    return dir;
  }

  /// Folder cache. Dibuat saat pertama dipakai (termasuk `.nomedia`).
  Future<Directory> get cacheDir async {
    final resolver = _cacheDirResolver;
    if (resolver != null) {
      return ensureDirWithNomedia(await resolver());
    }
    final base = await _cacheBaseDir();
    return ensureDirWithNomedia(Directory('${base.path}/audio_cache'));
  }

  /// Basis folder milik aplikasi: penyimpanan eksternal (terlihat dari
  /// file manager), fallback ke dokumen internal kalau tidak tersedia.
  static Future<Directory> _cacheBaseDir() async {
    Directory? base;
    try {
      base = await getExternalStorageDirectory();
    } catch (_) {
      base = null;
    }
    return base ?? await getApplicationDocumentsDirectory();
  }

  static String _safeName(String s) =>
      s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();

  /// Nama file cache untuk satu track — SAMA dengan
  /// `DownloadService.fileNameFor` supaya bisa dicocokkan.
  String fileNameFor(Work work, TrackNode track) =>
      '${work.id}_${_safeName(track.title)}';

  Future<File> cacheFile(Work work, TrackNode track) async {
    final dir = await cacheDir;
    return File('${dir.path}/${fileNameFor(work, track)}');
  }

  /// Path file cache kalau track sudah ter-cache, null kalau belum.
  /// Dipakai integrasi sebagai `localPathFor` pemutar.
  Future<String?> cachePathFor(Work work, TrackNode track) async {
    final file = await cacheFile(work, track);
    return await file.exists() ? file.path : null;
  }

  Future<bool> isCached(Work work, TrackNode track) async =>
      await cachePathFor(work, track) != null;

  /// Unduh track ke cache di background. Dipanggil integrasi SETELAH
  /// track mulai diputar — jangan dipanggil sebelum putar (supaya
  /// tidak mengunduh track yang tidak jadi didengar). Kalau sudah
  /// ter-cache, tidak unduh ulang. Gagal jaringan / token TIDAK
  /// throw — mengembalikan null supaya pemutaran tidak terganggu.
  /// Mengembalikan file cache kalau berhasil (atau sudah ada).
  Future<File?> maybeCacheTrack(Work work, TrackNode track) async {
    try {
      final existing = await cacheFile(work, track);
      if (await existing.exists()) return existing;
      // Jangan unduh file yang sama dua kali bersamaan (lihat
      // _inFlight): pemanggil kedua langsung mengembalikan null.
      if (!_inFlight.add(existing.path)) return null;
      try {
        await api.ensureLoggedIn();
        final url = track.mediaDownloadUrl ??
            track.mediaStreamUrl ??
            api.downloadUrl(track.hash);
        await _dio.download(
          url,
          existing.path,
          options: Options(headers: {
            if (api.hasToken) 'Authorization': 'Bearer ${api.token}',
            'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
            'Origin': 'https://asmr.one',
            'Referer': 'https://asmr.one/',
          }),
        );
        return await existing.exists() ? existing : null;
      } catch (_) {
        return null;
      } finally {
        _inFlight.remove(existing.path);
      }
    } catch (_) {
      return null;
    }
  }

  /// workId dari nama file `{workId}_{nama}` — null kalau nama tidak
  /// mengikuti pola itu (mis. file lain yang nyasar ke folder cache).
  static int? workIdOfFileName(String name) {
    final i = name.indexOf('_');
    if (i <= 0) return null;
    return int.tryParse(name.substring(0, i));
  }

  /// Hapus isi folder cache, KECUALI file milik karya favorit dan
  /// file yang sudah di-download (dicocokkan lewat workId di nama
  /// file / nama file di [downloadedFileNames], yaitu nama-nama dari
  /// `DownloadRecord`). File `.nomedia` selalu dipertahankan.
  /// Mengembalikan jumlah file yang dihapus.
  Future<int> clearAudioCache({
    required Set<int> favoriteWorkIds,
    required Set<String> downloadedFileNames,
  }) async {
    final dir = await cacheDir;
    if (!await dir.exists()) return 0;
    var deleted = 0;
    final items = await dir.list().toList();
    for (final item in items) {
      if (item is! File) continue;
      final name = item.path.split('/').last;
      if (name == '.nomedia') continue;
      final workId = workIdOfFileName(name);
      if (workId != null && favoriteWorkIds.contains(workId)) continue;
      if (downloadedFileNames.contains(name)) continue;
      try {
        await item.delete();
        deleted++;
      } catch (_) {
        // File sedang dipakai / tidak bisa dihapus — lewati saja.
      }
    }
    return deleted;
  }

  /// Total ukuran isi folder cache (byte), tidak termasuk `.nomedia`.
  Future<int> cacheSizeBytes() async {
    final dir = await cacheDir;
    if (!await dir.exists()) return 0;
    var total = 0;
    final items = await dir.list().toList();
    for (final item in items) {
      if (item is! File) continue;
      if (item.path.split('/').last == '.nomedia') continue;
      try {
        total += await item.length();
      } catch (_) {}
    }
    return total;
  }
}
