// Beranda ala asmr.one asli ("ASMR Online", Kikoeru):
// - Header BIRU: tombol hamburger "Menu" + logo/teks "Kikoeru" di kiri,
//   ikon search + pemilih "Lang" di kanan. Ketuk search membuka field
//   teks putih + link "Advanced search" di bawahnya.
// - Drawer kiri (side nav situs): Library, My Favourites, Playlists,
//   Circles, Tags, VAs, Random Play, Sleep Mode, Dark Mode (DISABLED,
//   seperti di situs), About, Settings, Sign up / Login.
// - Di bawah header tetap ada bar 6 tombol pill (Katalog, Favorit,
//   Playlist, Riwayat, Unduhan, Setelan) supaya semua tab APK —
//   termasuk Riwayat & Unduhan yang tidak ada di nav situs — tetap
//   bisa dibuka. Mini player fixed bawah.
import 'dart:math';

import 'package:flutter/material.dart';

import '../app_deps.dart';
import 'catalog_tab.dart';
import 'detail_page.dart';
import 'downloads_tab.dart';
import 'favorites_tab.dart';
import 'history_tab.dart';
import 'lang.dart';
import 'player_page.dart';
import 'playlists_tab.dart';
import 'settings_page.dart';
import 'theme.dart';
import 'widgets.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;
  bool _showHeaderSearch = false;
  final _headerSearchController = TextEditingController();

  AppDeps get deps => widget.deps;
  String get _lang => deps.store.uiLang;
  String _t(String key) => tr(_lang, key);

  @override
  void dispose() {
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
  /// dari karya yang tersimpan. Hasilnya dicari di Katalog dengan
  /// awalan $circle: / $tag: / $va:.
  Future<void> _browseDialog(String kind) async {
    final prefix = kind == 'circle'
        ? '\$circle:'
        : kind == 'tag'
            ? '\$tag:'
            : '\$va:';
    final title = kind == 'circle'
        ? 'Circles'
        : kind == 'tag'
            ? 'Tags'
            : 'VAs';
    final cached = deps.store.cachedWorks;
    final names = <String>{};
    for (final w in cached) {
      if (kind == 'circle' && w.circle != null) names.add(w.circle!.name);
      if (kind == 'tag') names.addAll(w.tags.map((t) => t.name));
      if (kind == 'va') names.addAll(w.vas.map((v) => v.name));
    }
    final controller = TextEditingController();
    final name = await showDialog<String>(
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
                onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
              ),
              if (names.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Dari katalog tersimpan:',
                  style: TextStyle(color: WebColors.dim, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: names.take(12).map((n) {
                    return GestureDetector(
                      onTap: () => Navigator.of(context).pop(n),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: WebColors.tagBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(n, style: const TextStyle(fontSize: 12)),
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
            onPressed: () =>
                Navigator.of(context).pop(controller.text.trim()),
            child: Text(_t('search')),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    setState(() => _tab = 0);
    deps.requestCatalogSearch('$prefix$name');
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
          'Suara ASMR v0.5.0 — pemutar pribadi untuk asmr.one (Kikoeru).\n\n'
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
    return AnimatedBuilder(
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
          body: SafeArea(
            child: Column(
              children: [
                if (_showHeaderSearch) _buildHeaderSearch(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      PillTabButton(
                        icon: Icons.grid_view,
                        label: _t('tabCatalog'),
                        active: _tab == 0,
                        onTap: () => setState(() => _tab = 0),
                      ),
                      PillTabButton(
                        icon: Icons.favorite,
                        label: _t('tabFavorites'),
                        active: _tab == 1,
                        onTap: () => setState(() => _tab = 1),
                      ),
                      PillTabButton(
                        icon: Icons.queue_music,
                        label: _t('tabPlaylist'),
                        active: _tab == 2,
                        onTap: () => setState(() => _tab = 2),
                      ),
                      PillTabButton(
                        icon: Icons.history,
                        label: _t('tabHistory'),
                        active: _tab == 3,
                        onTap: () => setState(() => _tab = 3),
                      ),
                      PillTabButton(
                        icon: Icons.download,
                        label: _t('tabDownloads'),
                        active: _tab == 4,
                        onTap: () => setState(() => _tab = 4),
                      ),
                      PillTabButton(
                        icon: Icons.tune,
                        label: _t('tabSettings'),
                        active: _tab == 5,
                        onTap: () => setState(() => _tab = 5),
                      ),
                    ],
                  ),
                ),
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
            _drawerItem(Icons.grid_view, 'Library', () => _goTab(0)),
            _drawerItem(Icons.favorite, 'My Favourites', () => _goTab(1)),
            _drawerItem(Icons.queue_music, 'Playlists', () => _goTab(2)),
            _drawerItem(
              Icons.group,
              'Circles',
              () => _browseDialog('circle'),
            ),
            _drawerItem(Icons.label, 'Tags', () => _browseDialog('tag')),
            _drawerItem(Icons.mic, 'VAs', () => _browseDialog('va')),
            _drawerItem(
              Icons.shuffle,
              'Random Play',
              () => _randomPlay(),
            ),
            _drawerItem(Icons.bedtime, 'Sleep Mode', () => _sleepMode()),
            // Dark Mode di situs juga DISABLED (off) — dipertahankan
            // nonaktif di APK, bukan fitur yang disembunyikan.
            SwitchListTile(
              secondary: const Icon(Icons.dark_mode, color: WebColors.dim),
              title: const Text('Dark Mode'),
              subtitle: const Text(
                'Tidak tersedia di versi ini',
                style: TextStyle(color: WebColors.dim, fontSize: 12),
              ),
              value: false,
              onChanged: null,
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
