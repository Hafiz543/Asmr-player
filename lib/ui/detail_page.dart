import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/work.dart';
import '../player/player_service.dart';
import 'player_page.dart';

/// Detail karya: cover besar, metadata, daftar track (pohon folder),
/// favorit, unduh per track / seluruh karya.
class DetailPage extends StatefulWidget {
  const DetailPage({super.key, required this.deps, required this.work});
  final AppDeps deps;
  final Work work;

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  List<TrackNode> _roots = [];
  bool _loading = true;
  String? _error;
  bool _isFav = false;
  final Map<String, double> _progress = {};
  final Map<String, bool> _downloaded = {};

  AppDeps get deps => widget.deps;
  Work get work => widget.work;

  @override
  void initState() {
    super.initState();
    _isFav = deps.store.isFavorite(work.id);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await deps.store.addHistory(work.id);
      final tracks = await deps.api.getTracks(work.id);
      if (!mounted) return;
      setState(() {
        _roots = tracks;
        _loading = false;
      });
      await _refreshDownloaded();
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.response?.statusCode == 403
            ? 'Diblokir server (403). Coba ganti host API di Pengaturan atau pakai VPN.'
            : 'Gagal memuat daftar track: ${e.message ?? e}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Gagal memuat daftar track: $e';
      });
    }
  }

  Future<void> _refreshDownloaded() async {
    final audios = _roots.expand((r) => r.allAudio).toList();
    final map = <String, bool>{};
    for (final t in audios) {
      map[t.hash] = await deps.downloads.isDownloaded(work, t);
    }
    if (mounted) setState(() => _downloaded.addAll(map));
  }

  List<TrackNode> get _audios =>
      _roots.expand((r) => r.allAudio).toList();

  Future<void> _playAt(int index) async {
    final audios = _audios;
    if (audios.isEmpty || index < 0 || index >= audios.length) return;
    final items = audios
        .map((t) => QueueItem(work: work, track: t))
        .toList();
    // Path lokal kalau sudah diunduh.
    final localPaths = <String, String>{};
    for (final t in audios) {
      if (_downloaded[t.hash] == true) {
        final file = await deps.downloads.localFile(work, t);
        localPaths[t.hash] = file.path;
      }
    }
    await deps.player.playQueue(
      items,
      index,
      streamUrlFor: (item) => deps.streamUrlFor(
        item.track.mediaStreamUrl,
        item.track.hash,
      ),
      localPathFor: (item) => localPaths[item.track.hash],
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PlayerPage(deps: deps, work: work)),
    );
    await _refreshDownloaded();
  }

  Future<void> _downloadTrack(TrackNode track) async {
    setState(() => _progress[track.hash] = 0);
    try {
      await deps.downloads.downloadTrack(
        work,
        track,
        onProgress: (p) {
          if (mounted) setState(() => _progress[track.hash] = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _downloaded[track.hash] = true;
        _progress.remove(track.hash);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Terunduh: ${track.title}')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _progress.remove(track.hash));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengunduh: $e')),
      );
    }
  }

  Future<void> _downloadAll() async {
    for (final t in _audios) {
      if (_downloaded[t.hash] == true) continue;
      await _downloadTrack(t);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(work.rjCode),
        actions: [
          IconButton(
            icon: Icon(_isFav ? Icons.favorite : Icons.favorite_border),
            tooltip: 'Favorit',
            onPressed: () async {
              await deps.store.toggleFavorite(work.id);
              setState(() => _isFav = deps.store.isFavorite(work.id));
            },
          ),
          IconButton(
            icon: const Icon(Icons.download),
            tooltip: 'Unduh semua track',
            onPressed: _audios.isEmpty ? null : _downloadAll,
          ),
        ],
      ),
      body: ListView(
        children: [
          _buildHeader(),
          const Divider(),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _load,
                    child: const Text('Coba lagi'),
                  ),
                ],
              ),
            )
          else if (_audios.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Tidak ada track audio di karya ini.'),
            )
          else
            ..._buildTrackList(),
          const SizedBox(height: 80),
        ],
      ),
      bottomSheet: MiniPlayer(deps: deps),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: CachedNetworkImage(
              imageUrl: deps.api.coverUrl(work.idPadded),
              width: 120,
              height: 120,
              fit: BoxFit.cover,
              errorWidget: (context, url, error) =>
                  const Icon(Icons.broken_image, size: 48),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  work.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                if (work.circle != null) Text('Circle: ${work.circle!.name}'),
                if (work.vas.isNotEmpty)
                  Text('VA: ${work.vas.map((v) => v.name).join(', ')}'),
                if (work.release != null) Text('Rilis: ${work.release}'),
                if (work.rateAverage != null)
                  Text(
                    'Rating: ${work.rateAverage!.toStringAsFixed(2)}'
                    ' (${work.reviewCount ?? 0} ulasan)',
                  ),
                if (work.dlCount != null)
                  Text('Diunduh: ${work.dlCount} kali'),
                if (work.tags.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: work.tags
                          .map((t) => Chip(
                                label: Text(t.name),
                                visualDensity: VisualDensity.compact,
                              ))
                          .toList(),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildTrackList() {
    final widgets = <Widget>[];
    void addNodes(List<TrackNode> nodes, String prefix) {
      for (final node in nodes) {
        if (node.isFolder) {
          widgets.add(ListTile(
            title: Text('$prefix${node.title}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            leading: const Icon(Icons.folder),
          ));
          addNodes(node.children, '$prefix  ');
        } else if (node.isAudio) {
          final audios = _audios;
          final index = audios.indexWhere((a) => a.hash == node.hash);
          final progress = _progress[node.hash];
          final downloaded = _downloaded[node.hash] == true;
          widgets.add(ListTile(
            leading: Icon(
              downloaded ? Icons.download_done : Icons.audiotrack,
              color: downloaded
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
            title: Text('$prefix${node.title}'),
            subtitle: progress != null
                ? LinearProgressIndicator(
                    value: progress < 0 ? null : progress)
                : null,
            trailing: IconButton(
              icon: const Icon(Icons.download),
              tooltip: 'Unduh track ini',
              onPressed: progress != null ? null : () => _downloadTrack(node),
            ),
            onTap: () => _playAt(index),
          ));
        }
      }
    }

    addNodes(_roots, '');
    return widgets;
  }
}
