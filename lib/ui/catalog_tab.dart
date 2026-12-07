// Tab Katalog ala asmr.one asli ("ASMR Online", Kikoeru):
// - "Popular works >": baris horizontal 6 kartu (tanpa bintang/harga);
//   headernya bisa diketuk -> halaman daftar populer penuh (item 9).
// - "All works(62978)": sort dropdown (13 opsi situs), pemilih tampilan
//   grid/list/compact, toggle "Bersubtitle saja".
// - Search bar + "Advanced search".
// - Infinite scroll (v0.9.3 item 17): paginasi bernomor "1 2 … 3149" +
//   Next Page DIHAPUS — halaman berikut dimuat otomatis saat scroll
//   mendekati bawah, 20 karya per batch, tidak pernah memuat semuanya.
// - "Pilihan cepat" (item 16): carousel rekomendasi dari tag/VA yang
//   paling sering muncul di favorit + riwayat (diacak); fallback ke
//   karya populer kalau favorit/riwayat kosong. "Dari komunitas" TIDAK
//   dibuat — tidak ada datanya.
// - Filter blacklist tag (item 21): karya yang tag-nya diblokir
//   dibuang di sisi klien (cocok tag.id), di katalog, Popular works,
//   dan Pilihan cepat. Satu batch mengambil halaman berikut sampai
//   terisi 20 (maks 5 halaman per batch).
// - Offline-first v0.3/v0.5 dipertahankan: katalog tersimpan tampil
//   dulu, shell terang + skeleton + kartu error + "Coba lagi" kalau
//   tanpa internet/VPN — tidak pernah layar hitam/blank.
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/work.dart';
import '../services/app_store.dart';
import 'detail_page.dart';
import 'format.dart';
import 'lang.dart';
import 'sort_options.dart';
import 'theme.dart';
import 'widgets.dart';

/// true kalau [work] punya tag yang ada di [blockedTagIds].
/// Cocokkan `tag.id` (angka), bukan nama — lebih andal (item 21).
bool isWorkBlocked(Work work, Set<int> blockedTagIds) {
  if (blockedTagIds.isEmpty) return false;
  return work.tags.any((t) {
    final id = int.tryParse(t.id);
    return id != null && blockedTagIds.contains(id);
  });
}

/// Baca `AppStore.blockedTagIds` (kontrak v0.9.3 item 21).
/// Getter ini sudah mendarat di AppStore (`Set<int>`, kunci prefs
/// `blocked_tag_ids`); kalau satu saat getter itu belum ada, filter
/// di bawah tidak aktif — tapi sekarang sudah ada, jadi akses langsung.
Set<int> blockedTagIdsOf(AppStore store) => store.blockedTagIds;

/// Tag/VA paling sering muncul di [works] (favorit + riwayat).
/// Urut: jumlah kemunculan desc, lalu ID asc (deterministik).
/// Dipakai "Pilihan cepat" (item 16).
({List<int> tagIds, List<String> vaIds}) topRefsFromWorks(
  List<Work> works, {
  int topTags = 3,
  int topVas = 2,
}) {
  final tagCounts = <int, int>{};
  final vaCounts = <String, int>{};
  for (final w in works) {
    for (final t in w.tags) {
      final id = int.tryParse(t.id);
      if (id != null && id > 0) tagCounts[id] = (tagCounts[id] ?? 0) + 1;
    }
    for (final v in w.vas) {
      if (v.id.isNotEmpty) vaCounts[v.id] = (vaCounts[v.id] ?? 0) + 1;
    }
  }

  List<K> top<K extends Comparable>(Map<K, int> counts, int n) {
    final entries = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        if (byCount != 0) return byCount;
        return a.key.compareTo(b.key);
      });
    return entries.take(n).map((e) => e.key).toList();
  }

  return (tagIds: top(tagCounts, topTags), vaIds: top(vaCounts, topVas));
}

/// Satu batch karya untuk infinite scroll.
class WorksBatch {
  const WorksBatch({
    required this.works,
    required this.totalCount,
    required this.nextPage,
    required this.hasMore,
  });

  /// Karya yang terkumpul di batch ini (sudah lolos filter [keep]).
  final List<Work> works;

  /// Total karya menurut server (belum disaring blacklist).
  final int totalCount;

  /// Halaman API berikutnya yang belum diambil.
  final int nextPage;

  /// Masih ada halaman API yang belum dicoba.
  final bool hasMore;
}

/// Ambil halaman API berurutan dari [startPage] sampai terkumpul
/// [target] karya (yang lolos [keep], kalau ada) atau halaman habis —
/// maks [maxPages] halaman per batch, supaya satu batch tidak request
/// tanpa henti kalau isinya banyak tersaring blacklist (item 21:
/// "muat halaman berikut sampai terisi").
Future<WorksBatch> fetchWorksBatch({
  required Future<WorksPage> Function(int page) fetchPage,
  required int startPage,
  int target = 20,
  int maxPages = 5,
  bool Function(Work work)? keep,
}) async {
  final works = <Work>[];
  var page = startPage;
  var total = 0;
  var hasMore = true;
  var tried = 0;
  while (works.length < target && hasMore && tried < maxPages) {
    final result = await fetchPage(page);
    tried++;
    total = result.totalCount;
    page++;
    hasMore = page <= totalPagesFor(total, 20);
    final kept =
        keep == null ? result.works : result.works.where(keep).toList();
    works.addAll(kept);
  }
  return WorksBatch(
    works: works,
    totalCount: total,
    nextPage: page,
    hasMore: hasMore,
  );
}

/// Rekomendasi "Pilihan cepat" (v0.9.3 item 16).
///
/// - Hitung tag/VA paling sering di [favoriteWorks] + [historyWorks]
///   (karya riwayat — pemanggil yang mengambil detailnya dulu, karena
///   HistoryEntry hanya menyimpan ID/judul).
/// - Ambil karya lewat [worksByTag]/[worksByVa] untuk tag/VA teratas,
///   buang yang diblokir / sudah favorit / sudah di riwayat, acak.
/// - Kalau tidak ada tag/VA (favorit + riwayat kosong), fallback ke
///   [popularFallback] (karya populer, diacak).
/// - "Dari komunitas" TIDAK dibuat: tidak ada datanya.
/// - Fungsi murni (tanpa dependensi AsmrApi langsung) supaya bisa
///   dites unit tanpa jaringan.
Future<List<Work>> loadQuickPicks({
  required Future<WorksPage> Function(int tagId) worksByTag,
  required Future<WorksPage> Function(String vaId) worksByVa,
  required List<Work> favoriteWorks,
  required List<Work> historyWorks,
  required Future<List<Work>> Function() popularFallback,
  required Set<int> blockedTagIds,
  int count = 12,
}) async {
  final seedWorks = [...favoriteWorks, ...historyWorks];
  final refs = topRefsFromWorks(seedWorks);
  final knownIds = {
    ...favoriteWorks.map((w) => w.id),
    ...historyWorks.map((w) => w.id),
  };
  final picked = <Work>[];
  final seen = <int>{...knownIds};

  void collect(List<Work> works) {
    for (final w in works) {
      if (picked.length >= count) break;
      if (seen.contains(w.id)) continue;
      if (isWorkBlocked(w, blockedTagIds)) continue;
      seen.add(w.id);
      picked.add(w);
    }
  }

  for (final tagId in refs.tagIds) {
    if (picked.length >= count) break;
    try {
      final page = await worksByTag(tagId);
      collect(page.works);
    } catch (_) {}
  }
  for (final vaId in refs.vaIds) {
    if (picked.length >= count) break;
    try {
      final page = await worksByVa(vaId);
      collect(page.works);
    } catch (_) {}
  }
  if (picked.isEmpty) {
    try {
      final pop = await popularFallback();
      final filtered = pop
          .where((w) => !seen.contains(w.id))
          .where((w) => !isWorkBlocked(w, blockedTagIds))
          .toList()
        ..shuffle();
      picked.addAll(filtered.take(count));
    } catch (_) {}
  } else {
    picked.shuffle();
  }
  return picked;
}

class CatalogTab extends StatefulWidget {
  const CatalogTab({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<CatalogTab> createState() => _CatalogTabState();
}

class _CatalogTabState extends State<CatalogTab> {
  final List<Work> _works = [];
  List<Work> _popular = [];

  /// "Pilihan cepat" (item 16).
  List<Work> _quickPicks = [];

  /// Generasi pemuatan: naik tiap [_reload] supaya batch yang
  /// kedaluwarsa (mis. load-more lama saat pengguna ganti pencarian)
  /// tidak menimpa daftar.
  int _loadGen = 0;

  /// Halaman API berikutnya yang belum diambil (infinite scroll).
  int _nextPage = 1;

  /// Masih ada halaman API yang belum dicoba.
  bool _hasMore = true;

  int _total = 0;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  bool _isOffline = false;
  bool _showingCached = false;
  CatalogSort _sort = CatalogSort.newest;
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  bool _searching = false;
  bool _onlySubtitle = false;

  /// Pencarian berdasarkan ID tag/VA/circle yang sedang aktif (v0.7.0).
  /// Kalau tidak null, `_fetchPage` memakai endpoint ID, bukan search
  /// kata kunci — dan teks "Hasil untuk ..." menampilkan namanya.
  CatalogRefRequest? _activeRef;

  AppDeps get deps => widget.deps;
  String get _lang => deps.store.uiLang;
  String _t(String key) => tr(_lang, key);

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      if (mounted) setState(() {});
    });
    _scrollController.addListener(_onScrollNearBottom);
    deps.catalogSearchRequest.addListener(_onExternalSearch);
    deps.catalogRefRequest.addListener(_onExternalRefSearch);
    _onlySubtitle = deps.store.onlySubtitle;
    final cached = deps.store.cachedWorks;
    if (cached.isNotEmpty) {
      _works.addAll(cached);
      _total = deps.store.cachedWorksTotal;
      _showingCached = true;
      _isOffline = true;
    }
    // v0.9.4 (Bug B): permintaan bisa sudah diset SEBELUM tab ini
    // mount (detail dibuka dari Favorit/Unduhan → HomePage baru
    // pindah ke tab Katalog). Cek sekali saat mount supaya tidak
    // terlewat — listener saja tidak cukup karena nilai sudah diset
    // sebelum listener terdaftar. _reload() sesudahnya tidak
    // apa-apa: kalau handler di atas sudah memuat, guard _loading
    // membuatnya langsung kembali.
    if (deps.catalogRefRequest.value != null) _onExternalRefSearch();
    if (deps.catalogSearchRequest.value != null) _onExternalSearch();
    _reload();
    _loadPopular();
    _loadQuickPicks();
  }

  @override
  void dispose() {
    deps.catalogSearchRequest.removeListener(_onExternalSearch);
    deps.catalogRefRequest.removeListener(_onExternalRefSearch);
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Infinite scroll (item 17): saat mendekati bawah, muat batch
  /// berikut dan TAMBAHKAN ke _works (bukan ganti).
  void _onScrollNearBottom() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 600) {
      _loadMore();
    }
  }

  void _onExternalSearch() {
    final q = deps.catalogSearchRequest.value;
    if (q == null || q.isEmpty) return;
    deps.catalogSearchRequest.value = null;
    _searchController.text = q;
    setState(() {
      _searching = true;
      _activeRef = null;
    });
    _reload();
  }

  /// Ketuk pill tag/VA/circle: cari lewat endpoint ID (v0.7.0).
  void _onExternalRefSearch() {
    final req = deps.catalogRefRequest.value;
    if (req == null) return;
    deps.catalogRefRequest.value = null;
    _searchController.text = req.name;
    setState(() {
      _searching = true;
      _activeRef = req;
    });
    _reload();
  }

  Future<void> _loadPopular() async {
    try {
      final page = await deps.api.getWorks(
        page: 1,
        pageSize: 20,
        order: 'dl_count',
        sort: 'desc',
      );
      if (!mounted) return;
      // Blacklist (item 21) berlaku juga untuk Popular works.
      final blocked = blockedTagIdsOf(deps.store);
      setState(
        () => _popular = page.works
            .where((w) => !isWorkBlocked(w, blocked))
            .take(12)
            .toList(),
      );
    } catch (_) {
      // Popular gagal dimuat: sembunyikan seksi, bukan error.
    }
  }

  /// "Pilihan cepat" (item 16): tag/VA paling sering di favorit +
  /// riwayat -> karya lewat worksByTag/worksByVa -> acak.
  /// Riwayat hanya menyimpan ID/judul, jadi detail 5 karya riwayat
  /// terbaru diambil dulu untuk mendapatkan tag/VA-nya (gagal = dilewati).
  Future<void> _loadQuickPicks() async {
    try {
      final historyWorks = <Work>[];
      final recentIds = deps.store.historyEntries
          .take(5)
          .map((e) => e.workId)
          .toList();
      for (final id in recentIds) {
        try {
          historyWorks.add(await deps.api.getWork(id));
        } catch (_) {}
      }
      final picks = await loadQuickPicks(
        worksByTag: (tagId) =>
            deps.api.worksByTag(tagId, page: 1, pageSize: 20),
        worksByVa: (vaId) => deps.api.worksByVa(vaId, page: 1, pageSize: 20),
        favoriteWorks: deps.store.favoriteWorks,
        historyWorks: historyWorks,
        popularFallback: () async {
          if (_popular.isNotEmpty) return _popular;
          final page = await deps.api.getWorks(
            page: 1,
            pageSize: 20,
            order: 'dl_count',
            sort: 'desc',
          );
          return page.works;
        },
        blockedTagIds: blockedTagIdsOf(deps.store),
      );
      if (!mounted) return;
      setState(() => _quickPicks = picks);
    } catch (_) {
      // Pilihan cepat gagal dimuat: sembunyikan seksi, bukan error.
    }
  }

  /// Muat ulang dari awal (ganti pencarian / urutan / filter):
  /// kosongkan daftar, lalu ambil batch pertama.
  Future<void> _reload() async {
    if (_loading) return;
    _loadGen++;
    final gen = _loadGen;
    setState(() {
      _loading = true;
      _error = null;
      _works.clear();
      _nextPage = 1;
      _hasMore = true;
    });
    await _loadBatch(first: true, gen: gen);
    if (mounted) setState(() => _loading = false);
  }

  /// Infinite scroll: ambil batch berikut dan tambahkan ke _works.
  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    await _loadBatch(first: false, gen: _loadGen);
    if (mounted) setState(() => _loadingMore = false);
  }

  Future<void> _loadBatch({required bool first, required int gen}) async {
    try {
      final batch = await fetchWorksBatch(
        fetchPage: _fetchPage,
        startPage: _nextPage,
      );
      if (!mounted || gen != _loadGen) return;
      // Urutan client-side / filter SFW (tidak didukung parameter API).
      var works = batch.works;
      final apiOrder = apiOrderFor(_sort);
      if (apiOrder == null && !_searching) {
        works = clientSort(works, _sort);
      }
      if (first && !_searching && _sort == CatalogSort.newest) {
        await deps.store.saveCachedWorks(works, batch.totalCount);
      }
      setState(() {
        _works.addAll(works);
        _total = batch.totalCount;
        _nextPage = batch.nextPage;
        _hasMore = batch.hasMore;
        _error = null;
        _isOffline = false;
        _showingCached = false;
      });
      // Preload cover baris pertama di latar belakang (v0.7.0) supaya
      // grid tidak menunggu unduhan cover satu per satu saat di-scroll.
      if (first && mounted) {
        unawaited(
          precacheCovers(
            context,
            works
                .take(8)
                .map((w) => deps.api.coverUrl(w.idPadded))
                .toList(),
          ),
        );
      }
    } on DioException catch (e) {
      if (!mounted || gen != _loadGen) return;
      setState(() {
        _isOffline = e.type == DioExceptionType.connectionError ||
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.receiveTimeout;
        _error = _friendlyError(e);
      });
    } catch (e) {
      if (!mounted || gen != _loadGen) return;
      setState(() {
        _isOffline = false;
        _error = 'Gagal memuat: $e';
      });
    }
  }

  /// Satu halaman API + filter blacklist sisi klien (item 21).
  /// Satu halaman yang tersaring sampai kosong BUKAN akhir data —
  /// [fetchWorksBatch] yang mengambil halaman berikut sampai terisi.
  Future<WorksPage> _fetchPage(int page) async {
    final result = await _fetchPageRaw(page);
    final blocked = blockedTagIdsOf(deps.store);
    if (blocked.isEmpty) return result;
    return WorksPage(
      works: result.works.where((w) => !isWorkBlocked(w, blocked)).toList(),
      totalCount: result.totalCount,
    );
  }

  Future<WorksPage> _fetchPageRaw(int page) {
    // Pencarian ID (ketuk pill tag/VA/circle): endpoint ID langsung.
    final ref = _activeRef;
    if (_searching && ref != null) {
      switch (ref.kind) {
        case 'tag':
          return deps.api.worksByTag(
            int.tryParse(ref.id) ?? 0,
            page: page,
            onlySubtitle: _onlySubtitle,
          );
        case 'va':
          return deps.api.worksByVa(
            ref.id,
            page: page,
            onlySubtitle: _onlySubtitle,
          );
        case 'circle':
          return deps.api.worksByCircle(
            int.tryParse(ref.id) ?? 0,
            page: page,
            onlySubtitle: _onlySubtitle,
          );
      }
    }
    final q = _searchController.text.trim();
    if (_searching && q.isNotEmpty) {
      return deps.api.search(q, page: page, onlySubtitle: _onlySubtitle);
    }
    final apiOrder = apiOrderFor(_sort);
    return deps.api.getWorks(
      page: page,
      order: apiOrder?.$1 ?? 'create_date',
      sort: apiOrder?.$2 ?? 'desc',
      onlySubtitle: _onlySubtitle,
    );
  }

  String _friendlyError(DioException e) {
    final code = e.response?.statusCode;
    if (code == 401) return 'Sesi guest habis. Coba lagi (login ulang otomatis).';
    if (code == 403) {
      return 'Diblokir server (403, mungkin Cloudflare / blokir region). '
          'Coba ganti host API di Pengaturan atau pakai VPN.';
    }
    if (e.type == DioExceptionType.connectionError) {
      return 'Tidak ada koneksi internet (atau server asmr.one tidak '
          'terjangkau tanpa VPN). Periksa jaringan / VPN, lalu coba lagi.';
    }
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      return 'Koneksi lambat / timeout. Guest asmr.one memang dibatasi kecepatannya. '
          'Coba lagi, atau nyalakan VPN.';
    }
    if (code != null) return 'Server mengembalikan $code. Coba lagi nanti.';
    return 'Tidak ada koneksi internet. Periksa jaringanmu, lalu coba lagi.';
  }

  void _applySort(CatalogSort sort) {
    setState(() {
      _sort = sort;
      _searching = false;
      _activeRef = null;
      _searchController.clear();
    });
    _reload();
  }

  void _doSearch(String q) {
    setState(() {
      _searching = q.trim().isNotEmpty;
      _activeRef = null;
    });
    _reload();
  }

  void _openDetail(Work work) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DetailPage(deps: deps, work: work)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = deps.store.catalogView;
    return AnimatedBuilder(
      animation: deps.store,
      builder: (context, _) {
        return RefreshIndicator(
          onRefresh: () => _reload(),
          color: WebColors.accent,
          backgroundColor: WebColors.surface,
          child: ListView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 160),
            children: [
              _buildSearchBar(),
              const SizedBox(height: 12),
              _buildControlsRow(),
              const SizedBox(height: 8),
              if (_searching && _searchController.text.trim().isNotEmpty)
                Text(
                  "${_t('resultsFor')} '${_searchController.text.trim()}'",
                  style: bodyStyle(size: 14, color: WebColors.dim),
                ),
              Text(
                _t('advancedSearchHint'),
                style: bodyStyle(size: 12, color: WebColors.dim),
              ),
              const SizedBox(height: 16),
              if (_popular.isNotEmpty && !_searching) ...[
                _buildPopularSection(),
                const SizedBox(height: 20),
              ],
              if (_quickPicks.isNotEmpty && !_searching) ...[
                _buildQuickPicksSection(),
                const SizedBox(height: 20),
              ],
              _buildAllWorksHeader(),
              const SizedBox(height: 12),
              if (_loading && _works.isEmpty) _buildLoading(),
              if (_error != null && _works.isEmpty) _buildErrorCard(),
              if (!_loading && _error == null && _works.isEmpty)
                _buildEmptyState(),
              if (_works.isNotEmpty) ...[
                if (_error != null) _buildOfflineBanner(),
                _buildWorksList(view),
                const SizedBox(height: 16),
                _buildLoadMoreIndicator(),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildSearchBar() {
    return Row(
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: WebColors.surface,
              border: Border.all(color: WebColors.border),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              children: [
                const Padding(
                  padding: EdgeInsets.only(left: 12),
                  child: Icon(Icons.search, size: 18, color: WebColors.dim),
                ),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    style: bodyStyle(size: 14),
                    decoration: InputDecoration(
                      hintText: _t('searchHint'),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onSubmitted: _doSearch,
                  ),
                ),
                if (_searchController.text.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    color: WebColors.dim,
                    onPressed: () {
                      _searchController.clear();
                      _doSearch('');
                    },
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          style: pinkPillStyle(),
          onPressed: () => _doSearch(_searchController.text),
          child: Text(_t('search')),
        ),
      ],
    );
  }

  /// Baris kontrol ala asmr.one: dropdown Sort + toggle subtitle +
  /// 3 tombol tampilan (grid / list / compact).
  ///
  /// v0.9.3 item 10: bisa di-scroll horizontal — di layar sempit
  /// total lebar melebihi layar dan tombol paling kanan dulu terpotong.
  /// (Spacer dihapus: tidak jalan di dalam scroll horizontal.)
  Widget _buildControlsRow() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: WebColors.surface,
              border: Border.all(color: WebColors.border),
              borderRadius: BorderRadius.circular(999),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<CatalogSort>(
                value: _sort,
                icon: const Icon(Icons.arrow_drop_down, size: 18),
                style: bodyStyle(size: 13, weight: FontWeight.w600),
                dropdownColor: WebColors.surface,
                items: CatalogSort.values.map((s) {
                  return DropdownMenuItem(
                    value: s,
                    child: Text(tr(_lang, sortLabelKey(s))),
                  );
                }).toList(),
                onChanged: (s) {
                  if (s != null) _applySort(s);
                },
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () async {
              final v = !_onlySubtitle;
              setState(() => _onlySubtitle = v);
              await deps.store.setOnlySubtitle(v);
              _reload();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _onlySubtitle ? WebColors.accent : WebColors.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: _onlySubtitle ? WebColors.accent : WebColors.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.closed_caption,
                    size: 15,
                    color: _onlySubtitle ? Colors.white : WebColors.dim,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _t('subtitleOnly'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _onlySubtitle ? Colors.white : WebColors.dim,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          _viewToggle(Icons.grid_view, 'grid'),
          _viewToggle(Icons.view_list, 'list'),
          _viewToggle(Icons.density_small, 'compact'),
        ],
      ),
    );
  }

  Widget _viewToggle(IconData icon, String view) {
    final active = deps.store.catalogView == view;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: InkWell(
        onTap: () => deps.store.setCatalogView(view),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: active ? WebColors.accent : WebColors.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active ? WebColors.accent : WebColors.border,
            ),
          ),
          child: Icon(
            icon,
            size: 18,
            color: active ? Colors.white : WebColors.dim,
          ),
        ),
      ),
    );
  }

  Widget _buildPopularSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // v0.9.3 item 9: header bisa diketuk -> daftar populer penuh.
        GestureDetector(
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => PopularWorksPage(deps: deps),
              ),
            );
          },
          child: Row(
            children: [
              Text(
                '${_t('popularWorks')} >',
                style: soraStyle(size: 18, weight: FontWeight.bold),
              ),
              const Spacer(),
              Text(
                '${_popular.length} karya',
                style: bodyStyle(size: 12, color: WebColors.dim),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 290,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _popular.length,
            separatorBuilder: (context, index) =>
                const SizedBox(width: 16),
            itemBuilder: (context, i) {
              final work = _popular[i];
              return PopularWorkCard(
                deps: deps,
                work: work,
                onTap: () => _openDetail(work),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Carousel "Pilihan cepat" (item 16): dari tag/VA yang paling
  /// sering muncul di favorit + riwayat, diacak.
  Widget _buildQuickPicksSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Pilihan cepat',
              style: soraStyle(size: 18, weight: FontWeight.bold),
            ),
            const Spacer(),
            Text(
              '${_quickPicks.length} karya',
              style: bodyStyle(size: 12, color: WebColors.dim),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 290,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _quickPicks.length,
            separatorBuilder: (context, index) =>
                const SizedBox(width: 16),
            itemBuilder: (context, i) {
              final work = _quickPicks[i];
              return PopularWorkCard(
                deps: deps,
                work: work,
                onTap: () => _openDetail(work),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAllWorksHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          _t('allWorks'),
          style: soraStyle(size: 18, weight: FontWeight.bold),
        ),
        if (_total > 0) ...[
          const SizedBox(width: 6),
          Text(
            '(${formatIdNumber(_total)})',
            style: bodyStyle(size: 14, color: WebColors.dim),
          ),
        ],
      ],
    );
  }

  Widget _buildLoading() {
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Column(
        children: [
          // Tiga titik biru ala asmr.one (spinner di Flutter).
          const CircularProgressIndicator(color: WebColors.accent),
          const SizedBox(height: 12),
          Text(
            _t('loadingCatalog'),
            style: const TextStyle(color: WebColors.dim, fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard() {
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Column(
        children: [
          const Icon(Icons.error_outline, size: 40, color: WebColors.accent),
          const SizedBox(height: 12),
          Text(
            _t('catalogFailed'),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: WebColors.text,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _error ?? '',
            textAlign: TextAlign.center,
            style: const TextStyle(color: WebColors.dim, fontSize: 14),
          ),
          const SizedBox(height: 16),
          pinkButton(_t('retry'), () => _reload()),
        ],
      ),
    );
  }

  /// Keadaan kosong — jujur soal blacklist (item 21): kalau semua
  /// karya tersaring, itu penyebabnya, bukan "tidak ada karya".
  /// Kalau masih ada halaman yang belum dicoba, beri tombol muat lagi.
  Widget _buildEmptyState() {
    final blocked = blockedTagIdsOf(deps.store);
    final text = _searching
        ? '${_t('noResults')} "${_searchController.text.trim()}".'
        : blocked.isNotEmpty
            ? 'Tidak ada karya yang tampil — mungkin semuanya tersaring '
                'oleh tag blacklist di Pengaturan.'
            : _t('catalogEmpty');
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Column(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: bodyStyle(size: 14, color: WebColors.dim),
          ),
          if (_hasMore && !_searching) ...[
            const SizedBox(height: 16),
            pinkButton('Muat lebih banyak', () => _loadMore()),
          ],
        ],
      ),
    );
  }

  Widget _buildOfflineBanner() {
    final savedAt = deps.store.cachedWorksSavedAt;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: WebColors.surface,
        border: Border.all(color: WebColors.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isOffline
                ? (_showingCached
                    ? '${_t('offlineMode')}'
                        '${savedAt != null ? ' (${formatCacheLabel(savedAt)})' : ''}'
                    : _t('offlineMode'))
                : _t('catalogFailed'),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 4),
          Text(
            _error ?? '',
            style: const TextStyle(color: WebColors.dim, fontSize: 12),
          ),
          const SizedBox(height: 8),
          pinkButton(_t('retry'), () => _reload()),
        ],
      ),
    );
  }

  Widget _buildWorksList(String view) {
    if (view == 'list') {
      return Column(
        children: _works.map((w) {
          return WorkListRow(
            deps: deps,
            work: w,
            onTap: () => _openDetail(w),
          );
        }).toList(),
      );
    }
    if (view == 'compact') {
      return Column(
        children: _works.map((w) {
          return WorkCompactRow(
            deps: deps,
            work: w,
            onTap: () => _openDetail(w),
          );
        }).toList(),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final cols = w >= 1200
            ? 6
            : w >= 900
                ? 4
                : w >= 600
                    ? 3
                    : 2;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 16,
            crossAxisSpacing: 16,
            // Kartu ala asmr.one: cover persegi + judul + circle +
            // bintang + harga + badge + tag + VA.
            childAspectRatio: 0.5,
          ),
          itemCount: _works.length,
          itemBuilder: (context, i) {
            final work = _works[i];
            final w2 = _onlySubtitle && !work.hasSubtitle
                ? Work(
                    id: work.id,
                    title: work.title,
                    circle: work.circle,
                    tags: work.tags,
                    vas: work.vas,
                    release: work.release,
                    price: work.price,
                    dlCount: work.dlCount,
                    rateAverage: work.rateAverage,
                    reviewCount: work.reviewCount,
                    nsfw: work.nsfw,
                    progress: work.progress,
                    hasSubtitle: true,
                    userRating: work.userRating,
                  )
                : work;
            return WorkCard(
              deps: deps,
              work: w2,
              onTap: () => _openDetail(w2),
            );
          },
        );
      },
    );
  }

  /// Indikator infinite scroll (item 17): spinner saat memuat batch
  /// berikut; kalau sudah habis, tulis berapa karya yang tampil.
  /// Header "20 / page", paginasi bernomor, dan tombol Next Page
  /// DIHAPUS.
  Widget _buildLoadMoreIndicator() {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: CircularProgressIndicator(color: WebColors.accent),
        ),
      );
    }
    if (!_hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(
          'Menampilkan ${formatIdNumber(_works.length)} karya',
          textAlign: TextAlign.center,
          style: bodyStyle(size: 12, color: WebColors.dim),
        ),
      );
    }
    return const SizedBox(height: 16);
  }
}

/// Halaman daftar populer penuh (v0.9.3 item 9).
///
/// Sama seperti seksi "Popular works" di katalog — `getWorks` urutan
/// `dl_count` desc — tapi dengan infinite scroll, bukan cuma 12.
/// Blacklist tag (item 21) berlaku juga di sini.
class PopularWorksPage extends StatefulWidget {
  const PopularWorksPage({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<PopularWorksPage> createState() => _PopularWorksPageState();
}

class _PopularWorksPageState extends State<PopularWorksPage> {
  final List<Work> _works = [];
  final _scrollController = ScrollController();
  int _nextPage = 1;
  bool _hasMore = true;
  int _total = 0;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;

  AppDeps get deps => widget.deps;
  String get _lang => deps.store.uiLang;
  String _t(String key) => tr(_lang, key);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScrollNearBottom);
    _loadBatch(first: true);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScrollNearBottom() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 600) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    await _loadBatch(first: false);
    if (mounted) setState(() => _loadingMore = false);
  }

  Future<void> _loadBatch({required bool first}) async {
    if (first) setState(() => _loading = true);
    try {
      final batch = await fetchWorksBatch(
        fetchPage: _fetchPopularPage,
        startPage: _nextPage,
      );
      if (!mounted) return;
      setState(() {
        _works.addAll(batch.works);
        _total = batch.totalCount;
        _nextPage = batch.nextPage;
        _hasMore = batch.hasMore;
        _error = null;
        _loading = false;
      });
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.response?.statusCode != null
            ? 'Server mengembalikan ${e.response?.statusCode}. Coba lagi nanti.'
            : 'Tidak ada koneksi internet. Periksa jaringanmu, lalu coba lagi.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Gagal memuat: $e';
      });
    }
  }

  Future<WorksPage> _fetchPopularPage(int page) async {
    final result = await deps.api.getWorks(
      page: page,
      pageSize: 20,
      order: 'dl_count',
      sort: 'desc',
    );
    final blocked = blockedTagIdsOf(deps.store);
    if (blocked.isEmpty) return result;
    return WorksPage(
      works: result.works.where((w) => !isWorkBlocked(w, blocked)).toList(),
      totalCount: result.totalCount,
    );
  }

  void _openDetail(Work work) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DetailPage(deps: deps, work: work)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WebColors.bg,
      appBar: AppBar(
        title: Text(_t('popularWorks')),
        backgroundColor: WebColors.surface,
        foregroundColor: WebColors.text,
      ),
      body: Column(
        children: [
          if (_loading && _works.isEmpty)
            const Expanded(
              child: Center(
                child: CircularProgressIndicator(color: WebColors.accent),
              ),
            )
          else if (_error != null && _works.isEmpty)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline,
                        size: 40,
                        color: WebColors.accent,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _error ?? '',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: WebColors.dim,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 16),
                      pinkButton(_t('retry'), () => _loadBatch(first: true)),
                    ],
                  ),
                ),
              ),
            )
          else if (_works.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  blockedTagIdsOf(deps.store).isNotEmpty
                      ? 'Tidak ada karya yang tampil — mungkin semuanya '
                          'tersaring oleh tag blacklist di Pengaturan.'
                      : _t('catalogEmpty'),
                  textAlign: TextAlign.center,
                  style: bodyStyle(size: 14, color: WebColors.dim),
                ),
              ),
            )
          else ...[
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final w = constraints.maxWidth;
                  final cols = w >= 1200
                      ? 6
                      : w >= 900
                          ? 4
                          : w >= 600
                              ? 3
                              : 2;
                  return GridView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    gridDelegate:
                        SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 16,
                      childAspectRatio: 0.5,
                    ),
                    itemCount: _works.length,
                    itemBuilder: (context, i) {
                      final work = _works[i];
                      return WorkCard(
                        deps: deps,
                        work: work,
                        onTap: () => _openDetail(work),
                      );
                    },
                  );
                },
              ),
            ),
            if (_loadingMore)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: CircularProgressIndicator(color: WebColors.accent),
              )
            else if (!_hasMore)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Menampilkan ${formatIdNumber(_works.length)} dari '
                  '${formatIdNumber(_total)} karya populer',
                  textAlign: TextAlign.center,
                  style: bodyStyle(size: 12, color: WebColors.dim),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
