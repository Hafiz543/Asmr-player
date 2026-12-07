import 'package:flutter/foundation.dart';

import 'api/asmr_api.dart';
import 'models/work.dart';
import 'player/player_service.dart';
import 'services/app_store.dart';
import 'services/audio_cache.dart';
import 'services/download_service.dart';
import 'subtitle/bergamot_translator.dart';
import 'subtitle/model_download_service.dart';
import 'subtitle/offline_translator.dart';
import 'subtitle/romaji.dart';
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
    this.audioCache,
  });

  final AsmrApi api;
  final AppStore store;
  final PlayerService player;
  final DownloadService downloads;

  /// Cache audio otomatis (v0.9.3, item 18 — tahap integrasi). Null
  /// kalau pemanggil tidak menyediakannya (mis. test lama): pemutaran
  /// tetap jalan normal, hanya tanpa cache. Dipakai [playItems]
  /// sebagai `localPathFor` dan dipanggil lewat
  /// `PlayerService.onTrackStarted` dari main() setelah track mulai
  /// diputar.
  final AudioCache? audioCache;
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
  ///
  /// v0.9.3 (item 1) — perbaikan judul campuran:
  /// 1. Prefix `tr01_` dan ekstensi `.mp3` dibersihkan dulu, hanya
  ///    inti judul yang dikirim ke mesin terjemah, lalu ditempel lagi.
  /// 2. Deteksi bahasa per judul + bandingkan hasil Jepang vs Cina,
  ///    pakai yang paling sedikit sisa huruf CJK (di
  ///    [OfflineTranslator.translateBatch]).
  /// 3. Hasil yang masih mengandung >50% huruf CJK (diukur pada inti
  ///    judul, tanpa prefix/ekstensi) TIDAK diterima dan TIDAK
  ///    di-cache — begitu juga cache lama yang ternyata masih >50%
  ///    CJK (terjemahan setengah jadi dari v0.9.0): cache itu
  ///    diabaikan supaya judul diterjemahkan ulang.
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
      if (cached != null &&
          cached.isNotEmpty &&
          cached != t &&
          !OfflineTranslator.isMostlyCjk(cached)) {
        result[t] = cached;
      } else {
        todo.add(t);
      }
    }
    if (todo.isEmpty) return result;
    // Hanya inti judul yang diterjemahkan (prefix + ekstensi ditempel
    // lagi sesudahnya) — berlaku untuk jalur offline maupun Gemini.
    final parts = todo.map(OfflineTranslator.splitTitleParts).toList();
    final cores = parts.map((p) => p.core).toList();
    List<String>? translatedCores;
    try {
      if (useOffline) {
        translatedCores = await offlineTranslator.translateBatch(
          cores,
          tryChineseFallback: true,
        );
      } else {
        translatedCores = await translator.translateBatch(cores, geminiKey);
      }
    } catch (_) {
      translatedCores = null;
    }
    if (translatedCores == null) return result;
    var changedCache = false;
    for (var i = 0; i < todo.length && i < translatedCores.length; i++) {
      final core = translatedCores[i].trim();
      final t = parts[i].hasCore ? parts[i].reassemble(core) : todo[i];
      if (t.isNotEmpty && t != todo[i] && !OfflineTranslator.isMostlyCjk(t)) {
        result[todo[i]] = t;
        cache.put(todo[i], '', t);
        changedCache = true;
      }
    }
    if (changedCache) await store.saveTranslationCache(cache);
    return result;
  }

  /// Konteks cache terjemahan untuk romaji nama VA (v0.9.3, item 8):
  /// kunci cache = nama asli + konteks ini, supaya tidak bentrok
  /// dengan cache terjemahan judul (konteks '').
  static const String romajiCacheContext = 'romaji';

  /// Romanisasi nama-nama VA (v0.9.3, item 8):
  /// - Nama kana -> romaji otomatis (transliterasi, tanpa API).
  /// - Nama kanji -> Gemini (kunci di Pengaturan) + cache, sekali saja.
  /// - Tanpa kunci Gemini: nama kanji TIDAK masuk hasil — pemanggil
  ///   menampilkan kanji saja (tidak pernah mengarang bacaan).
  /// Mengembalikan peta nama asli -> romaji (hanya yang ketemu).
  Future<Map<String, String>> romanizeNames(List<String> names) async {
    final unique = names
        .map((n) => n.trim())
        .where((n) => n.isNotEmpty)
        .toSet()
        .toList();
    final result = <String, String>{};
    if (unique.isEmpty) return result;
    final cache = store.translationCache;
    final needGemini = <String>[];
    for (final name in unique) {
      final auto = autoRomaji(name);
      if (auto != null) {
        result[name] = auto;
        continue;
      }
      final cached = cache.get(name, romajiCacheContext);
      if (cached != null && cached.isNotEmpty && looksLikeRomaji(cached)) {
        result[name] = cached;
        continue;
      }
      needGemini.add(name);
    }
    final geminiKey = store.geminiKey;
    if (needGemini.isNotEmpty && geminiKey.isNotEmpty) {
      try {
        final out = await GeminiRomanizer().romanize(needGemini, geminiKey);
        var changed = false;
        for (final entry in out.entries) {
          if (looksLikeRomaji(entry.value)) {
            result[entry.key] = entry.value;
            cache.put(entry.key, romajiCacheContext, entry.value);
            changed = true;
          }
        }
        if (changed) await store.saveTranslationCache(cache);
      } catch (_) {
        // Gagal romanisasi: nama kanji tetap tampil kanji saja.
      }
    }
    return result;
  }

  /// Selesaikan nama tag -> [TagRef] lewat `GET /api/tags` (v0.9.3,
  /// item 6). Cocok dengan nama asli / Inggris / Jepang / Cina
  /// (tidak case-sensitive); kalau tidak ada yang cocok persis, cocok
  /// sebagian dipakai hanya kalau tepat satu kandidat. Null kalau
  /// tidak ketemu — pemanggil menampilkan "tag tidak ditemukan",
  /// bukan hasil acak. Error jaringan dibiarkan naik supaya pemanggil
  /// bisa menampilkan pesan yang berbeda dari "tidak ditemukan".
  Future<TagRef?> resolveTagByName(String name) async {
    final needle = name.trim().toLowerCase();
    if (needle.isEmpty) return null;
    final tags = await api.getTags();
    for (final tag in tags) {
      if (tag.name.trim().toLowerCase() == needle ||
          tag.nameEn?.trim().toLowerCase() == needle ||
          tag.nameJa?.trim().toLowerCase() == needle ||
          tag.nameZh?.trim().toLowerCase() == needle) {
        return tag;
      }
    }
    final partial = tags.where((tag) {
      final hay =
          '${tag.name} ${tag.nameEn ?? ''} ${tag.nameJa ?? ''} ${tag.nameZh ?? ''}'
              .toLowerCase();
      return hay.contains(needle);
    }).toList();
    if (partial.length == 1) return partial.first;
    return null;
  }

  /// Selesaikan nama VA -> [NamedRef] lewat `GET /api/vas` (v0.9.3,
  /// item 6 — tahap integrasi, pasangan [resolveTagByName] untuk
  /// dialog drawer VAs). Aturan cocok sama: persis dulu (tidak
  /// case-sensitive), lalu sebagian hanya kalau tepat satu kandidat.
  /// Null kalau tidak ketemu; error jaringan dibiarkan naik.
  Future<NamedRef?> resolveVaByName(String name) async {
    final needle = name.trim().toLowerCase();
    if (needle.isEmpty) return null;
    return _resolveRefByName(await api.getVas(), needle);
  }

  /// Selesaikan nama circle -> [NamedRef] lewat `GET /api/circles`
  /// (v0.9.3, item 6 — tahap integrasi, pasangan [resolveTagByName]
  /// untuk dialog drawer Circles). Aturan cocok sama seperti VA.
  Future<NamedRef?> resolveCircleByName(String name) async {
    final needle = name.trim().toLowerCase();
    if (needle.isEmpty) return null;
    return _resolveRefByName(await api.getCircles(), needle);
  }

  /// Cocok nama (sudah di-lowercase + trim) ke daftar ref: persis
  /// dulu, lalu sebagian hanya kalau tepat satu kandidat.
  static NamedRef? _resolveRefByName(
    List<NamedRef> refs,
    String needle,
  ) {
    for (final ref in refs) {
      if (ref.name.trim().toLowerCase() == needle) return ref;
    }
    final partial = refs
        .where((ref) => ref.name.toLowerCase().contains(needle))
        .toList();
    if (partial.length == 1) return partial.first;
    return null;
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
  ///
  /// v0.9.3 (item 18 — tahap integrasi): kalau [audioCache] tersedia,
  /// track yang sudah ter-cache dipakai sebagai `localPathFor`
  /// (didahulukan sebelum streaming, tanpa mengubah urutan jalur
  /// pemutar). Pengunduhan ke cache-nya sendiri dipicu dari
  /// `PlayerService.onTrackStarted` (disambung di main()) begitu
  /// track berhasil mulai diputar.
  Future<void> playItems(
    List<QueueItem> items,
    int index, {
    Map<String, String> localPaths = const {},
  }) async {
    final cache = audioCache;
    final effectiveLocalPaths = Map<String, String>.from(localPaths);
    if (cache != null) {
      for (final item in items) {
        if (effectiveLocalPaths.containsKey(item.track.hash)) continue;
        try {
          final cached = await cache.cachePathFor(item.work, item.track);
          if (cached != null) {
            effectiveLocalPaths[item.track.hash] = cached;
          }
        } catch (_) {
          // Cache tidak bisa dibaca — putar normal tanpa cache.
        }
      }
    }
    await player.playQueue(
      items,
      index,
      streamCandidatesFor: (item) =>
          streamCandidates(item.track.mediaStreamUrl, item.track.hash),
      localPathFor: (item) => effectiveLocalPaths[item.track.hash],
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
