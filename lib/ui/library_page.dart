import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/work.dart';
import '../player/player_service.dart';
import 'detail_page.dart';
import 'player_page.dart';

/// Perpustakaan: Favorit, Riwayat (lokal), Unduhan offline.
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  List<File> _downloads = [];
  bool _loadingDownloads = true;

  AppDeps get deps => widget.deps;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadDownloads();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadDownloads() async {
    final files = await deps.downloads.listDownloads();
    if (mounted) {
      setState(() {
        _downloads = files;
        _loadingDownloads = false;
      });
    }
  }

  Future<void> _openWork(int id) async {
    try {
      final work = await deps.api.getWork(id);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DetailPage(deps: deps, work: work),
        ),
      );
      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      // Offline-first: buka karya butuh internet; unduhan tetap bisa
      // diputar offline dari tab Unduhan. Alasan ditampilkan jujur.
      final offline = e is DioException &&
          (e.type == DioExceptionType.connectionError ||
              e.type == DioExceptionType.connectionTimeout ||
              e.type == DioExceptionType.receiveTimeout);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(offline
              ? 'Tidak ada internet — buka karya RJ$id butuh internet. '
                  'File unduhan bisa diputar offline dari tab Unduhan.'
              : 'Gagal membuka karya RJ$id: $e'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final favorites = deps.store.favorites.toList();
    final history = deps.store.history;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Perpustakaan'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Favorit'),
            Tab(text: 'Riwayat'),
            Tab(text: 'Unduhan'),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildIdList(favorites, 'Belum ada favorit.'),
                _buildIdList(history, 'Belum ada riwayat.'),
                _buildDownloads(),
              ],
            ),
          ),
          MiniPlayer(deps: deps),
        ],
      ),
    );
  }

  Widget _buildIdList(List<int> ids, String emptyText) {
    if (ids.isEmpty) {
      return Center(child: Text(emptyText));
    }
    return ListView.builder(
      itemCount: ids.length,
      itemBuilder: (context, i) {
        final id = ids[i];
        final padded = id.toString().padLeft(8, '0');
        return ListTile(
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(
              deps.api.coverUrl(padded),
              width: 48,
              height: 48,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) =>
                  const Icon(Icons.audiotrack),
            ),
          ),
          title: Text('RJ$padded'),
          subtitle: Text('ID: $id'),
          onTap: () => _openWork(id),
        );
      },
    );
  }

  Widget _buildDownloads() {
    if (_loadingDownloads) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_downloads.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Belum ada unduhan.\nUnduh track dari halaman detail karya, '
            'lalu file bisa diputar offline dari sini.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadDownloads,
      child: ListView.builder(
        itemCount: _downloads.length,
        itemBuilder: (context, i) {
          final file = _downloads[i];
          final name = file.path.split('/').last;
          final workId = int.tryParse(
            RegExp(r'^(\d+)_').firstMatch(name)?.group(1) ?? '',
          );
          return ListTile(
            leading: const Icon(Icons.download_done),
            title: Text(name, maxLines: 2),
            subtitle: Text(
              '${(file.lengthSync() / 1024 / 1024).toStringAsFixed(1)} MB',
            ),
            trailing: IconButton(
              icon: const Icon(Icons.delete),
              tooltip: 'Hapus file',
              onPressed: () async {
                await file.delete();
                await _loadDownloads();
              },
            ),
            onTap: () async {
              // Putar file lokal langsung (tanpa antrean karya).
              final work = workId == null
                  ? const Work(id: 0, title: 'Unduhan')
                  : Work(id: workId, title: 'RJ${workId.toString().padLeft(8, '0')}');
              final track = TrackNode(
                type: 'audio',
                title: name,
                hash: name,
              );
              await deps.player.playQueue(
                [QueueItem(work: work, track: track)],
                0,
                streamUrlFor: (_) => '',
                localPathFor: (_) => file.path,
              );
              if (!context.mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PlayerPage(deps: deps, work: work),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
