import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../api/asmr_api.dart';
import '../models/work.dart';
import 'audio_cache.dart';

/// Unduh track/work lewat URL media asmr.one (stream/download).
/// Memakai token guest yang sama dengan streaming — tidak perlu membuka
/// halaman download di web. File disimpan di folder aplikasi, bisa
/// diputar offline dari tab Unduhan.
///
/// v0.9.3 (item 23): folder unduhan PINDAH dari dokumen internal
/// aplikasi (tidak terlihat dari file manager) ke penyimpanan
/// eksternal milik aplikasi
/// (`Android/data/com.fiz.asmrplayer.asmr_player/files/Downloads`) —
/// terlihat dari file manager, tapi tetap folder milik aplikasi (bukan
/// folder Download publik, supaya tidak mudah terlihat aplikasi lain).
/// File `.nomedia` kosong ditulis saat folder pertama dibuat supaya
/// media scanner / music player lain melewati folder ini.
/// Unduhan lama yang masih di folder internal TIDAK dipindah otomatis;
/// pakai [migrateLegacyDownloads] kalau mau memindahkannya.
///
/// v0.9.3 (item 18): unduh eksplisit mengecek cache audio dulu —
/// kalau track sudah ter-cache, file disalin dari cache tanpa unduh
/// ulang (nama file tetap `{workId}_{nama asli}`).
class DownloadService {
  DownloadService(this.api, {Dio? dio, AudioCache? audioCache, Future<Directory> Function()? downloadDirResolver})
      : _dio = dio ?? Dio(),
        _audioCache = audioCache ?? AudioCache(api) {
    // Lihat AudioCache: penugasan di badan konstruktor supaya nama
    // parameter publik `downloadDirResolver` tetap bisa dipakai
    // pemanggil dari luar library.
    _downloadDirResolver = downloadDirResolver;
  }

  final AsmrApi api;
  final Dio _dio;
  final AudioCache _audioCache;
  Future<Directory> Function()? _downloadDirResolver;

  /// Folder unduhan (eksternal milik aplikasi). Dibuat saat pertama
  /// dipakai, termasuk file `.nomedia` kosong.
  Future<Directory> get downloadDir async {
    final resolver = _downloadDirResolver;
    if (resolver != null) {
      return AudioCache.ensureDirWithNomedia(await resolver());
    }
    Directory? base;
    try {
      base = await getExternalStorageDirectory();
    } catch (_) {
      base = null;
    }
    base ??= await getApplicationDocumentsDirectory();
    return AudioCache.ensureDirWithNomedia(
      Directory('${base.path}/Downloads'),
    );
  }

  /// Path folder unduhan — ditampilkan di Pengaturan.
  Future<String> get downloadFolderPath async => (await downloadDir).path;

  Future<Directory> get _downloadDir => downloadDir;

  String _safeName(String s) =>
      s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();

  /// Nama file lokal untuk satu track: "`id`_nama file asli".
  String fileNameFor(Work work, TrackNode track) =>
      '${work.id}_${_safeName(track.title)}';

  Future<File> localFile(Work work, TrackNode track) async {
    final dir = await _downloadDir;
    return File('${dir.path}/${fileNameFor(work, track)}');
  }

  Future<bool> isDownloaded(Work work, TrackNode track) async {
    return (await localFile(work, track)).exists();
  }

  /// Unduh satu track. [onProgress] menerima 0.0 - 1.0 (-1 kalau total
  /// tidak diketahui). Mengembalikan file lokal.
  ///
  /// Kalau track sudah ada di cache audio (item 18), file disalin
  /// dari cache tanpa unduh ulang — tanpa menyentuh jaringan sama
  /// sekali. Kegagalan baca cache jatuh ke unduh normal.
  Future<File> downloadTrack(
    Work work,
    TrackNode track, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final file = await localFile(work, track);
    try {
      final cachedPath = await _audioCache.cachePathFor(work, track);
      if (cachedPath != null) {
        await File(cachedPath).copy(file.path);
        onProgress?.call(1.0);
        return file;
      }
    } catch (_) {
      // Cache tidak bisa dibaca — lanjut unduh normal.
    }
    await api.ensureLoggedIn();
    final url = track.mediaDownloadUrl ??
        track.mediaStreamUrl ??
        api.downloadUrl(track.hash);
    await _dio.download(
      url,
      file.path,
      cancelToken: cancelToken,
      options: Options(headers: {
        if (api.hasToken) 'Authorization': 'Bearer ${api.token}',
        'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
        'Origin': 'https://asmr.one',
        'Referer': 'https://asmr.one/',
      }),
      onReceiveProgress: (received, total) {
        if (onProgress == null) return;
        onProgress(total > 0 ? received / total : -1);
      },
    );
    return file;
  }

  /// Simpan file byte (mis. potongan WAV) ke folder unduhan.
  Future<File> saveDownloadBytes(String fileName, List<int> bytes) async {
    final dir = await _downloadDir;
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes);
    return file;
  }

  /// Daftar file unduhan yang ada di folder aplikasi (tanpa `.nomedia`).
  Future<List<File>> listDownloads() async {
    final dir = await _downloadDir;
    if (!await dir.exists()) return [];
    final items = await dir.list().toList();
    return items.whereType<File>().toList()
      ..removeWhere((f) => f.path.split('/').last == '.nomedia')
      ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
  }

  /// Pindahkan unduhan lama dari folder internal aplikasi
  /// (`getApplicationDocumentsDirectory()/downloads`, lokasi sebelum
  /// v0.9.3) ke folder unduhan baru. TIDAK dipanggil otomatis —
  /// integrasi memutuskan kapan memanggilnya (mis. sekali saat
  /// aplikasi dibuka setelah update). File yang namanya sudah ada di
  /// folder baru dilewati. Mengembalikan jumlah file yang dipindah.
  Future<int> migrateLegacyDownloads() async {
    final docs = await getApplicationDocumentsDirectory();
    final legacy = Directory('${docs.path}/downloads');
    if (!await legacy.exists()) return 0;
    final target = await _downloadDir;
    var moved = 0;
    final items = await legacy.list().toList();
    for (final item in items) {
      if (item is! File) continue;
      final name = item.path.split('/').last;
      if (name == '.nomedia') continue;
      final dest = File('${target.path}/$name');
      if (await dest.exists()) continue;
      try {
        await item.rename(dest.path);
        moved++;
      } catch (_) {
        // File sedang dipakai — lewati, coba lagi lain waktu.
      }
    }
    return moved;
  }
}
