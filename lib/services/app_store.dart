import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../api/asmr_api.dart';
import '../models/work.dart';
import '../subtitle/translator.dart';

/// Penyimpanan lokal: pengaturan, favorit, riwayat, cache terjemahan.
/// Semua tersimpan di HP, tidak dikirim ke mana pun.
class AppStore {
  AppStore._(this._prefs);
  final SharedPreferences _prefs;

  static Future<AppStore> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppStore._(prefs);
  }

  // ---- Pengaturan -------------------------------------------------------
  String get apiHost =>
      _prefs.getString('api_host') ?? AsmrApi.defaultHosts.first;
  Future<void> setApiHost(String v) => _prefs.setString('api_host', v);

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

  bool get onlySubtitle => _prefs.getBool('only_subtitle') ?? false;
  Future<void> setOnlySubtitle(bool v) => _prefs.setBool('only_subtitle', v);

  double get subtitleSize => _prefs.getDouble('subtitle_size') ?? 18;
  Future<void> setSubtitleSize(double v) =>
      _prefs.setDouble('subtitle_size', v);

  int get subtitleOffsetMs => _prefs.getInt('subtitle_offset_ms') ?? 0;
  Future<void> setSubtitleOffsetMs(int v) =>
      _prefs.setInt('subtitle_offset_ms', v);

  bool get dynamicColor => _prefs.getBool('dynamic_color') ?? true;
  Future<void> setDynamicColor(bool v) =>
      _prefs.setBool('dynamic_color', v);

  String get themeMode => _prefs.getString('theme_mode') ?? 'system';
  Future<void> setThemeMode(String v) => _prefs.setString('theme_mode', v);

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
  }

  bool isFavorite(int workId) => favorites.contains(workId);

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
