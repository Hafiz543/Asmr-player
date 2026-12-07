import 'dart:io';

import 'package:flutter/services.dart';

/// Akses file lokal (v0.9.4, Bug E): izin storage runtime + buka
/// folder unduhan lewat intent yang andal + buka Pengaturan aplikasi.
/// Sisi native ada di MainActivity.kt (channel
/// `com.fiz.asmrplayer/file_access`).
///
/// Semua metode tidak pernah throw — channel belum ada / platform
/// bukan Android / izin ditolak semuanya berakhir false diam-diam
/// (pemanggil menampilkan pesan yang jujur, bukan crash).
class FileAccess {
  static const _channel = MethodChannel('com.fiz.asmrplayer/file_access');

  /// true kalau izin baca file sudah diberikan (di luar Android
  /// selalu true — tidak ada konsep izin ini).
  static Future<bool> isFilePermissionGranted() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>(
            'isFilePermissionGranted',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Minta izin baca file (READ_MEDIA_AUDIO di Android 13+,
  /// READ_EXTERNAL_STORAGE di bawahnya). Mengembalikan true kalau
  /// permintaan terkirim — BUKAN berarti izin diberikan; status
  /// akhirnya dicek ulang lewat [isFilePermissionGranted].
  static Future<bool> requestFilePermission() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('requestFilePermission') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Buka folder unduhan di file manager lewat
  /// ACTION_OPEN_DOCUMENT_TREE (native). False kalau intent gagal —
  /// pemanggil memakai fallback lain.
  static Future<bool> openDownloadFolder(String path) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'openDownloadFolder',
            {'path': path},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Buka halaman Pengaturan aplikasi di Pengaturan sistem (tempat
  /// pengguna bisa mengaktifkan izin secara manual).
  static Future<bool> openAppSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openAppSettings') ?? false;
    } catch (_) {
      return false;
    }
  }
}
