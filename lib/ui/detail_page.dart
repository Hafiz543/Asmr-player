// Detail karya ala web: bar "‹ Kembali", header cover + chip metadata,
// tombol favorit pill, "Putar semua" + "Unduh semua", daftar track
// per folder, tombol + (tambah ke playlist), file non-audio.
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/library.dart';
import '../models/work.dart';
import '../player/player_service.dart';
import 'format.dart';
import 'player_page.dart';
import 'playlists_tab.dart';
import 'theme.dart';
import 'widgets.dart';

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
  String? _downloadStatus;
  Timer? _statusTimer;

  AppDeps get deps => widget.deps;
  Work get work => widget.work;

  @override
  void initState() {
    super.initState();
    _isFav = deps.store.isFavorite(work.id);
    _load();
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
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

  List<TrackNode> get _audios => _roots.expand((r) => r.allAudio).toList();

  Future<void> _playAt(int index) async {
    final audios = _audios;
    if (audios.isEmpty || index < 0 || index >= audios.length) return;
    final items = audios.map((t) => QueueItem(work: work, track: t)).toList();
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

  void _showDownloadStatus(String msg) {
    _statusTimer?.cancel();
    setState(() => _downloadStatus = msg);
    _statusTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _downloadStatus = null);
    });
  }

  Future<bool> _downloadTrack(TrackNode track) async {
    setState(() => _progress[track.hash] = 0);
    try {
      final file = await deps.downloads.downloadTrack(
        work,
        track,
        onProgress: (p) {
          if (mounted) setState(() => _progress[track.hash] = p);
        },
      );
      var size = 0;
      try {
        size = await file.length();
      } catch (_) {}
      await deps.store.recordDownload(
        DownloadRecord(
          workId: work.id,
          workTitle: work.title,
          trackHash: track.hash,
          trackTitle: track.title,
          fileName: file.path.split('/').last,
          sizeBytes: size,
          savedAt: DateTime.now(),
        ),
      );
      if (!mounted) return true;
      setState(() {
        _downloaded[track.hash] = true;
        _progress.remove(track.hash);
      });
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _progress.remove(track.hash));
      return false;
    }
  }

  Future<void> _downloadAll() async {
    final audios = _audios;
    var done = 0;
    var failed = 0;
    for (var i = 0; i < audios.length; i++) {
      final t = audios[i];
      if (_downloaded[t.hash] == true) {
        done++;
        continue;
      }
      _showDownloadStatus(
        'Mengunduh track ${i + 1} dari ${audios.length}…',
      );
      final ok = await _downloadTrack(t);
      if (ok) {
        done++;
      } else {
        failed++;
      }
    }
    if (!mounted) return;
    _showDownloadStatus(
      failed > 0
          ? 'Selesai: $done track terunduh, $failed gagal.'
          : 'Selesai: $done track terunduh.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasSub = _roots.expand((r) => r.allSubtitles).isNotEmpty;
    return Scaffold(
      backgroundColor: WebColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 768),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
                children: [
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.chevron_left, color: WebColors.dim),
                        Text(
                          'Kembali',
                          style: bodyStyle(size: 14, color: WebColors.dim),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildHeader(hasSub),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Daftar track',
                          style: soraStyle(size: 16, weight: FontWeight.bold),
                        ),
                      ),
                      FilledButton(
                        style: pinkPillStyle(),
                        onPressed: _audios.isEmpty ? null : () => _playAt(0),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.play_arrow, size: 16),
                            SizedBox(width: 4),
                            Text('Putar semua'),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: surfacePillStyle(),
                        onPressed: _audios.isEmpty ? null : _downloadAll,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.download, size: 16),
                            SizedBox(width: 4),
                            Text('Unduh semua'),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_downloadStatus != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _downloadStatus!,
                      style: bodyStyle(size: 14, color: WebColors.dim),
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Column(
                        children: [
                          CircularProgressIndicator(
                            color: WebColors.accent,
                          ),
                          SizedBox(height: 12),
                          Text(
                            'Memuat daftar file…',
                            style: TextStyle(
                              color: WebColors.dim,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (_error != null)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          pinkButton('Coba lagi', _load),
                        ],
                      ),
                    )
                  else if (_audios.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Work ini tidak punya track audio yang bisa diputar.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: WebColors.dim,
                          fontSize: 14,
                        ),
                      ),
                    )
                  else
                    ..._buildTrackList(),
                    ],
                  ),
                ),
              ),
            ),
            MiniPlayer(deps: deps),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(bool hasSub) {
    final chips = <String>[
      work.rjCode,
      if (hasSub) 'Bersubtitle',
      if (work.release != null) 'Rilis ${work.release}',
      if (work.dlCount != null) '${formatIdNumber(work.dlCount!)} unduhan',
      if (work.rateAverage != null)
        '★ ${work.rateAverage!.toStringAsFixed(2)} (${work.reviewCount ?? 0})',
      if (work.price != null) '¥${formatIdNumber(work.price!)}',
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final coverSize = constraints.maxWidth >= 600 ? 176.0 : 128.0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                coverImage(
                  deps.api.coverUrl(work.idPadded),
                  size: coverSize,
                  radius: 14,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        work.title,
                        style: soraStyle(
                          size: constraints.maxWidth >= 600 ? 24 : 18,
                          weight: FontWeight.bold,
                        ),
                      ),
                      if (work.circle != null)
                        Text(
                          work.circle!.name,
                          style: bodyStyle(size: 14, color: WebColors.dim),
                        ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: chips.map(metaChip).toList(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (work.vas.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Pengisi suara: ${work.vas.map((v) => v.name).join(', ')}',
                style: bodyStyle(size: 12, color: WebColors.dim),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              style: _isFav ? pinkPillStyle() : surfacePillStyle(),
              onPressed: () async {
                final next = !_isFav;
                await deps.store.setFavorite(work, next);
                if (mounted) setState(() => _isFav = next);
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _isFav ? Icons.favorite : Icons.favorite_border,
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Text(_isFav ? 'Favorit' : 'Tambah ke favorit'),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _buildTrackList() {
    final widgets = <Widget>[];
    void addNodes(List<TrackNode> nodes, {int depth = 0}) {
      for (final node in nodes) {
        if (node.isFolder) {
          widgets.add(
            Padding(
              padding: EdgeInsets.only(
                left: depth * 12,
                top: 12,
                bottom: 6,
              ),
              child: Row(
                children: [
                  const Icon(Icons.folder, size: 16, color: WebColors.dim),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      node.title.toUpperCase(),
                      style: bodyStyle(
                        size: 12,
                        weight: FontWeight.w600,
                        color: WebColors.dim,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
          addNodes(node.children, depth: depth + 1);
        } else if (node.isAudio) {
          final audios = _audios;
          final index = audios.indexWhere((a) => a.hash == node.hash);
          final progress = _progress[node.hash];
          final downloaded = _downloaded[node.hash] == true;
          final playing = deps.player.current?.track.hash == node.hash;
          widgets.add(
            Padding(
              padding: EdgeInsets.only(left: depth * 12, bottom: 8),
              child: Container(
                decoration: BoxDecoration(
                  color: playing ? WebColors.surface2 : WebColors.surface,
                  border: Border.all(
                    color: playing ? WebColors.accent : WebColors.border,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 6),
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: playing
                            ? WebColors.accent
                            : WebColors.surface2,
                        shape: BoxShape.circle,
                      ),
                      child: progress != null
                          ? const Padding(
                              padding: EdgeInsets.all(9),
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : IconButton(
                              icon: Icon(
                                playing
                                    ? Icons.pause
                                    : Icons.play_arrow,
                                size: 20,
                              ),
                              color: Colors.white,
                              padding: EdgeInsets.zero,
                              onPressed: () => _playAt(index),
                            ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: () => _playAt(index),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                node.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: bodyStyle(
                                  size: 14,
                                  weight: FontWeight.w500,
                                ),
                              ),
                              Row(
                                children: [
                                  if (downloaded)
                                    const Padding(
                                      padding: EdgeInsets.only(right: 4),
                                      child: Icon(
                                        Icons.download_done,
                                        size: 13,
                                        color: WebColors.accentDim,
                                      ),
                                    ),
                                  Text(
                                    'ketuk untuk memutar',
                                    style: bodyStyle(
                                      size: 12,
                                      color: WebColors.dim,
                                    ),
                                  ),
                                ],
                              ),
                              if (progress != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: LinearProgressIndicator(
                                    value: progress < 0 ? null : progress,
                                    backgroundColor: WebColors.surface2,
                                    valueColor:
                                        const AlwaysStoppedAnimation<Color>(
                                      WebColors.accent,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.download, size: 20),
                      color: WebColors.dim,
                      tooltip: 'Unduh track ini',
                      onPressed: progress != null
                          ? null
                          : () async {
                              final ok = await _downloadTrack(node);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? 'Terunduh: ${node.title}'
                                          : 'Gagal mengunduh: ${node.title}',
                                    ),
                                  ),
                                );
                              }
                            },
                    ),
                    IconButton(
                      icon: const Icon(Icons.add, size: 20),
                      color: WebColors.dim,
                      tooltip: 'Tambah ke playlist',
                      onPressed: () => showAddToPlaylistSheet(
                        context,
                        deps,
                        work,
                        node,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        } else {
          // File non-audio: gambar / subtitle / lainnya.
          widgets.add(
            Padding(
              padding: EdgeInsets.only(left: depth * 12, bottom: 4),
              child: Row(
                children: [
                  Icon(
                    node.isSubtitle
                        ? Icons.closed_caption
                        : node.type == 'image'
                            ? Icons.image
                            : Icons.insert_drive_file,
                    size: 15,
                    color: WebColors.dim,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      node.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: bodyStyle(size: 12, color: WebColors.dim),
                    ),
                  ),
                  if (node.isSubtitle)
                    const Text(
                      'Subtitle',
                      style: TextStyle(
                        color: WebColors.accentDim,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
          );
        }
      }
    }

    addNodes(_roots);
    return widgets;
  }
}
