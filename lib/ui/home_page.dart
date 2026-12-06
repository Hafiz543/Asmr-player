// Beranda ala web: bar 6 tombol pill (Katalog, Favorit, Playlist,
// Riwayat, Unduhan, Setelan) yang wrap jadi 2 baris di HP, tanpa
// AppBar judul, tanpa bottom navigation bar. Mini player fixed bawah.
import 'package:flutter/material.dart';

import '../app_deps.dart';
import 'catalog_tab.dart';
import 'downloads_tab.dart';
import 'favorites_tab.dart';
import 'history_tab.dart';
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

  AppDeps get deps => widget.deps;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WebColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  PillTabButton(
                    icon: Icons.grid_view,
                    label: 'Katalog',
                    active: _tab == 0,
                    onTap: () => setState(() => _tab = 0),
                  ),
                  PillTabButton(
                    icon: Icons.favorite,
                    label: 'Favorit',
                    active: _tab == 1,
                    onTap: () => setState(() => _tab = 1),
                  ),
                  PillTabButton(
                    icon: Icons.queue_music,
                    label: 'Playlist',
                    active: _tab == 2,
                    onTap: () => setState(() => _tab = 2),
                  ),
                  PillTabButton(
                    icon: Icons.history,
                    label: 'Riwayat',
                    active: _tab == 3,
                    onTap: () => setState(() => _tab = 3),
                  ),
                  PillTabButton(
                    icon: Icons.download,
                    label: 'Unduhan',
                    active: _tab == 4,
                    onTap: () => setState(() => _tab = 4),
                  ),
                  PillTabButton(
                    icon: Icons.tune,
                    label: 'Setelan',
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
