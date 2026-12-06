// Tab Katalog ala web: search bar sticky, sort segmented, toggle
// "Bersubtitle saja", hitungan work, grid 2 kolom, tombol "Muat lagi".
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/work.dart';
import 'detail_page.dart';
import 'format.dart';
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
  int _page = 1;
  int _total = 0;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  bool _isOffline = false;
  bool _showingCached = false;
  String _order = 'create_date';
  final _searchController = TextEditingController();
  bool _searching = false;
  bool _onlySubtitle = false;

  AppDeps get deps => widget.deps;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      if (mounted) setState(() {});
    });
    _onlySubtitle = deps.store.onlySubtitle;
    final cached = deps.store.cachedWorks;
    if (cached.isNotEmpty) {
      _works.addAll(cached);
      _total = deps.store.cachedWorksTotal;
      _showingCached = true;
      _isOffline = true;
    }
    _load(reset: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
      });
    }
    try {
      final page = await _fetchPage(1);
      if (!mounted) return;
      if (reset && !_searching) {
        await deps.store.saveCachedWorks(page.works, page.totalCount);
      }
      setState(() {
        _works
          ..clear()
          ..addAll(page.works);
        _total = page.totalCount;
        _page = 1;
        _loading = false;
        _isOffline = false;
        _showingCached = false;
      });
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

  Future<void> _loadMore() async {
    if (_loadingMore || _works.length >= _total) return;
    setState(() => _loadingMore = true);
    try {
      final page = await _fetchPage(_page + 1);
      if (!mounted) return;
      setState(() {
        _works.addAll(page.works);
        _total = page.totalCount;
        _page += 1;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  Future<WorksPage> _fetchPage(int page) {
    final q = _searchController.text.trim();
    if (_searching && q.isNotEmpty) {
      return deps.api.search(q, page: page, onlySubtitle: _onlySubtitle);
    }
    return deps.api.getWorks(
      page: page,
      order: _order,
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

  void _applySort(String order) {
    setState(() {
      _order = order;
      _searching = false;
      _searchController.clear();
    });
    _load(reset: true);
  }

  void _doSearch(String q) {
    setState(() => _searching = q.trim().isNotEmpty);
    _load(reset: true);
  }

  void _openDetail(Work work) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DetailPage(deps: deps, work: work)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      color: WebColors.accent,
      backgroundColor: WebColors.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 160),
        children: [
          _buildSearchBar(),
          const SizedBox(height: 12),
          _buildSortRow(),
          const SizedBox(height: 8),
          if (_searching && _searchController.text.trim().isNotEmpty)
            Text(
              "Hasil untuk '${_searchController.text.trim()}'",
              style: bodyStyle(size: 14, color: WebColors.dim),
            ),
          Text(
            'Pencarian lanjutan: awali kata kunci dengan \$tag:, \$circle:, '
            'atau \$va: untuk menyaring berdasarkan tag, circle, atau '
            'pengisi suara.',
            style: bodyStyle(size: 12, color: WebColors.dim),
          ),
          const SizedBox(height: 8),
          Text(
            _total > 0 ? '${formatIdNumber(_total)} work' : '',
            style: bodyStyle(size: 14, color: WebColors.dim),
          ),
          const SizedBox(height: 12),
          if (_loading && _works.isEmpty) _buildLoading(),
          if (_error != null && _works.isEmpty) _buildErrorCard(),
          if (!_loading && _error == null && _works.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 32),
              child: Text(
                _searching
                    ? 'Tidak ada hasil untuk "${_searchController.text.trim()}".'
                    : 'Katalog kosong dari asmr.one.',
                textAlign: TextAlign.center,
                style: bodyStyle(size: 14, color: WebColors.dim),
              ),
            ),
          if (_works.isNotEmpty) ...[
            if (_error != null) _buildOfflineBanner(),
            _buildGrid(),
            const SizedBox(height: 16),
            if (_works.length < _total)
              Center(
                child: pinkButton(
                  'Muat lagi',
                  _loadMore,
                  loading: _loadingMore,
                ),
              )
            else if (_total > 0)
              Center(
                child: Text(
                  'Semua ${_total > 0 ? formatIdNumber(_total) : ''} work sudah dimuat.',
                  style: bodyStyle(size: 12, color: WebColors.dim),
                ),
              ),
          ],
        ],
      ),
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
                    decoration: const InputDecoration(
                      hintText:
                          'Cari judul, circle, pengisi suara, atau kode RJ…',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.symmetric(horizontal: 8),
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
          child: const Text('Cari'),
        ),
      ],
    );
  }

  Widget _buildSortRow() {
    const sorts = [
      ('create_date', 'Terbaru'),
      ('release', 'Rilis'),
      ('dl_count', 'Paling laris'),
      ('rate_average_2dp', 'Rating'),
    ];
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: WebColors.surface,
              border: Border.all(color: WebColors.border),
              borderRadius: BorderRadius.circular(999),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: sorts.map((s) {
                  final active = _order == s.$1;
                  return Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: GestureDetector(
                      onTap: () => _applySort(s.$1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: active
                              ? WebColors.accent
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          s.$2,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color:
                                active ? Colors.white : WebColors.dim,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: () async {
            final v = !_onlySubtitle;
            setState(() => _onlySubtitle = v);
            await deps.store.setOnlySubtitle(v);
            _load(reset: true);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color:
                  _onlySubtitle ? WebColors.accent : WebColors.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: _onlySubtitle
                    ? WebColors.accent
                    : WebColors.border,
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
                  'Bersubtitle saja',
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
      ],
    );
  }

  Widget _buildLoading() {
    return const Padding(
      padding: EdgeInsets.only(top: 32),
      child: Column(
        children: [
          CircularProgressIndicator(color: WebColors.accent),
          SizedBox(height: 12),
          Text(
            'Memuat katalog dari asmr.one…',
            style: TextStyle(color: WebColors.dim, fontSize: 14),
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
          const Text(
            'Katalog gagal dimuat.',
            style: TextStyle(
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
          pinkButton('Coba lagi', () => _load(reset: true)),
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
                    ? 'Mode offline — menampilkan data tersimpan'
                        '${savedAt != null ? ' (${formatCacheLabel(savedAt)})' : ''}.'
                    : 'Mode offline.')
                : 'Gagal memuat katalog.',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 4),
          Text(
            _error ?? '',
            style: const TextStyle(color: WebColors.dim, fontSize: 12),
          ),
          const SizedBox(height: 8),
          pinkButton('Coba lagi', () => _load(reset: true)),
        ],
      ),
    );
  }

  Widget _buildGrid() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 900
            ? 4
            : constraints.maxWidth >= 600
                ? 3
                : 2;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 16,
            crossAxisSpacing: 16,
            // Kartu: cover persegi + ~3 baris teks.
            childAspectRatio: 0.62,
          ),
          itemCount: _works.length,
          itemBuilder: (context, i) {
            final work = _works[i];
            // Kalau filter subtitle aktif, semua hasil memang ber-subtitle.
            final w = _onlySubtitle && !work.hasSubtitle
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
                  )
                : work;
            return WorkCard(
              deps: deps,
              work: w,
              onTap: () => _openDetail(w),
            );
          },
        );
      },
    );
  }
}
