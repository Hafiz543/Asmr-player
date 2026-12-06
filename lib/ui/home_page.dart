import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/work.dart';
import 'detail_page.dart';
import 'library_page.dart';
import 'player_page.dart';
import 'settings_page.dart';

/// Beranda: grid cover, sort, filter subtitle, cari, infinite scroll.
/// Tab bawah: Beranda / Perpustakaan / Pengaturan + mini player.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;
  final List<Work> _works = [];
  int _page = 1;
  int _total = 0;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  // Offline-first (v0.3.0): katalog tersimpan ditampilkan langsung saat
  // aplikasi dibuka, sebelum jaringan menjawab apa pun.
  bool _isOffline = false;
  bool _showingCached = false;
  String _order = 'create_date';
  String _orderLabel = 'Terbaru';
  final _searchController = TextEditingController();
  bool _searching = false;
  final _scrollController = ScrollController();

  AppDeps get deps => widget.deps;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // Tampilkan katalog tersimpan dulu (kalau ada), lalu muat ulang dari
    // server di latar belakang. Tanpa internet pun Beranda langsung ada
    // isinya — tidak pernah layar kosong hanya karena login/katalog gagal.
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
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 400 &&
        !_loadingMore &&
        !_loading &&
        _works.length < _total) {
      _loadMore();
    }
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      setState(() {
        // Karya yang sudah tampil (mis. katalog tersimpan) TIDAK dihapus
        // selama memuat ulang — layar tidak pernah berkedip jadi kosong.
        _loading = true;
        _error = null;
        _page = 1;
      });
    }
    try {
      final page = await _fetchPage(1);
      if (!mounted) return;
      // Simpan halaman pertama (bukan pencarian) sebagai katalog offline.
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
        // "Offline" hanya untuk gagal koneksi / timeout, bukan untuk
        // semua error (mis. 403 tetap ditampilkan apa adanya).
        _isOffline = e.type == DioExceptionType.connectionError ||
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.receiveTimeout;
        // Kalau ada katalog tersimpan, tetap tampil + banner error di
        // atas grid. Kalau tidak ada sama sekali, kartu error penuh.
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
      return deps.api.search(
        q,
        page: page,
        onlySubtitle: deps.store.onlySubtitle,
      );
    }
    return deps.api.getWorks(
      page: page,
      order: _order,
      onlySubtitle: deps.store.onlySubtitle,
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

  /// Label waktu katalog tersimpan, mis. "disimpan 6/12 22:54".
  String _cacheLabel() {
    final savedAt = deps.store.cachedWorksSavedAt;
    if (savedAt == null) return 'data tersimpan';
    final hh = savedAt.hour.toString().padLeft(2, '0');
    final mm = savedAt.minute.toString().padLeft(2, '0');
    return 'disimpan ${savedAt.day}/${savedAt.month} $hh:$mm';
  }

  void _applySort(String order, String label) {
    setState(() {
      _order = order;
      _orderLabel = label;
      _searching = false;
      _searchController.clear();
    });
    _load(reset: true);
  }

  void _doSearch(String q) {
    setState(() => _searching = q.trim().isNotEmpty);
    _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Suara ASMR'),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: 'Cari',
            onPressed: () => _showSearchSheet(),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildFilterBar(),
          Expanded(child: _buildBody()),
          MiniPlayer(deps: deps),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) async {
          if (i == 1) {
            await Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => LibraryPage(deps: deps)),
            );
            return;
          }
          if (i == 2) {
            await Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => SettingsPage(deps: deps)),
            );
            // Host / filter bisa berubah di Pengaturan: muat ulang.
            if (mounted) _load(reset: true);
            return;
          }
          setState(() => _tab = i);
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home), label: 'Beranda'),
          NavigationDestination(
              icon: Icon(Icons.library_music), label: 'Perpustakaan'),
          NavigationDestination(
              icon: Icon(Icons.settings), label: 'Pengaturan'),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Row(
        children: [
          DropdownButton<String>(
            value: _order,
            underline: const SizedBox.shrink(),
            items: const [
              DropdownMenuItem(value: 'create_date', child: Text('Terbaru')),
              DropdownMenuItem(value: 'release', child: Text('Rilis')),
              DropdownMenuItem(value: 'dl_count', child: Text('Terpopuler')),
              DropdownMenuItem(
                  value: 'rate_average_2dp', child: Text('Rating')),
            ],
            onChanged: (v) {
              if (v == null) return;
              final label = switch (v) {
                'release' => 'Rilis',
                'dl_count' => 'Terpopuler',
                'rate_average_2dp' => 'Rating',
                _ => 'Terbaru',
              };
              _applySort(v, label);
            },
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('Ada subtitle'),
            selected: deps.store.onlySubtitle,
            onSelected: (v) async {
              await deps.store.setOnlySubtitle(v);
              if (mounted) _load(reset: true);
            },
          ),
          const Spacer(),
          Text(
            _total > 0 ? '$_total karya' : _orderLabel,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    // Memuat pertama kali dan belum ada apa pun: skeleton grid + teks
    // "Memuat katalog..." — bukan layar hitam / spinner polos.
    if (_loading && _works.isEmpty) {
      return Column(
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: Text('Memuat katalog...'),
          ),
          const SizedBox(height: 16),
          Expanded(child: _buildSkeletonGrid()),
        ],
      );
    }
    // Gagal dan tidak ada data tersimpan sama sekali: kartu error penuh
    // dengan alasan jujur + tombol "Coba lagi". Bukan layar kosong.
    if (_error != null && _works.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => _load(reset: true),
                child: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }
    if (_works.isEmpty) {
      return const Center(
        child: Text('Tidak ada hasil. Coba kata kunci atau filter lain.'),
      );
    }
    // Ada karya (baru dari server atau tersimpan): grid tetap tampil,
    // dengan banner offline di atas kalau sedang offline / gagal muat.
    return Column(
      children: [
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) _buildOfflineBanner(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _load(reset: true),
            child: GridView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.68,
              ),
              itemCount: _works.length + (_loadingMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= _works.length) {
                  return const Center(child: CircularProgressIndicator());
                }
                final work = _works[index];
                return _WorkCard(
                  work: work,
                  coverUrl: deps.api.coverUrl(work.idPadded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DetailPage(deps: deps, work: work),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  /// Banner offline di atas grid katalog tersimpan.
  Widget _buildOfflineBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.cloud_off, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _isOffline
                      ? (_showingCached
                          ? 'Mode offline — menampilkan data tersimpan '
                              '(${_cacheLabel()}).'
                          : 'Mode offline.')
                      : 'Gagal memuat katalog.',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(_error ?? '', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () => _load(reset: true),
            child: const Text('Coba lagi'),
          ),
        ],
      ),
    );
  }

  /// Grid placeholder abu-abu saat katalog pertama kali dimuat.
  Widget _buildSkeletonGrid() {
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.68,
      ),
      itemCount: 9,
      itemBuilder: (context, index) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            height: 12,
            width: double.infinity,
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
        ],
      ),
    );
  }

  void _showSearchSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(context).viewInsets.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Cari karya',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Bisa kata kunci, kode RJ (mis. RJ01426915), nama circle, '
                'atau VA. Sintaks lanjutan: \$tag:.., \$circle:.., \$va:..',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _searchController,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Mis. RJ01426915 atau nama karya',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.search),
                ),
                onSubmitted: (q) {
                  Navigator.of(context).pop();
                  _doSearch(q);
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      _doSearch(_searchController.text);
                    },
                    child: const Text('Cari'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      _searchController.clear();
                      Navigator.of(context).pop();
                      _applySort(_order, _orderLabel);
                    },
                    child: const Text('Reset'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _WorkCard extends StatelessWidget {
  const _WorkCard({
    required this.work,
    required this.coverUrl,
    required this.onTap,
  });
  final Work work;
  final String coverUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: CachedNetworkImage(
                imageUrl: coverUrl,
                fit: BoxFit.cover,
                width: double.infinity,
                placeholder: (context, url) => Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Center(child: Icon(Icons.image)),
                ),
                errorWidget: (context, url, error) => Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Center(child: Icon(Icons.broken_image)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            work.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Text(
            work.rjCode,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }
}
