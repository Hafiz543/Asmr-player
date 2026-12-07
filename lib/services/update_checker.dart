import 'dart:convert';

import 'package:dio/dio.dart';

/// Versi aplikasi saat ini.
///
/// HARUS sama dengan `version:` di pubspec.yaml (0.9.3+16).
/// Sengaja pakai konstanta, bukan package_info_plus: lebih sederhana,
/// deterministik di test, dan tidak menambah dependensi plugin native.
/// Kalau pubspec di-bump, ubah juga dua konstanta ini.
const String kAppVersion = '0.9.3';
const int kAppBuildNumber = 16;

/// Versi semantik x.y.z (+ build). Parsing toleran: "v0.2.0", "0.2.0",
/// "0.2" (patch dianggap 0).
class AppVersion implements Comparable<AppVersion> {
  const AppVersion(this.major, this.minor, this.patch, [this.build = 0]);

  factory AppVersion.parse(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^v'), '');
    final parts = cleaned.split('.');
    int at(int i) {
      if (i >= parts.length) return 0;
      return int.tryParse(parts[i].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    }

    return AppVersion(at(0), at(1), at(2));
  }

  final int major;
  final int minor;
  final int patch;
  final int build;

  AppVersion withBuild(int build) => AppVersion(major, minor, patch, build);

  @override
  int compareTo(AppVersion other) {
    for (final pair in [
      (major, other.major),
      (minor, other.minor),
      (patch, other.patch),
      (build, other.build),
    ]) {
      if (pair.$1 != pair.$2) return pair.$1.compareTo(pair.$2);
    }
    return 0;
  }

  bool operator >(AppVersion other) => compareTo(other) > 0;
  bool operator <(AppVersion other) => compareTo(other) < 0;
  bool operator >=(AppVersion other) => compareTo(other) >= 0;
  bool operator <=(AppVersion other) => compareTo(other) <= 0;

  @override
  bool operator ==(Object other) =>
      other is AppVersion && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch, build);

  @override
  String toString() => '$major.$minor.$patch';
}

/// Hasil cek pembaruan.
enum UpdateCheckStatus {
  /// Versi terbaru sudah terpasang.
  upToDate,

  /// Ada versi lebih baru.
  available,

  /// Cek gagal — bukan berarti tidak ada update, hanya tidak bisa dicek.
  cannotCheck,
}

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.status,
    this.latestVersion,
    this.changelog,
    this.downloadUrl,
    this.message = '',
  });

  final UpdateCheckStatus status;
  final AppVersion? latestVersion;

  /// Catatan perubahan (dari version.json), bisa kosong.
  final String? changelog;

  /// Halaman unduhan di browser (releases GitHub). null kalau tidak ada.
  final String? downloadUrl;

  /// Pesan jujur berbahasa Indonesia untuk ditampilkan ke user.
  final String message;

  bool get hasUpdate => status == UpdateCheckStatus.available;
}

/// Fungsi ambil JSON dari URL. Bisa di-inject mock di test; default-nya
/// pakai Dio dengan timeout 10 detik.
typedef FetchJson = Future<Map<String, dynamic>> Function(String url);

Future<Map<String, dynamic>> _defaultFetchJson(String url) async {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
      headers: {'Accept': 'application/json'},
    ),
  );
  final res = await dio.get<String>(
    url,
    options: Options(responseType: ResponseType.plain),
  );
  final data = res.data ?? '';
  final decoded = jsonDecode(data);
  if (decoded is Map<String, dynamic>) return decoded;
  throw const FormatException('Respons bukan JSON object');
}

/// Penanda: fetch mengembalikan 404. Dipakai mock di test; implementasi
/// default mengubah DioException 404 menjadi ini supaya alur fallback
/// bisa dites tanpa Dio.
class UpdateNotFound implements Exception {
  const UpdateNotFound();
}

/// Cek pembaruan aplikasi dari GitHub (repo Hafiz543/asmr-player).
///
/// Urutan:
/// 1. `version.json` (file indeks versi di root repo, raw.githubusercontent)
/// 2. GitHub Releases API (`/releases/latest`, parse `tag_name` + `html_url`)
///
/// Repo ini dibuat PUBLIK oleh Fiz pada 2026-12-06 supaya Cek Pembaruan
/// bisa jalan — raw GitHub / Releases API sekarang bisa dibaca tanpa
/// login (terverifikasi: version.json bisa diakses publik). Pesan
/// "repo private" di bawah hanya fallback kalau suatu saat repo
/// dikembalikan ke private (kedua sumber 404). TIDAK ADA token GitHub
/// yang disematkan di APK. Cek ini tidak pernah crash dan tidak pernah
/// mengklaim ada update saat ceknya gagal.
class UpdateChecker {
  UpdateChecker({FetchJson? fetchJson})
      : _fetchJson = fetchJson ?? _defaultFetchJson;

  final FetchJson _fetchJson;

  static const String repo = 'Hafiz543/asmr-player';
  static const String versionJsonUrl =
      'https://raw.githubusercontent.com/$repo/main/version.json';
  static const String releasesApiUrl =
      'https://api.github.com/repos/$repo/releases/latest';

  /// Halaman releases (dibuka di browser kalau ada update).
  static const String releasesPageUrl = 'https://github.com/$repo/releases';

  /// Halaman Actions (artifact APK diunggah di sini tiap build).
  static const String actionsPageUrl = 'https://github.com/$repo/actions';

  static const String _privateRepoMessage =
      'Tidak bisa mengecek: repo ini private dan GitHub menolak tanpa '
      'login. Buka GitHub di browser (kamu sudah login di sana) lalu '
      'unduh artifact APK terbaru dari tab Actions.';

  Future<UpdateCheckResult> check({
    String currentVersion = kAppVersion,
    int currentBuild = kAppBuildNumber,
  }) async {
    final current = AppVersion.parse(currentVersion).withBuild(currentBuild);

    // 1) version.json — indeks versi (cara yang diminta Fiz).
    final versionJsonResult = await _tryVersionJson(current);
    if (versionJsonResult != null) return versionJsonResult;

    // 2) GitHub Releases API.
    try {
      final json = await _fetchJson(releasesApiUrl);
      final parsed = _fromReleaseJson(json);
      if (parsed != null) return _compare(current, parsed);
      return const UpdateCheckResult(
        status: UpdateCheckStatus.cannotCheck,
        message: 'Respons GitHub Releases tidak berisi tag versi.',
      );
    } on UpdateNotFound {
      return const UpdateCheckResult(
        status: UpdateCheckStatus.cannotCheck,
        message: _privateRepoMessage,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return const UpdateCheckResult(
          status: UpdateCheckStatus.cannotCheck,
          message: _privateRepoMessage,
        );
      }
      return UpdateCheckResult(
        status: UpdateCheckStatus.cannotCheck,
        message: _networkMessage(e),
      );
    } catch (e) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.cannotCheck,
        message: _networkMessage(e),
      );
    }
  }

  /// Coba version.json. Return null kalau sumber ini 404 (lanjut ke
  /// Releases API); selain itu kembalikan hasil final.
  Future<UpdateCheckResult?> _tryVersionJson(AppVersion current) async {
    try {
      final json = await _fetchJson(versionJsonUrl);
      final parsed = _fromVersionJson(json);
      if (parsed != null) return _compare(current, parsed);
      return const UpdateCheckResult(
        status: UpdateCheckStatus.cannotCheck,
        message: 'File version.json di repo tidak berisi versi yang valid.',
      );
    } on UpdateNotFound {
      return null;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      return UpdateCheckResult(
        status: UpdateCheckStatus.cannotCheck,
        message: _networkMessage(e),
      );
    } catch (e) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.cannotCheck,
        message: _networkMessage(e),
      );
    }
  }

  UpdateCheckResult _compare(AppVersion current, _LatestInfo latest) {
    if (latest.version > current) {
      final v = latest.version;
      return UpdateCheckResult(
        status: UpdateCheckStatus.available,
        latestVersion: v,
        changelog: latest.changelog,
        downloadUrl: latest.downloadUrl ?? releasesPageUrl,
        message: 'Ada pembaruan: versi $v+${v.build}.',
      );
    }
    return UpdateCheckResult(
      status: UpdateCheckStatus.upToDate,
      latestVersion: latest.version,
      message: 'Sudah versi terbaru ($current+${current.build}).',
    );
  }

  /// Parse version.json: {version, build, changelog, ...}
  _LatestInfo? _fromVersionJson(Map<String, dynamic> json) {
    final raw = json['version'];
    if (raw is! String || raw.trim().isEmpty) return null;
    var version = AppVersion.parse(raw);
    final build = json['build'];
    if (build is int) version = version.withBuild(build);
    final changelog = json['changelog'];
    return _LatestInfo(
      version: version,
      changelog: changelog is String ? changelog : null,
      downloadUrl: releasesPageUrl,
    );
  }

  /// Parse GitHub Releases API: {tag_name: "v0.2.0", html_url, body}
  _LatestInfo? _fromReleaseJson(Map<String, dynamic> json) {
    final tag = json['tag_name'];
    if (tag is! String || tag.trim().isEmpty) return null;
    final version = AppVersion.parse(tag);
    final htmlUrl = json['html_url'];
    final body = json['body'];
    return _LatestInfo(
      version: version,
      changelog: body is String && body.trim().isNotEmpty ? body : null,
      downloadUrl: htmlUrl is String ? htmlUrl : releasesPageUrl,
    );
  }

  String _networkMessage(Object e) {
    if (e is DioException) {
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.sendTimeout:
          return 'Tidak bisa mengecek: koneksi timeout (10 detik). '
              'Periksa internet / VPN lalu coba lagi.';
        case DioExceptionType.connectionError:
          return 'Tidak bisa mengecek: tidak ada internet atau host '
              'GitHub tidak terjangkau. Periksa internet / VPN lalu coba lagi.';
        default:
          return 'Tidak bisa mengecek pembaruan: $e';
      }
    }
    return 'Tidak bisa mengecek pembaruan: $e';
  }
}

class _LatestInfo {
  _LatestInfo({required this.version, this.changelog, this.downloadUrl});
  final AppVersion version;
  final String? changelog;
  final String? downloadUrl;
}
