import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../api/asmr_api.dart';
import '../models/work.dart';

/// Unduh track/work lewat URL media asmr.one (stream/download).
/// Memakai token guest yang sama dengan streaming — tidak perlu membuka
/// halaman download di web. File disimpan di folder aplikasi, bisa
/// diputar offline dari tab Unduhan.
class DownloadService {
  DownloadService(this.api, {Dio? dio}) : _dio = dio ?? Dio();

  final AsmrApi api;
  final Dio _dio;

  Future<Directory> get _downloadDir async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/downloads');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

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
  Future<File> downloadTrack(
    Work work,
    TrackNode track, {
    void Function(double progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    await api.ensureLoggedIn();
    final url = track.mediaDownloadUrl ??
        track.mediaStreamUrl ??
        api.downloadUrl(track.hash);
    final file = await localFile(work, track);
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

  /// Daftar file unduhan yang ada di folder aplikasi.
  Future<List<File>> listDownloads() async {
    final dir = await _downloadDir;
    if (!await dir.exists()) return [];
    final items = await dir.list().toList();
    return items.whereType<File>().toList()
      ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
  }
}
