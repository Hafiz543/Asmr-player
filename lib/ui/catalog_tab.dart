// Tab Katalog ala asmr.one asli ("ASMR Online", Kikoeru):
// - "Popular works >": baris horizontal 6 kartu (tanpa bintang/harga).
// - "All works(62978)": sort dropdown (13 opsi situs), pemilih tampilan
//   grid/list/compact, "20 / page", paginasi bernomor + Next Page.
// - Search bar + "Advanced search", toggle "Bersubtitle saja".
// - Offline-first v0.3/v0.5 dipertahankan: katalog tersimpan tampil
//   dulu, shell terang + skeleton + kartu error + "Coba lagi" kalau
//   tanpa internet/VPN — tidak pernah layar hitam/blank.
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/work.dart';
import 'detail_page.dart';
import 'format.dart';
import 'lang.dart';
import 'sort_options.dart';
import 'theme.dart';
import 'widgets.dart';

class CatalogTab extends StatefulWidget {
  const CatalogTab({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<CatalogTab> createState() => _CatalogTabState();
}

class _CatalogTabState extends State<CatalogTab> {
  final List<Work> _works = [];
  List<Work> _popular = [];
  int _page = 1;
  int _total = 0;
  bool _loading = false;
  String? _error;
  bool _isOffline = false;
  bool _showingCached = false;
  CatalogSort _sort = CatalogSort.newest;
  final _searchController = TextEditingController();
  bool _searching = false;
  bool _onlySubtitle = false;

  /// Pencarian berdasarkan ID tag/VA/circle yang sedang aktif (v0.7.0).
  /// Kalau tidak null, `_fetchPage` memakai endpoint ID, bukan search
  /// kata kunci — dan teks "Hasil untuk ..." menampilkan namanya.
  CatalogRefRequest? _activeRef;

  AppDeps get deps => widget.deps;
  String get _lang => deps.store.uiLang;
  String _t(String key) => tr(_lang, key);
  int get _totalPages => totalPagesFor(_total, 20);

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      if (mounted) setState(() {});
    });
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
    _loadPage(1);
    _loadPopular();
  }

  @override
  void dispose() {
    deps.catalogSearchRequest.removeListener(_onExternalSearch);
    deps.catalogRefRequest.removeListener(_onExternalRefSearch);
    _searchController.dispose();
    super.dispose();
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
    _loadPage(1);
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
    _loadPage(1);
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
      setState(() => _popular = page.works.take(12).toList());
    } catch (_) {
      // Popular gagal dimuat: sembunyikan seksi, bukan error.
    }
  }

  Future<void> _loadPage(int page) async {
    setState(() {
      _loading = true;
      _error = null;
      _page = page;
    });
    try {
      var result = await _fetchPage(page);
      if (!mounted) return;
      // Urutan client-side / filter SFW (tidak didukung parameter API).
      final apiOrder = apiOrderFor(_sort);
      if (apiOrder == null && !_searching) {
        result = WorksPage(
          works: clientSort(result.works, _sort),
          totalCount: result.totalCount,
        );
      }
      if (page == 1 && !_searching && _sort == CatalogSort.newest) {
        await deps.store.saveCachedWorks(result.works, result.totalCount);
      }
      setState(() {
        _works
          ..clear()
          ..addAll(result.works);
        _total = result.totalCount;
        _loading = false;
        _isOffline = false;
        _showingCached = false;
      });
      // Preload cover baris pertama di latar belakang (v0.7.0) supaya
      // grid tidak menunggu unduhan cover satu per satu saat di-scroll.
      if (mounted) {
        unawaited(
          precacheCovers(
            context,
            result.works
                .take(8)
                .map((w) => deps.api.coverUrl(w.idPadded))
                .toList(),
          ),
        );
      }
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _isOffline = e.type == DioExceptionType.connectionError ||
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.receiveTimeout;
        _error = _friendlyError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _isOffline = false;
        _error = 'Gagal memuat: $e';
      });
    }
  }

  Future<WorksPage> _fetchPage(int page) {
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
    _loadPage(1);
  }

  void _doSearch(String q) {
    setState(() {
      _searching = q.trim().isNotEmpty;
      _activeRef = null;
    });
    _loadPage(1);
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
          onRefresh: () => _loadPage(1),
          color: WebColors.accent,
          backgroundColor: WebColors.surface,
          child: ListView(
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
              _buildAllWorksHeader(),
              const SizedBox(height: 12),
              if (_loading && _works.isEmpty) _buildLoading(),
              if (_error != null && _works.isEmpty) _buildErrorCard(),
              if (!_loading && _error == null && _works.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 32),
                  child: Text(
                    _searching
                        ? '${_t('noResults')} "${_searchController.text.trim()}".'
                        : _t('catalogEmpty'),
                    textAlign: TextAlign.center,
                    style: bodyStyle(size: 14, color: WebColors.dim),
                  ),
                ),
              if (_works.isNotEmpty) ...[
                if (_error != null) _buildOfflineBanner(),
                _buildWorksList(view),
                const SizedBox(height: 16),
                _buildPagination(),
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
  Widget _buildControlsRow() {
    return Row(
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
            _loadPage(1);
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
        const Spacer(),
        _viewToggle(Icons.grid_view, 'grid'),
        _viewToggle(Icons.view_list, 'list'),
        _viewToggle(Icons.density_small, 'compact'),
      ],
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
        Row(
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
        const Spacer(),
        Text(
          '20 ${_t('perPage')}',
          style: bodyStyle(size: 12, color: WebColors.dim),
        ),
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
          pinkButton(_t('retry'), () => _loadPage(1)),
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
          pinkButton(_t('retry'), () => _loadPage(1)),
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

  /// Paginasi bernomor ala asmr.one: "1 2 … 3149" + Next Page.
  Widget _buildPagination() {
    final pages = pageNumbers(_page, _totalPages);
    return Column(
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final p in pages)
              if (p == null)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                  child: Text('…', style: TextStyle(color: WebColors.dim)),
                )
              else
                _pageButton(
                  '$p',
                  p == _page,
                  () => _loadPage(p),
                ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_page > 1)
              OutlinedButton(
                onPressed: () => _loadPage(_page - 1),
                child: const Text('‹ Sebelumnya'),
              ),
            if (_page > 1) const SizedBox(width: 8),
            FilledButton(
              style: pinkPillStyle(),
              onPressed: _page < _totalPages ? () => _loadPage(_page + 1) : null,
              child: Text(_t('nextPage')),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Halaman $_page dari ${totalPagesFor(_total, 20)}',
          style: bodyStyle(size: 12, color: WebColors.dim),
        ),
      ],
    );
  }

  Widget _pageButton(String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active ? WebColors.accent : WebColors.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? WebColors.accent : WebColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: active ? Colors.white : WebColors.text,
          ),
        ),
      ),
    );
  }
}
