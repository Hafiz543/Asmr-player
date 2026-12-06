// Tab Playlist ala web: form buat playlist, daftar playlist, detail
// playlist (putar berurutan, rename, hapus), dan bottom sheet
// "Tambah ke playlist" dari halaman detail.
import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/library.dart';
import '../models/work.dart';
import '../player/player_service.dart';
import 'format.dart';
import 'player_page.dart';
import 'theme.dart';
import 'widgets.dart';

class PlaylistsTab extends StatefulWidget {
  const PlaylistsTab({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<PlaylistsTab> createState() => _PlaylistsTabState();
}

class _PlaylistsTabState extends State<PlaylistsTab> {
  final _nameController = TextEditingController();
  bool _creating = false;

  AppDeps get deps => widget.deps;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    setState(() => _creating = true);
    await deps.store.createPlaylist(name);
    _nameController.clear();
    if (mounted) setState(() => _creating = false);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: deps.store,
      builder: (context, _) {
        final playlists = deps.store.playlists;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 160),
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _nameController,
                    maxLength: 80,
                    style: bodyStyle(size: 14),
                    decoration: const InputDecoration(
                      hintText: 'Nama playlist baru…',
                      counterText: '',
                    ),
                    onSubmitted: (_) => _create(),
                  ),
                ),
                const SizedBox(width: 8),
                pinkButton('+ Buat', _create, loading: _creating),
              ],
            ),
            const SizedBox(height: 16),
            if (playlists.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text(
                  'Belum ada playlist. Buat playlist pertama di atas, lalu '
                  'tambahkan track dari halaman detail work.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: WebColors.dim, fontSize: 14),
                ),
              )
            else
              ...playlists.map((pl) => _playlistRow(pl)),
          ],
        );
      },
    );
  }

  Widget _playlistRow(Playlist pl) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PlaylistDetailPage(deps: deps, playlist: pl),
          ),
        ),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: WebColors.surface,
            border: Border.all(color: WebColors.border),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: WebColors.surface2,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.queue_music,
                  color: WebColors.accentDim,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pl.name,
                      style: soraStyle(size: 14, weight: FontWeight.w600),
                    ),
                    Text(
                      '${pl.tracks.length} track',
                      style: bodyStyle(size: 12, color: WebColors.dim),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: WebColors.dim),
            ],
          ),
        ),
      ),
    );
  }
}

/// Detail satu playlist.
class PlaylistDetailPage extends StatefulWidget {
  const PlaylistDetailPage({
    super.key,
    required this.deps,
    required this.playlist,
  });
  final AppDeps deps;
  final Playlist playlist;

  @override
  State<PlaylistDetailPage> createState() => _PlaylistDetailPageState();
}

class _PlaylistDetailPageState extends State<PlaylistDetailPage> {
  bool _confirmDelete = false;
  bool _preparing = false;
  String? _error;
  final _renameController = TextEditingController();
  bool _renaming = false;

  AppDeps get deps => widget.deps;

  Playlist get _current {
    final list = deps.store.playlists;
    return list.firstWhere(
      (p) => p.id == widget.playlist.id,
      orElse: () => widget.playlist,
    );
  }

  @override
  void dispose() {
    _renameController.dispose();
    super.dispose();
  }

  Future<void> _playAll() async {
    final pl = _current;
    if (pl.tracks.isEmpty) return;
    setState(() {
      _preparing = true;
      _error = null;
    });
    try {
      final items = <QueueItem>[];
      final localPaths = <String, String>{};
      for (final t in pl.tracks) {
        // Butuh pohon track karya untuk URL stream + file lokal.
        final roots = await deps.api.getTracks(t.workId);
        final audios = roots.expand((r) => r.allAudio).toList();
        final node = audios.firstWhere(
          (a) => a.hash == t.trackHash,
          orElse: () => audios.isNotEmpty
              ? audios.first
              : TrackNode(type: 'audio', title: t.trackTitle, hash: t.trackHash),
        );
        final work = Work(id: t.workId, title: t.workTitle);
        items.add(QueueItem(work: work, track: node));
        final file = await deps.downloads.localFile(work, node);
        if (await file.exists()) localPaths[node.hash] = file.path;
      }
      if (items.isEmpty) {
        setState(() {
          _preparing = false;
          _error = 'Tidak ada track yang bisa diputar.';
        });
        return;
      }
      await deps.player.playQueue(
        items,
        0,
        streamUrlFor: (item) => deps.streamUrlFor(
          item.track.mediaStreamUrl,
          item.track.hash,
        ),
        localPathFor: (item) => localPaths[item.track.hash],
      );
      if (!mounted) return;
      setState(() => _preparing = false);
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PlayerPage(deps: deps, work: items.first.work),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _preparing = false;
        _error = 'Gagal memutar playlist: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: deps.store,
      builder: (context, _) {
        final pl = _current;
        final totalMs = pl.tracks.fold<int>(
          0,
          (sum, t) => sum + (t.durationMs ?? 0),
        );
        return Scaffold(
          backgroundColor: WebColors.bg,
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.chevron_left,
                              color: WebColors.dim,
                            ),
                            Text(
                              'Playlist',
                              style: bodyStyle(size: 14, color: WebColors.dim),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pl.name,
                                  style: soraStyle(
                                    size: 20,
                                    weight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  '${pl.tracks.length} track'
                                  '${totalMs > 0 ? ' · ${formatDuration(Duration(milliseconds: totalMs))}' : ''}',
                                  style: bodyStyle(
                                    size: 12,
                                    color: WebColors.dim,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit, size: 20),
                            color: WebColors.dim,
                            tooltip: 'Ganti nama',
                            onPressed: () => setState(() {
                              _renaming = !_renaming;
                              _renameController.text = pl.name;
                            }),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete, size: 20),
                            color: WebColors.dim,
                            tooltip: 'Hapus playlist',
                            onPressed: () =>
                                setState(() => _confirmDelete = true),
                          ),
                        ],
                      ),
                      if (_renaming) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _renameController,
                                maxLength: 80,
                                style: bodyStyle(size: 14),
                                decoration: const InputDecoration(
                                  hintText: 'Nama baru…',
                                  counterText: '',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            pinkButton('Simpan', () async {
                              await deps.store.renamePlaylist(
                                pl.id,
                                _renameController.text.trim(),
                              );
                              if (mounted) {
                                setState(() => _renaming = false);
                              }
                            }),
                          ],
                        ),
                      ],
                      if (_confirmDelete) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            pinkButton('Hapus?', () async {
                              await deps.store.deletePlaylist(pl.id);
                              if (context.mounted) Navigator.of(context).pop();
                            }),
                            const SizedBox(width: 8),
                            IconButton(
                              icon: const Icon(Icons.close),
                              color: WebColors.dim,
                              onPressed: () =>
                                  setState(() => _confirmDelete = false),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 16),
                      if (pl.tracks.isNotEmpty)
                        pinkButton(
                          'Putar semua berurutan',
                          _playAll,
                          loading: _preparing,
                        ),
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _error!,
                          style: const TextStyle(
                            color: WebColors.accentDim,
                            fontSize: 12,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      if (pl.tracks.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 16),
                          child: Text(
                            'Playlist ini masih kosong. Tambahkan track dari '
                            'halaman detail work lewat tombol + di tiap track.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: WebColors.dim,
                              fontSize: 14,
                            ),
                          ),
                        )
                      else
                        ...pl.tracks.map((t) => _trackRow(pl, t)),
                    ],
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

  Widget _trackRow(Playlist pl, PlaylistTrack t) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: WebColors.surface,
          border: Border.all(color: WebColors.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(
                color: WebColors.surface2,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                icon: const Icon(Icons.play_arrow, size: 20),
                color: WebColors.text,
                padding: EdgeInsets.zero,
                onPressed: () async {
                  // Putar dari track ini: buka playlist dari posisi ini.
                  final idx =
                      pl.tracks.indexWhere((e) => e.key == t.key);
                  final items = <QueueItem>[];
                  final localPaths = <String, String>{};
                  for (final pt in pl.tracks) {
                    final roots = await deps.api.getTracks(pt.workId);
                    final audios =
                        roots.expand((r) => r.allAudio).toList();
                    final node = audios.firstWhere(
                      (a) => a.hash == pt.trackHash,
                      orElse: () => TrackNode(
                        type: 'audio',
                        title: pt.trackTitle,
                        hash: pt.trackHash,
                      ),
                    );
                    final work = Work(id: pt.workId, title: pt.workTitle);
                    items.add(QueueItem(work: work, track: node));
                    final file = await deps.downloads.localFile(work, node);
                    if (await file.exists()) {
                      localPaths[node.hash] = file.path;
                    }
                  }
                  if (items.isEmpty || !context.mounted) return;
                  await deps.player.playQueue(
                    items,
                    idx.clamp(0, items.length - 1),
                    streamUrlFor: (item) => deps.streamUrlFor(
                      item.track.mediaStreamUrl,
                      item.track.hash,
                    ),
                    localPathFor: (item) => localPaths[item.track.hash],
                  );
                  if (!mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PlayerPage(
                        deps: deps,
                        work: items[idx.clamp(0, items.length - 1)].work,
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.trackTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: bodyStyle(size: 14, weight: FontWeight.w500),
                  ),
                  Text(
                    '${t.workTitle} · RJ${t.workId.toString().padLeft(8, '0')}'
                    '${t.durationMs != null ? ' · ${formatDuration(Duration(milliseconds: t.durationMs!))}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: bodyStyle(size: 12, color: WebColors.dim),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 18),
              color: WebColors.dim,
              tooltip: 'Hapus dari playlist',
              onPressed: () =>
                  deps.store.removeTrackFromPlaylist(pl.id, t.key),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet "Tambah ke playlist" ala web.
Future<void> showAddToPlaylistSheet(
  BuildContext context,
  AppDeps deps,
  Work work,
  TrackNode track,
) async {
  final added = <String>{};
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: WebColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      final nameController = TextEditingController();
      return StatefulBuilder(
        builder: (context, setSheetState) {
          final playlists = deps.store.playlists;
          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 20,
              bottom: MediaQuery.of(context).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Tambah ke playlist',
                        style: soraStyle(size: 16, weight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      color: WebColors.dim,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                Text(
                  track.title,
                  style: bodyStyle(size: 14, color: WebColors.dim),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 256),
                  child: ListView(
                    shrinkWrap: true,
                    children: playlists.isEmpty
                        ? [
                            const Text(
                              'Belum ada playlist. Buat di bawah.',
                              style: TextStyle(
                                color: WebColors.dim,
                                fontSize: 14,
                              ),
                            ),
                          ]
                        : playlists.map((pl) {
                            final already = pl.tracks.any(
                              (t) =>
                                  t.key == '${work.id}/${track.hash}',
                            );
                            final justAdded = added.contains(pl.id);
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.queue_music,
                                color: WebColors.accentDim,
                              ),
                              title: Text(
                                pl.name,
                                style: bodyStyle(
                                  size: 14,
                                  weight: FontWeight.w500,
                                ),
                              ),
                              subtitle: Text(
                                '${pl.tracks.length} track',
                                style: bodyStyle(
                                  size: 12,
                                  color: WebColors.dim,
                                ),
                              ),
                              trailing: Text(
                                justAdded
                                    ? 'Ditambahkan'
                                    : already
                                        ? 'Sudah ada'
                                        : '',
                                style: const TextStyle(
                                  color: WebColors.accentDim,
                                  fontSize: 12,
                                ),
                              ),
                              onTap: already || justAdded
                                  ? null
                                  : () async {
                                      final ok =
                                          await deps.store.addTrackToPlaylist(
                                        pl.id,
                                        PlaylistTrack(
                                          workId: work.id,
                                          workTitle: work.title,
                                          trackHash: track.hash,
                                          trackTitle: track.title,
                                        ),
                                      );
                                      if (ok) {
                                        setSheetState(
                                          () => added.add(pl.id),
                                        );
                                        await Future.delayed(
                                          const Duration(milliseconds: 450),
                                        );
                                        if (sheetContext.mounted) {
                                          Navigator.of(sheetContext).pop();
                                        }
                                      }
                                    },
                            );
                          }).toList(),
                    ),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: nameController,
                        maxLength: 80,
                        style: bodyStyle(size: 14),
                        decoration: const InputDecoration(
                          hintText: 'Playlist baru…',
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    pinkButton('+ Buat & tambah', () async {
                      final name = nameController.text.trim();
                      if (name.isEmpty) return;
                      final pl = await deps.store.createPlaylist(name);
                      await deps.store.addTrackToPlaylist(
                        pl.id,
                        PlaylistTrack(
                          workId: work.id,
                          workTitle: work.title,
                          trackHash: track.hash,
                          trackTitle: track.title,
                        ),
                      );
                      if (sheetContext.mounted) {
                        Navigator.of(sheetContext).pop();
                      }
                    }),
                  ],
                ),
              ],
            ),
          );
        },
      );
    },
  );
}
