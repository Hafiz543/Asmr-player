import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/asmr_api.dart';
import '../models/library.dart';
import '../models/work.dart';
import '../subtitle/translator.dart';

/// Penyimpanan lokal: pengaturan, favorit, riwayat, playlist, unduhan,
/// cache terjemahan. Semua tersimpan di HP, tidak dikirim ke mana pun.
/// v0.4.0: AppStore adalah ChangeNotifier supaya tab Katalog / Favorit /
/// Playlist / Riwayat / Unduhan langsung refresh saat data berubah.
class AppStore extends ChangeNotifier {
  AppStore._(this._prefs);
  final SharedPreferences _prefs;

  static Future<AppStore> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppStore._(prefs);
  }

  // ---- Host API ---------------------------------------------------------
  String get apiHost =>
      _prefs.getString('api_host') ?? AsmrApi.defaultHosts.first;
  Future<void> setApiHost(String v) => _prefs.setString('api_host', v);

  /// true = host "Otomatis" (pakai host default + fallback otomatis).
  bool get apiHostAuto => _prefs.getBool('api_host_auto') ?? true;
  Future<void> setApiHostAuto(bool v) =>
      _prefs.setBool('api_host_auto', v);

  // ---- Proxy sendiri (Cloudflare Worker, tanpa VPN) — v0.6.0 --------
  /// URL proxy Cloudflare Worker milik user, '' kalau tidak dipakai.
  /// Kalau diisi, SEMUA panggilan API lewat proxy ini (bukan api.asmr-*).
  /// Ini URL Worker milik user sendiri, bukan rahasia — boleh ikut
  /// diekspor di backup (tidak seperti token akun).
  String get proxyUrl => _prefs.getString('proxy_url') ?? '';
  Future<void> setProxyUrl(String v) async {
    await _prefs.setString('proxy_url', v);
    notifyListeners();
  }

  Future<void> clearProxyUrl() async {
    await _prefs.remove('proxy_url');
    notifyListeners();
  }

  /// Host terakhir yang berhasil dipakai (fallback otomatis, v0.6.0).
  /// Dipakai sebagai kandidat pertama saat startup berikutnya, supaya
  /// tidak selalu mulai dari host yang sudah terbukti mati.
  /// Hanya diisi saat mode Otomatis dan tanpa proxy.
  String get workingHost => _prefs.getString('working_host') ?? '';
  Future<void> setWorkingHost(String v) =>
      _prefs.setString('working_host', v);

  // ---- Akun asmr.one (token sesi, BUKAN login guest) -------------------
  /// Token sesi akun user (ditempel dari localStorage asmr.one, key
  /// `token`). TIDAK PERNAH ikut diekspor di backup.
  String get accountToken => _prefs.getString('account_token') ?? '';
  Future<void> setAccountToken(String v) =>
      _prefs.setString('account_token', v);
  String get accountName => _prefs.getString('account_name') ?? '';
  Future<void> setAccountName(String v) =>
      _prefs.setString('account_name', v);
  Future<void> clearAccount() async {
    await _prefs.remove('account_token');
    await _prefs.remove('account_name');
    notifyListeners();
  }

  String get geminiKey => _prefs.getString('gemini_key') ?? '';
  Future<void> setGeminiKey(String v) => _prefs.setString('gemini_key', v);

  bool get translateEnabled => _prefs.getBool('translate_enabled') ?? true;
  Future<void> setTranslateEnabled(bool v) =>
      _prefs.setBool('translate_enabled', v);

  /// Mode terjemahan: 'auto' (Gemini kalau ada kunci, kalau tidak
  /// Offline), 'offline' (ML Kit di HP), 'gemini' (Gemini saja).
  String get translationMode =>
      _prefs.getString('translation_mode') ?? 'auto';
  Future<void> setTranslationMode(String v) =>
      _prefs.setString('translation_mode', v);

  /// Apakah model offline pernah berhasil diunduh (dicatat setelah unduh
  /// sukses; sumber kebenaran tetap ML Kit isModelDownloaded).
  bool get offlineModelsDownloaded =>
      _prefs.getBool('offline_models_downloaded') ?? false;
  Future<void> setOfflineModelsDownloaded(bool v) =>
      _prefs.setBool('offline_models_downloaded', v);

  /// Unduhan model offline sedang tertunda (v0.8.0): di-set saat
  /// ModelDownloadService mulai mengunduh, dihapus saat selesai /
  /// dibatalkan / gagal registrasi. Saat aplikasi dibuka lagi dan
  /// flag ini masih ada, unduhan dilanjutkan otomatis di background.
  bool get modelDownloadPending =>
      _prefs.getBool('model_download_pending') ?? false;
  Future<void> setModelDownloadPending(bool v) =>
      _prefs.setBool('model_download_pending', v);

  bool get onlySubtitle => _prefs.getBool('only_subtitle') ?? false;
  Future<void> setOnlySubtitle(bool v) => _prefs.setBool('only_subtitle', v);

  /// Terjemahkan judul track ke Bahasa Indonesia (v0.7.0).
  /// Default NYALA: judul Jepang diterjemahkan lewat mesin yang sama
  /// dengan subtitle (Gemini kalau ada kunci, kalau tidak ML Kit
  /// offline kalau modelnya siap), dan hasilnya di-cache per track.
  bool get translateTrackTitles =>
      _prefs.getBool('translate_track_titles') ?? true;
  Future<void> setTranslateTrackTitles(bool v) =>
      _prefs.setBool('translate_track_titles', v);

  /// Bahasa UI (pemilih "Lang" ala asmr.one): 'id' (default),
  /// 'en', 'zh', 'ja'. Perubahan memicu notifyListeners supaya
  /// Beranda langsung me-render ulang labelnya.
  String get uiLang {
    final v = _prefs.getString('ui_lang') ?? 'id';
    return (v == 'en' || v == 'zh' || v == 'ja') ? v : 'id';
  }

  Future<void> setUiLang(String v) async {
    await _prefs.setString('ui_lang', v);
    notifyListeners();
  }

  /// Tampilan katalog ala asmr.one: 'grid' | 'list' | 'compact'.
  String get catalogView {
    final v = _prefs.getString('catalog_view') ?? 'grid';
    return (v == 'list' || v == 'compact') ? v : 'grid';
  }

  Future<void> setCatalogView(String v) async {
    await _prefs.setString('catalog_view', v);
    notifyListeners();
  }

  /// Skala font subtitle ala web: 0.8–1.6 (80–160%), default 1.0.
  /// subtitleSize lama dipertahankan sebagai turunan (16 * skala) supaya
  /// kode lama yang membacanya tidak rusak.
  double get subtitleScale {
    final v = _prefs.getDouble('subtitle_scale');
    if (v != null) return v.clamp(0.8, 1.6);
    return 1.0;
  }

  Future<void> setSubtitleScale(double v) async {
    await _prefs.setDouble('subtitle_scale', v.clamp(0.8, 1.6));
    notifyListeners();
  }

  double get subtitleSize => 16 * subtitleScale;
  Future<void> setSubtitleSize(double v) =>
      setSubtitleScale(v / 16);

  int get subtitleOffsetMs => _prefs.getInt('subtitle_offset_ms') ?? 0;
  Future<void> setSubtitleOffsetMs(int v) =>
      _prefs.setInt('subtitle_offset_ms', v);

  /// Mode subtitle pemutar: 'mati' | 'asli' | 'indonesia'. Default 'asli'.
  String get subtitleMode {
    final v = _prefs.getString('subtitle_mode') ?? 'asli';
    return (v == 'mati' || v == 'indonesia') ? v : 'asli';
  }

  Future<void> setSubtitleMode(String v) async {
    await _prefs.setString('subtitle_mode', v);
    notifyListeners();
  }

  /// Tampilkan dua bahasa (asli + terjemahan) bersamaan di pemutar.
  bool get subtitleDual => _prefs.getBool('subtitle_dual') ?? true;
  Future<void> setSubtitleDual(bool v) async {
    await _prefs.setBool('subtitle_dual', v);
    notifyListeners();
  }

  bool get dynamicColor => _prefs.getBool('dynamic_color') ?? true;
  Future<void> setDynamicColor(bool v) =>
      _prefs.setBool('dynamic_color', v);

  /// Kualitas streaming (v0.9.3, item 20): 'quality' | 'smooth'.
  /// BUKAN kualitas file — terverifikasi di web asmr.one (2026-12-07):
  /// URL stream SAMA di kedua pilihan (file asli lewat redirect 302
  /// ke CDN; tidak ada endpoint transcode / bitrate rendah). Yang
  /// berubah adalah perilaku pengambilan/buffering pemutar.
  /// Default 'smooth' (sama seperti web: "Smooth first").
  /// Getter/setter + key SharedPreferences: `streamingQuality`.
  String get streamingQuality {
    final v = _prefs.getString('streamingQuality') ?? 'smooth';
    return v == 'quality' ? 'quality' : 'smooth';
  }

  Future<void> setStreamingQuality(String v) async {
    await _prefs.setString(
      'streamingQuality',
      v == 'quality' ? 'quality' : 'smooth',
    );
    notifyListeners();
  }

  String get themeMode {
    final v = _prefs.getString('theme_mode') ?? 'system';
    return (v == 'light' || v == 'dark') ? v : 'system';
  }

  Future<void> setThemeMode(String v) async {
    final next = (v == 'light' || v == 'dark') ? v : 'system';
    await _prefs.setString('theme_mode', next);
    notifyListeners();
  }

  // ---- Tag blacklist (v0.9.3, item 21) ----------------------------------
  /// ID tag yang diblokir (mis. BL = 37). Disimpan seperti favorit:
  /// daftar string di SharedPreferences. Filter katalognya sendiri
  /// diterapkan di sisi klien oleh agen lain memakai
  /// `deps.store.blockedTagIds` — di sini hanya penyimpanan + UI.
  Set<int> get blockedTagIds {
    final raw = _prefs.getStringList('blocked_tag_ids') ?? const [];
    return raw.map((e) => int.tryParse(e)).whereType<int>().toSet();
  }

  Future<void> _saveBlockedTagIds(Set<int> ids) async {
    await _prefs.setStringList(
      'blocked_tag_ids',
      ids.map((e) => '$e').toList(),
    );
    notifyListeners();
  }

  Future<void> addBlockedTagId(int id) async {
    final ids = blockedTagIds..add(id);
    await _saveBlockedTagIds(ids);
  }

  Future<void> removeBlockedTagId(int id) async {
    final ids = blockedTagIds..remove(id);
    await _saveBlockedTagIds(ids);
  }

  Future<void> setBlockedTagId(int id, bool blocked) async {
    if (blocked) {
      await addBlockedTagId(id);
    } else {
      await removeBlockedTagId(id);
    }
  }

  bool isTagBlocked(int id) => blockedTagIds.contains(id);

  // ---- Favorit ----------------------------------------------------------
  Set<int> get favorites {
    final raw = _prefs.getStringList('favorites') ?? const [];
    return raw.map((e) => int.tryParse(e)).whereType<int>().toSet();
  }

  Future<void> toggleFavorite(int workId) async {
    final fav = favorites;
    if (fav.contains(workId)) {
      fav.remove(workId);
    } else {
      fav.add(workId);
    }
    await _prefs.setStringList(
      'favorites',
      fav.map((e) => '$e').toList(),
    );
    notifyListeners();
  }

  bool isFavorite(int workId) => favorites.contains(workId);

  /// Karya favorit lengkap (judul/cover) supaya tab Favorit bisa tampil
  /// offline tanpa fetch ulang per ID. Disimpan berdampingan dengan
  /// daftar ID lama (yang tetap jadi sumber kebenaran).
  List<Work> get favoriteWorks {
    final raw = _prefs.getString('favorite_works');
    final works = decodeJsonList<Work>(raw, Work.fromJson);
    final ids = favorites;
    return works.where((w) => ids.contains(w.id)).toList();
  }

  Future<void> setFavorite(Work work, bool fav) async {
    final ids = favorites;
    final works = favoriteWorks;
    if (fav) {
      ids.add(work.id);
      if (!works.any((w) => w.id == work.id)) works.add(work);
    } else {
      ids.remove(work.id);
      works.removeWhere((w) => w.id == work.id);
    }
    await _prefs.setStringList(
      'favorites',
      ids.map((e) => '$e').toList(),
    );
    await _prefs.setString(
      'favorite_works',
      encodeJsonList(works.map((w) => w.toJson()).toList()),
    );
    notifyListeners();
  }

  // ---- Riwayat (maks 40 entri, terbaru dulu) ---------------------------
  /// Entri riwayat baru (dengan posisi putar). Menggantikan daftar ID
  /// lama untuk tampilan; `history` lama tetap dipertahankan di bawah
  /// untuk kompatibilitas.
  List<HistoryEntry> get historyEntries =>
      decodeJsonList<HistoryEntry>(
        _prefs.getString('history_entries'),
        HistoryEntry.fromJson,
      );

  Future<void> saveHistoryEntry(HistoryEntry entry) async {
    final list =
        historyEntries.where((e) => e.key != entry.key).toList();
    list.insert(0, entry);
    await _prefs.setString(
      'history_entries',
      encodeJsonList(
        list.take(40).map((e) => e.toJson()).toList(),
      ),
    );
    notifyListeners();
  }

  Future<void> removeHistoryEntry(String key) async {
    final list = historyEntries.where((e) => e.key != key).toList();
    await _prefs.setString(
      'history_entries',
      encodeJsonList(list.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<void> clearHistoryEntries() async {
    await _prefs.remove('history_entries');
    notifyListeners();
  }

  // ---- Playlist ----------------------------------------------------------
  List<Playlist> get playlists =>
      decodeJsonList<Playlist>(_prefs.getString('playlists'), Playlist.fromJson);

  Future<void> _savePlaylists(List<Playlist> list) async {
    await _prefs.setString(
      'playlists',
      encodeJsonList(list.map((p) => p.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<Playlist> createPlaylist(String name) async {
    final list = playlists;
    final pl = Playlist(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name.trim().isEmpty ? 'Playlist' : name.trim(),
    );
    list.add(pl);
    await _savePlaylists(list);
    return pl;
  }

  Future<void> renamePlaylist(String id, String name) async {
    final list = playlists
        .map((p) => p.id == id ? p.copyWith(name: name.trim()) : p)
        .toList();
    await _savePlaylists(list);
  }

  Future<void> deletePlaylist(String id) async {
    final list = playlists.where((p) => p.id != id).toList();
    await _savePlaylists(list);
  }

  /// Tambah track ke playlist. Return false kalau sudah ada.
  Future<bool> addTrackToPlaylist(String playlistId, PlaylistTrack t) async {
    final list = playlists;
    var added = false;
    final next = list.map((p) {
      if (p.id != playlistId) return p;
      if (p.tracks.any((e) => e.key == t.key)) return p;
      added = true;
      return p.copyWith(tracks: [...p.tracks, t]);
    }).toList();
    if (added) await _savePlaylists(next);
    return added;
  }

  Future<void> removeTrackFromPlaylist(
    String playlistId,
    String trackKey,
  ) async {
    final list = playlists.map((p) {
      if (p.id != playlistId) return p;
      return p.copyWith(
        tracks: p.tracks.where((t) => t.key != trackKey).toList(),
      );
    }).toList();
    await _savePlaylists(list);
  }

  // ---- Catatan unduhan ---------------------------------------------------
  List<DownloadRecord> get downloadRecords => decodeJsonList<DownloadRecord>(
        _prefs.getString('download_records'),
        DownloadRecord.fromJson,
      );

  Future<void> recordDownload(DownloadRecord rec) async {
    final list = downloadRecords
        .where((r) => r.fileName != rec.fileName)
        .toList();
    list.insert(0, rec);
    await _prefs.setString(
      'download_records',
      encodeJsonList(list.map((r) => r.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<void> removeDownloadRecord(String fileName) async {
    final list =
        downloadRecords.where((r) => r.fileName != fileName).toList();
    await _prefs.setString(
      'download_records',
      encodeJsonList(list.map((r) => r.toJson()).toList()),
    );
    notifyListeners();
  }

  // ---- Backup (format web: {app:"suara-asmr", version:1}) --------------
  /// Bangun JSON backup. Token akun TIDAK ikut diekspor (seperti web).
  Map<String, dynamic> exportBackup() => {
        'app': 'suara-asmr',
        'version': 1,
        'exportedAt': DateTime.now().toIso8601String(),
        'favorites': favoriteWorks.map((w) => w.toJson()).toList(),
        'favoriteIds': favorites.toList(),
        'playlists': playlists.map((p) => p.toJson()).toList(),
        'history': historyEntries.map((e) => e.toJson()).toList(),
        'downloadRecords':
            downloadRecords.map((r) => r.toJson()).toList(),
        'settings': {
          'apiHost': apiHost,
          'apiHostAuto': apiHostAuto,
          'proxyUrl': proxyUrl,
          'workingHost': workingHost,
          'geminiKey': geminiKey,
          'translationMode': translationMode,
          'translateEnabled': translateEnabled,
          'translateTrackTitles': translateTrackTitles,
          'onlySubtitle': onlySubtitle,
          'subtitleScale': subtitleScale,
          'subtitleOffsetMs': subtitleOffsetMs,
          'subtitleMode': subtitleMode,
          'subtitleDual': subtitleDual,
          'themeMode': themeMode,
          'streamingQuality': streamingQuality,
          'blockedTagIds': blockedTagIds.toList(),
        },
      };

  /// Pulihkan dari JSON backup. Mengembalikan ringkasan jumlah yang
  /// dipulihkan. Throw FormatException kalau formatnya bukan backup
  /// Suara ASMR.
  Future<Map<String, int>> importBackup(String raw) async {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        decoded['app'] != 'suara-asmr') {
      throw const FormatException('Bukan file backup Suara ASMR.');
    }
    var favCount = 0;
    var plCount = 0;
    var histCount = 0;
    final favWorks = (decoded['favorites'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map((e) {
              try {
                return Work.fromJson(e);
              } catch (_) {
                return null;
              }
            })
            .whereType<Work>()
            .toList() ??
        [];
    if (favWorks.isNotEmpty) {
      await _prefs.setString(
        'favorite_works',
        encodeJsonList(favWorks.map((w) => w.toJson()).toList()),
      );
      final ids = (decoded['favoriteIds'] as List?)
              ?.map((e) => int.tryParse('$e'))
              .whereType<int>()
              .toSet() ??
          favWorks.map((w) => w.id).toSet();
      await _prefs.setStringList(
        'favorites',
        ids.map((e) => '$e').toList(),
      );
      favCount = ids.length;
    }
    final pls = (decoded['playlists'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map((e) {
              try {
                return Playlist.fromJson(e);
              } catch (_) {
                return null;
              }
            })
            .whereType<Playlist>()
            .toList() ??
        [];
    if (pls.isNotEmpty) {
      await _prefs.setString(
        'playlists',
        encodeJsonList(pls.map((p) => p.toJson()).toList()),
      );
      plCount = pls.length;
    }
    final hist = (decoded['history'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map((e) {
              try {
                return HistoryEntry.fromJson(e);
              } catch (_) {
                return null;
              }
            })
            .whereType<HistoryEntry>()
            .toList() ??
        [];
    if (hist.isNotEmpty) {
      await _prefs.setString(
        'history_entries',
        encodeJsonList(hist.take(40).map((e) => e.toJson()).toList()),
      );
      histCount = hist.length;
    }
    final settings = decoded['settings'];
    if (settings is Map<String, dynamic>) {
      final s = settings;
      if (s['proxyUrl'] is String) {
        // Hanya pulihkan URL proxy yang valid (https, tanpa path).
        final valid = AsmrApi.validateProxyUrl(s['proxyUrl'] as String);
        if (valid != null) {
          await _prefs.setString('proxy_url', valid);
        }
      }
      if (s['workingHost'] is String) {
        await _prefs.setString('working_host', s['workingHost'] as String);
      }
      if (s['geminiKey'] is String) {
        await _prefs.setString('gemini_key', s['geminiKey'] as String);
      }
      if (s['translationMode'] is String) {
        await _prefs.setString(
          'translation_mode',
          s['translationMode'] as String,
        );
      }
      if (s['subtitleScale'] is num) {
        await _prefs.setDouble(
          'subtitle_scale',
          (s['subtitleScale'] as num).toDouble(),
        );
      }
      if (s['subtitleOffsetMs'] is num) {
        await _prefs.setInt(
          'subtitle_offset_ms',
          (s['subtitleOffsetMs'] as num).toInt(),
        );
      }
      if (s['subtitleMode'] is String) {
        await _prefs.setString('subtitle_mode', s['subtitleMode'] as String);
      }
      if (s['themeMode'] is String) {
        await _prefs.setString('theme_mode', s['themeMode'] as String);
      }
      if (s['streamingQuality'] is String) {
        await _prefs.setString(
          'streamingQuality',
          s['streamingQuality'] as String,
        );
      }
      if (s['blockedTagIds'] is List) {
        final ids = (s['blockedTagIds'] as List)
            .map((e) => int.tryParse('$e'))
            .whereType<int>()
            .toSet();
        await _prefs.setStringList(
          'blocked_tag_ids',
          ids.map((e) => '$e').toList(),
        );
      }
      if (s['subtitleDual'] is bool) {
        await _prefs.setBool('subtitle_dual', s['subtitleDual'] as bool);
      }
      if (s['onlySubtitle'] is bool) {
        await _prefs.setBool('only_subtitle', s['onlySubtitle'] as bool);
      }
      if (s['translateTrackTitles'] is bool) {
        await _prefs.setBool(
          'translate_track_titles',
          s['translateTrackTitles'] as bool,
        );
      }
    }
    notifyListeners();
    return {
      'favorites': favCount,
      'playlists': plCount,
      'history': histCount,
    };
  }

  // ---- Riwayat (maks 100, terbaru dulu) ---------------------------------
  List<int> get history {
    final raw = _prefs.getStringList('history') ?? const [];
    return raw.map((e) => int.tryParse(e)).whereType<int>().toList();
  }

  Future<void> addHistory(int workId) async {
    final list = history.where((e) => e != workId).toList();
    list.insert(0, workId);
    await _prefs.setStringList(
      'history',
      list.take(100).map((e) => '$e').toList(),
    );
  }

  // ---- Cache katalog (offline-first) --------------------------------------
  /// Katalog terakhir yang berhasil dimuat dari server. Ditampilkan saat
  /// aplikasi dibuka tanpa internet — Beranda tidak pernah kosong hanya
  /// karena login/katalog gagal. Entri rusak dilewati, bukan crash.
  List<Work> get cachedWorks {
    final raw = _prefs.getString('cached_works');
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map((e) {
            try {
              return Work.fromJson(e);
            } catch (_) {
              return null;
            }
          })
          .whereType<Work>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  int get cachedWorksTotal => _prefs.getInt('cached_works_total') ?? 0;

  DateTime? get cachedWorksSavedAt {
    final ms = _prefs.getInt('cached_works_saved_at');
    if (ms == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> saveCachedWorks(List<Work> works, int totalCount) async {
    await _prefs.setString(
      'cached_works',
      jsonEncode(works.map((w) => w.toJson()).toList()),
    );
    await _prefs.setInt('cached_works_total', totalCount);
    await _prefs.setInt(
      'cached_works_saved_at',
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<void> clearCachedWorks() async {
    await _prefs.remove('cached_works');
    await _prefs.remove('cached_works_total');
    await _prefs.remove('cached_works_saved_at');
  }

  // ---- Cache terjemahan --------------------------------------------------
  TranslationCache get translationCache {
    final raw = _prefs.getString('translation_cache');
    if (raw == null || raw.isEmpty) return TranslationCache();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return TranslationCache.fromJson(decoded);
      }
    } catch (_) {}
    return TranslationCache();
  }

  Future<void> saveTranslationCache(TranslationCache cache) async {
    await _prefs.setString('translation_cache', jsonEncode(cache.toJson()));
  }

  Future<void> clearTranslationCache() async {
    await _prefs.remove('translation_cache');
  }
}
