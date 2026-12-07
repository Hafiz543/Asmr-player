// Beranda ala asmr.one asli ("ASMR Online", Kikoeru):
// - Header BIRU: tombol hamburger "Menu" + logo/teks "Kikoeru" di kiri,
//   ikon search + pemilih "Lang" di kanan. Ketuk search membuka field
//   teks putih + link "Advanced search" di bawahnya.
// - Drawer kiri (side nav situs): Circles, Tags, VAs, Random Play,
//   Sleep Mode, Dark Mode, About, Settings, Sign up / Login.
//   v0.9.3 (item 12): Library, My Favourites, Playlists DIHAPUS dari
//   drawer — ketiganya sudah ada di bottom nav.
// - Menu utama v0.7.0 ala ArchiveTune: Material 3 bottom navigation
//   bar (Katalog, Favorit, Playlist, Riwayat, Unduhan); Setelan dari
//   drawer / ikon ⚙. Mini player fixed di ATAS bottom nav.
// - v0.9.3 (item 14): back di tab root — back pertama pindah ke tab
//   Katalog, back kedua baru keluar aplikasi (PopScope).
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/work.dart';
import 'catalog_tab.dart';
import 'detail_page.dart';
import 'downloads_tab.dart';
import 'favorites_tab.dart';
import 'history_tab.dart';
import 'lang.dart';
import 'player_page.dart';
import 'playlists_tab.dart';
import 'settings_page.dart';
import 'tags_page.dart';
import 'theme.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<HomePage> createState() => _HomePageState();
}

/// Satu pilihan dari dialog telusur Circles / Tags / VAs (v0.9.3,
/// item 6): chip dari karya tersimpan sudah membawa ID-nya; ketikan
/// bebas hanya membawa nama dan harus diselesaikan jadi ID lewat API
/// dulu — tidak boleh lagi memakai pencarian nama `$tag:xxx` yang
/// mengembalikan 0 hasil di API ini.
class _BrowsePick {
  const _BrowsePick({this.id, required this.name});

  /// ID tag (angka) / VA (UUID) / circle (angka) — null untuk ketikan.
  final String? id;
  final String name;
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;
  bool _showHeaderSearch = false;
  final _headerSearchController = TextEditingController();

  AppDeps get deps => widget.deps;
  String get _lang => deps.store.uiLang;
  String _t(String key) => tr(_lang, key);

  @override
  void initState() {
    super.initState();
    // v0.9.4 (Bug B): permintaan pencarian dari pill tag/VA di
    // halaman detail (atau dari mana pun) harus menampilkan tab
    // Katalog — kalau tidak, hasilnya dimuat CatalogTab di balik
    // tab lain dan tidak terlihat.
    deps.catalogRefRequest.addListener(_onCatalogRequest);
    deps.catalogSearchRequest.addListener(_onCatalogRequest);
  }

  /// Pindah ke tab Katalog saat ada permintaan pencarian masuk.
  /// Listener ini didaftarkan lebih dulu daripada listener
  /// CatalogTab (yang mengosongkan notifier), jadi nilai masih
  /// terbaca di sini.
  void _onCatalogRequest() {
    if (!mounted) return;
    if (deps.catalogRefRequest.value != null ||
        deps.catalogSearchRequest.value != null) {
      if (_tab != 0) setState(() => _tab = 0);
    }
  }

  @override
  void dispose() {
    deps.catalogRefRequest.removeListener(_onCatalogRequest);
    deps.catalogSearchRequest.removeListener(_onCatalogRequest);
    _headerSearchController.dispose();
    super.dispose();
  }

  void _goTab(int tab) {
    // Drawer sudah ditutup oleh _drawerItem sebelum onTap dipanggil.
    setState(() {
      _tab = tab;
      _showHeaderSearch = false;
    });
  }

  void _doHeaderSearch(String q) {
    final query = q.trim();
    if (query.isEmpty) return;
    setState(() {
      _tab = 0;
      _showHeaderSearch = false;
    });
    deps.requestCatalogSearch(query);
  }

  void _showAdvancedSearch() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: WebColors.surface,
        title: Text(_t('advancedSearch')),
        content: Text(_t('advancedSearchHint')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Dialog telusur Circles / Tags / VAs: ketik nama, atau ketuk chip
  /// dari karya yang tersimpan. Nama diselesaikan dulu jadi ID lewat
  /// `GET /api/tags|vas|circles`, lalu pakai jalur ID yang sama dengan
  /// pill (requestCatalogByTag/Va/Circle). Kalau nama tidak ketemu,
  /// tampilkan pesan jujur — jangan hasil acak.
  Future<void> _browseDialog(String kind) async {
    final title = kind == 'circle'
        ? 'Circles'
        : kind == 'tag'
            ? 'Tags'
            : 'VAs';
    final singular = kind == 'circle'
        ? 'Circle'
        : kind == 'tag'
            ? 'Tag'
            : 'VA';
    final cached = deps.store.cachedWorks;
    final picks = <_BrowsePick>[];
    final seenIds = <String>{};
    void addPick(String id, String name) {
      if (id.isEmpty || name.isEmpty) return;
      if (!seenIds.add(id)) return;
      picks.add(_BrowsePick(id: id, name: name));
    }

    for (final w in cached) {
      if (kind == 'circle' && w.circle != null) {
        addPick(w.circle!.id, w.circle!.name);
      }
      if (kind == 'tag') {
        for (final t in w.tags) {
          addPick(t.id, t is TagRef ? t.displayName : t.name);
        }
      }
      if (kind == 'va') {
        for (final v in w.vas) {
          addPick(v.id, v.name);
        }
      }
    }
    final controller = TextEditingController();
    final pick = await showDialog<_BrowsePick>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: WebColors.surface,
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Nama $title…',
                ),
                onSubmitted: (v) => Navigator.of(context).pop(
                  _BrowsePick(name: v.trim()),
                ),
              ),
              if (picks.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Dari katalog tersimpan:',
                  style: TextStyle(color: WebColors.dim, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: picks.take(12).map((p) {
                    return GestureDetector(
                      onTap: () => Navigator.of(context).pop(p),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: WebColors.tagBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          p.name,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: pinkPillStyle(),
            onPressed: () => Navigator.of(context).pop(
              _BrowsePick(name: controller.text.trim()),
            ),
            child: Text(_t('search')),
          ),
        ],
      ),
    );
    if (pick == null || pick.name.isEmpty) return;
    // Pindah ke tab Katalog hanya kalau ada pencarian yang
    // benar-benar dikirim — bukan saat nama tidak ditemukan.
    void goCatalog() {
      if (mounted) setState(() => _tab = 0);
    }

    void notFound() {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$singular "${pick.name}" tidak ditemukan.'),
        ),
      );
    }

    void loadFailed() {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Gagal memuat daftar. Periksa koneksi lalu coba lagi.',
          ),
        ),
      );
    }

    try {
      if (kind == 'tag') {
        if (pick.id != null) {
          final id = int.tryParse(pick.id!);
          if (id != null && id > 0) {
            goCatalog();
            deps.requestCatalogByTag(id, pick.name);
            return;
          }
        }
        final tag = await deps.resolveTagByName(pick.name);
        if (!mounted) return;
        if (tag == null) {
          notFound();
          return;
        }
        final id = int.tryParse(tag.id);
        if (id == null || id <= 0) {
          notFound();
          return;
        }
        goCatalog();
        deps.requestCatalogByTag(id, tag.displayName);
      } else if (kind == 'va') {
        if (pick.id != null && pick.id!.isNotEmpty) {
          goCatalog();
          deps.requestCatalogByVa(pick.id!, pick.name);
          return;
        }
        final va = await deps.resolveVaByName(pick.name);
        if (!mounted) return;
        if (va == null) {
          notFound();
          return;
        }
        goCatalog();
        deps.requestCatalogByVa(va.id, va.name);
      } else {
        if (pick.id != null) {
          final id = int.tryParse(pick.id!);
          if (id != null && id > 0) {
            goCatalog();
            deps.requestCatalogByCircle(id, pick.name);
            return;
          }
        }
        final circle = await deps.resolveCircleByName(pick.name);
        if (!mounted) return;
        if (circle == null) {
          notFound();
          return;
        }
        final id = int.tryParse(circle.id);
        if (id == null || id <= 0) {
          notFound();
          return;
        }
        goCatalog();
        deps.requestCatalogByCircle(id, circle.name);
      }
    } catch (_) {
      loadFailed();
    }
  }

  Future<void> _randomPlay() async {
    var pool = deps.store.cachedWorks;
    if (pool.isEmpty) {
      try {
        final page = await deps.api.getWorks(page: 1, pageSize: 20);
        pool = page.works;
      } catch (_) {
        pool = const [];
      }
    }
    if (pool.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Katalog belum termuat — nyalakan VPN lalu coba lagi.'),
        ),
      );
      return;
    }
    final work = pool[Random().nextInt(pool.length)];
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DetailPage(deps: deps, work: work)),
    );
  }

  void _sleepMode() {
    if (deps.player.current != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PlayerPage(deps: deps, work: deps.player.current!.work),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Sleep Mode ada di pemutar — putar sebuah track dulu, '
            'lalu atur Timer tidur di sana.',
          ),
        ),
      );
    }
  }

  void _showAbout() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: WebColors.surface,
        title: const Text('Tentang'),
        content: const Text(
          'Suara ASMR v0.9.3 — pemutar pribadi untuk asmr.one (Kikoeru).\n\n'
          'Bukan aplikasi resmi asmr.one. Dibangun dari nol di Flutter.\n'
          'Jangan dipublikasikan ke Play Store (konten dewasa R18).\n'
          'Dukung kreator aslinya dengan membeli karya di DLsite.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // v0.9.3 (item 14): back di tab root tidak langsung keluar
    // aplikasi — back pertama pindah ke tab Katalog, back kedua baru
    // keluar. Berlaku untuk semua tab (termasuk Pengaturan, yang
    // adalah tab ke-5 bottom nav, bukan halaman push).
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _tab != 0) setState(() => _tab = 0);
      },
      child: AnimatedBuilder(
        animation: deps.store,
        builder: (context, _) {
          return Scaffold(
          backgroundColor: WebColors.bg,
          appBar: AppBar(
            backgroundColor: WebColors.accent,
            foregroundColor: Colors.white,
            leading: Builder(
              builder: (context) => IconButton(
                icon: const Icon(Icons.menu),
                tooltip: 'Menu',
                onPressed: () => Scaffold.of(context).openDrawer(),
              ),
            ),
            title: const Text(
              'Kikoeru',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.search),
                tooltip: _t('search'),
                onPressed: () =>
                    setState(() => _showHeaderSearch = !_showHeaderSearch),
              ),
              PopupMenuButton<String>(
                icon: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.language, size: 20),
                    Icon(Icons.arrow_drop_down, size: 16),
                  ],
                ),
                tooltip: _t('language'),
                onSelected: (v) => deps.store.setUiLang(v),
                itemBuilder: (context) => supportedLangs.map((l) {
                  return PopupMenuItem<String>(
                    value: l.$1,
                    child: Row(
                      children: [
                        if (_lang == l.$1)
                          const Icon(
                            Icons.check,
                            size: 16,
                            color: WebColors.accent,
                          ),
                        if (_lang == l.$1) const SizedBox(width: 6),
                        Text(l.$2),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          drawer: _buildDrawer(),
          // v0.7.0: menu utama ala ArchiveTune — Material 3 bottom
          // navigation bar (ikon + label), menggantikan bar pill di
          // atas. 5 destinasi utama; Setelan tetap bisa dibuka dari
          // drawer (dan ikon ⚙ di AppBar). Mini player mengambang DI
          // ATAS bottom nav (bukan tertutup di belakangnya).
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab <= 4 ? _tab : 0,
            onDestinationSelected: (i) => setState(() => _tab = i),
            backgroundColor: WebColors.surface,
            indicatorColor: WebColors.accent.withValues(alpha: 0.18),
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.grid_view),
                label: _t('tabCatalog'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.favorite),
                label: _t('tabFavorites'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.queue_music),
                label: _t('tabPlaylist'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.history),
                label: _t('tabHistory'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.download),
                label: _t('tabDownloads'),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (_showHeaderSearch) _buildHeaderSearch(),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1024),
                      child: _buildTab(),
                    ),
                  ),
                ),
                MiniPlayer(deps: deps),
              ],
            ),
          ),
        );
        },
      ),
    );
  }

  /// Field search putih ala asmr.one (muncul saat ikon search diketuk)
  /// + link "Advanced search" di bawahnya.
  Widget _buildHeaderSearch() {
    return Container(
      color: WebColors.surface,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          TextField(
            controller: _headerSearchController,
            autofocus: true,
            style: bodyStyle(size: 14),
            decoration: InputDecoration(
              hintText: _t('searchHint'),
              prefixIcon: const Icon(Icons.search, color: WebColors.dim),
              suffixIcon: IconButton(
                icon: const Icon(Icons.close, size: 18),
                color: WebColors.dim,
                onPressed: () => setState(() {
                  _headerSearchController.clear();
                  _showHeaderSearch = false;
                }),
              ),
            ),
            onSubmitted: _doHeaderSearch,
          ),
          TextButton(
            onPressed: _showAdvancedSearch,
            child: Text(
              _t('advancedSearch'),
              style: const TextStyle(color: WebColors.accent, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  /// True kalau tampilan gelap sedang aktif (v0.9.3, item 11):
  /// mode 'dark', atau mode 'system' yang sedang mengikuti HP gelap.
  bool _isDarkActive() {
    final mode = deps.store.themeMode;
    if (mode == 'dark') return true;
    if (mode == 'light') return false;
    return MediaQuery.platformBrightnessOf(context) == Brightness.dark;
  }

  String _themeModeLabel() {
    return switch (deps.store.themeMode) {
      'dark' => 'Gelap',
      'light' => 'Terang',
      _ => 'Sistem',
    };
  }

  Drawer _buildDrawer() {
    return Drawer(
      backgroundColor: WebColors.surface,
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
              color: WebColors.accent,
              child: const Text(
                'Kikoeru',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            // v0.9.3 (item 12): Library, My Favourites, Playlists
            // DIHAPUS dari drawer — ketiganya sudah ada di bottom nav.
            _drawerItem(
              Icons.group,
              'Circles',
              () => _browseDialog('circle'),
            ),
            // v0.9.3 (item 7): drawer Tags membuka HALAMAN Tags
            // (list semua tag abjad + pencarian), bukan dialog.
            _drawerItem(
              Icons.label,
              'Tags',
              () => unawaited(TagsPage.open(context, deps)),
            ),
            _drawerItem(Icons.mic, 'VAs', () => _browseDialog('va')),
            _drawerItem(
              Icons.shuffle,
              'Random Play',
              () => _randomPlay(),
            ),
            _drawerItem(Icons.bedtime, 'Sleep Mode', () => _sleepMode()),
            // v0.9.3 (item 11): Dark Mode AKTIF — saklar ini mengubah
            // themeMode tersimpan. Pilihan Sistem/Terang/Gelap
            // selengkapnya ada di Pengaturan. Nilai saklar = apakah
            // tampilan gelap sedang aktif (mode 'dark', atau 'system'
            // yang sedang mengikuti HP gelap).
            SwitchListTile(
              secondary: const Icon(Icons.dark_mode, color: WebColors.dim),
              title: const Text('Dark Mode'),
              subtitle: Text(
                'Mode: ${_themeModeLabel()}',
                style: const TextStyle(color: WebColors.dim, fontSize: 12),
              ),
              value: _isDarkActive(),
              onChanged: (v) =>
                  unawaited(deps.store.setThemeMode(v ? 'dark' : 'light')),
            ),
            const Divider(),
            _drawerItem(Icons.info_outline, 'About', () => _showAbout()),
            _drawerItem(Icons.settings, 'Settings', () => _goTab(5)),
            _drawerItem(
              Icons.login,
              'Sign up / Login',
              () => _goTab(5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _drawerItem(IconData icon, String label, VoidCallback onTap) {
    return ListTile(
      leading: Icon(icon, color: WebColors.dim),
      title: Text(label),
      onTap: () {
        Navigator.of(context).pop();
        onTap();
      },
    );
  }

  Widget _buildTab() {
    return switch (_tab) {
      1 => FavoritesTab(deps: deps),
      2 => PlaylistsTab(deps: deps),
      3 => HistoryTab(deps: deps),
      4 => DownloadsTab(deps: deps),
      5 => SettingsTab(deps: deps),
      _ => CatalogTab(deps: deps),
    };
  }
}
