import 'package:flutter/foundation.dart';

import 'api/asmr_api.dart';
import 'player/player_service.dart';
import 'services/app_store.dart';
import 'services/download_service.dart';
import 'subtitle/bergamot_translator.dart';
import 'subtitle/model_download_service.dart';
import 'subtitle/offline_translator.dart';
import 'subtitle/translator.dart';

/// Dependensi aplikasi (satu instance selama app hidup).
/// Dibuat di main() setelah SharedPreferences siap.
class AppDeps {
  AppDeps({
    required this.api,
    required this.store,
    required this.player,
    required this.downloads,
    required this.translator,
    required this.offlineTranslator,
    required this.modelDownloadService,
    required this.bergamotTranslator,
  });

  final AsmrApi api;
  final AppStore store;
  final PlayerService player;
  final DownloadService downloads;
  final GeminiTranslator translator;
  final OfflineTranslator offlineTranslator;

  /// Service unduhan model offline (background, v0.8.0).
  final ModelDownloadService modelDownloadService;

  /// Penerjemah cadangan model manual Bergamot (v0.8.0).
  final BergamotTranslator bergamotTranslator;

  /// Baris subtitle yang sedang aktif (untuk baris kedua mini player).
  /// Diperbarui PlayerPage lewat post-frame callback.
  final ValueNotifier<String?> activeSubtitleLine = ValueNotifier(null);

  /// Permintaan pencarian katalog dari luar tab Katalog (misalnya dari
  /// drawer Circles/Tags/VAs atau dari pill tag/VA di detail). CatalogTab
  /// mendengarkan notifier ini; nilai null = tidak ada permintaan.
  /// Di-set lalu dibaca sekali oleh CatalogTab (yang mengosongkannya).
  final ValueNotifier<String?> catalogSearchRequest = ValueNotifier(null);

  void requestCatalogSearch(String query) {
    catalogSearchRequest.value = query;
  }

  /// Permintaan pencarian berdasarkan ID tag / VA / circle (v0.7.0).
  /// Dipakai saat pengguna mengetuk pill tag/VA/circle: pencarian
  /// memakai endpoint ID (`/api/tags/:id/works` dst) yang TERVERIFIKASI
  /// mengembalikan hasil — berbeda dengan pencarian nama `$tag:xxx`
  /// yang mengembalikan 0 hasil di API ini.
  final ValueNotifier<CatalogRefRequest?> catalogRefRequest =
      ValueNotifier(null);

  void requestCatalogByTag(int id, String name) {
    catalogRefRequest.value =
        CatalogRefRequest(kind: 'tag', id: '$id', name: name);
  }

  void requestCatalogByVa(String id, String name) {
    catalogRefRequest.value =
        CatalogRefRequest(kind: 'va', id: id, name: name);
  }

  void requestCatalogByCircle(int id, String name) {
    catalogRefRequest.value =
        CatalogRefRequest(kind: 'circle', id: '$id', name: name);
  }

  /// Kandidat URL streaming untuk satu track, berurutan dari yang
  /// paling mungkin berhasil (v0.7.0).
  ///
  /// 1. `mediaStreamUrl` dari node track (URL CDN langsung, tanpa
  ///    token — TERVERIFIKASI LIVE 2026-12-07: HTTP 200 audio/mpeg,
  ///    mendukung Range 206 untuk track RJ01707990).
  /// 2. URL stream API `api.streamUrl(hash)` (butuh token guest;
  ///    server menjawab 302 ke CDN dengan `?verify=...`).
  /// Dipakai PlayerService supaya gagal di satu kandidat tidak langsung
  /// mematikan pemutaran.
  List<String> streamCandidates(String? mediaStreamUrl, String hash) {
    final out = <String>[];
    if (mediaStreamUrl != null && mediaStreamUrl.isNotEmpty) {
      out.add(mediaStreamUrl);
    }
    final apiUrl = api.streamUrl(hash);
    if (!out.contains(apiUrl)) out.add(apiUrl);
    return out;
  }

  /// Terjemahkan judul-judul track ke Bahasa Indonesia (v0.7.0).
  ///
  /// Memakai mesin yang sama dengan subtitle: Gemini kalau ada kunci,
  /// kalau tidak ML Kit offline kalau modelnya siap. Judul yang sama
  /// hanya diterjemahkan sekali (cache per teks di
  /// [AppStore.translationCache]). Mengembalikan peta judul asli ->
  /// terjemahan; judul yang gagal diterjemahkan tidak ada di peta
  /// (pemanggil menampilkan judul asli).
  ///
  /// v0.9.0: jalur offline memakai fallback Cina — judul track
  /// kebanyakan berbahasa Cina (mis. 视频1 相爱.mp3) dan jalur Jepang
  /// mengembalikannya apa adanya; judul yang tidak berubah oleh
  /// jalur Jepang dicoba lagi lewat jalur Cina→Indonesia (model Cina
  /// ML Kit kalau siap, kalau tidak Bergamot zh-en→en-id).
  Future<Map<String, String>> translateTrackTitles(
    List<String> titles,
  ) async {
    final unique = titles
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList();
    if (unique.isEmpty) return {};
    final geminiKey = store.geminiKey;
    final mode = parseTranslationMode(store.translationMode);
    final useOffline = useOfflineTranslator(
      mode: mode,
      hasGeminiKey: geminiKey.isNotEmpty,
    );
    final cache = store.translationCache;
    final result = <String, String>{};
    final todo = <String>[];
    for (final t in unique) {
      final cached = cache.get(t, '');
      if (cached != null && cached.isNotEmpty && cached != t) {
        result[t] = cached;
      } else {
        todo.add(t);
      }
    }
    if (todo.isEmpty) return result;
    List<String>? translated;
    try {
      if (useOffline) {
        translated = await offlineTranslator.translateBatch(
          todo,
          tryChineseFallback: true,
        );
      } else {
        translated = await translator.translateBatch(todo, geminiKey);
      }
    } catch (_) {
      translated = null;
    }
    if (translated == null) return result;
    for (var i = 0; i < todo.length && i < translated.length; i++) {
      final t = translated[i].trim();
      if (t.isNotEmpty && t != todo[i]) {
        result[todo[i]] = t;
        cache.put(todo[i], '', t);
      }
    }
    await store.saveTranslationCache(cache);
    return result;
  }

  String streamUrlFor(String? mediaStreamUrl, String hash) {
    if (mediaStreamUrl != null && mediaStreamUrl.isNotEmpty) {
      return mediaStreamUrl;
    }
    return api.streamUrl(hash);
  }

  /// Putar antrean dengan SEMUA jalur perbaikan pemutaran v0.7.0:
  /// kandidat stream (CDN langsung lalu URL API), login ulang saat
  /// token basi, dan unduh-dulu-lalu-putar kalau streaming gagal.
  /// Semua pemanggil (detail, playlist, riwayat, unduhan) memakai ini
  /// supaya tidak ada jalur pemutaran lama yang tertinggal.
  Future<void> playItems(
    List<QueueItem> items,
    int index, {
    Map<String, String> localPaths = const {},
  }) async {
    await player.playQueue(
      items,
      index,
      streamCandidatesFor: (item) =>
          streamCandidates(item.track.mediaStreamUrl, item.track.hash),
      localPathFor: (item) => localPaths[item.track.hash],
      downloadLocalFor: (item) => _downloadLocal(item),
      ensureLoggedIn: () => api.ensureLoggedIn(),
    );
  }

  /// Track berikutnya / sebelumnya dengan callback yang sama.
  Future<void> playNext() async {
    await player.next(
      streamCandidatesFor: (item) =>
          streamCandidates(item.track.mediaStreamUrl, item.track.hash),
      downloadLocalFor: (item) => _downloadLocal(item),
      ensureLoggedIn: () => api.ensureLoggedIn(),
    );
  }

  Future<void> playPrevious() async {
    await player.previous(
      streamCandidatesFor: (item) =>
          streamCandidates(item.track.mediaStreamUrl, item.track.hash),
      downloadLocalFor: (item) => _downloadLocal(item),
      ensureLoggedIn: () => api.ensureLoggedIn(),
    );
  }

  /// Unduh track (atau pakai file yang sudah ada) untuk fallback
  /// "unduh-dulu-lalu-putar". Mengembalikan path lokal atau null.
  Future<String?> _downloadLocal(QueueItem item) async {
    try {
      if (await downloads.isDownloaded(item.work, item.track)) {
        return (await downloads.localFile(item.work, item.track)).path;
      }
      final file = await downloads.downloadTrack(item.work, item.track);
      return file.path;
    } catch (_) {
      return null;
    }
  }
}

/// Satu permintaan pencarian katalog berdasarkan ID tag / VA / circle.
class CatalogRefRequest {
  const CatalogRefRequest({
    required this.kind,
    required this.id,
    required this.name,
  });

  /// 'tag' | 'va' | 'circle'.
  final String kind;

  /// ID tag (angka), VA (UUID), atau circle (angka) — sebagai string.
  final String id;

  /// Nama untuk ditampilkan ("Hasil untuk tag ...").
  final String name;
}
