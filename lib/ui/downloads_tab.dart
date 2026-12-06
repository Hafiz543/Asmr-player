// Tab Unduhan (fitur APK, tidak ada di web): daftar file yang sudah
// diunduh ke HP, bisa diputar offline, hapus per item, info total
// ukuran penyimpanan.
import 'dart:io';

import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/library.dart';
import '../models/work.dart';
import '../player/player_service.dart';
import 'format.dart';
import 'player_page.dart';
import 'theme.dart';

class DownloadsTab extends StatefulWidget {
  const DownloadsTab({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<DownloadsTab> createState() => _DownloadsTabState();
}

class _DownloadsTabState extends State<DownloadsTab> {
  List<File> _files = [];
  bool _loading = true;
  int _totalBytes = 0;

  AppDeps get deps => widget.deps;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final files = await deps.downloads.listDownloads();
    var total = 0;
    for (final f in files) {
      try {
        total += await f.length();
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _files = files;
        _totalBytes = total;
        _loading = false;
      });
    }
  }

  DownloadRecord? _recordFor(String fileName) {
    for (final r in deps.store.downloadRecords) {
      if (r.fileName == fileName) return r;
    }
    return null;
  }

  int? _workIdFrom(String fileName) {
    final m = RegExp(r'^(\d+)_').firstMatch(fileName);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: deps.store,
      builder: (context, _) {
        if (_loading) {
          return const Center(
            child: CircularProgressIndicator(color: WebColors.accent),
          );
        }
        return RefreshIndicator(
          onRefresh: _load,
          color: WebColors.accent,
          backgroundColor: WebColors.surface,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 160),
            children: [
              Text(
                _files.isEmpty
                    ? 'Belum ada unduhan.'
                    : '${_files.length} file · total ${formatSize(_totalBytes)}',
                style: bodyStyle(size: 14, color: WebColors.dim),
              ),
              const SizedBox(height: 12),
              if (_files.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Text(
                    'Unduh track dari halaman detail karya, lalu file bisa '
                    'diputar offline dari sini — tanpa internet sama sekali.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: WebColors.dim, fontSize: 14),
                  ),
                )
              else
                ..._files.map((f) => _fileRow(f)),
            ],
          ),
        );
      },
    );
  }

  Widget _fileRow(File file) {
    final name = file.path.split('/').last;
    final rec = _recordFor(name);
    final workId = rec?.workId ?? _workIdFrom(name);
    final title = rec?.trackTitle ?? name;
    final workTitle = rec?.workTitle ??
        (workId != null ? 'RJ${workId.toString().padLeft(8, '0')}' : 'Unduhan');
    var size = rec?.sizeBytes ?? 0;
    try {
      size = file.lengthSync();
    } catch (_) {}
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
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
                Icons.download_done,
                color: WebColors.accentDim,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: soraStyle(size: 14, weight: FontWeight.w600),
                  ),
                  Text(
                    '$workTitle · ${formatSize(size)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: bodyStyle(size: 12, color: WebColors.dim),
                  ),
                ],
              ),
            ),
            Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: WebColors.accent,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                icon: const Icon(Icons.play_arrow, size: 20),
                color: Colors.white,
                padding: EdgeInsets.zero,
                tooltip: 'Putar offline',
                onPressed: () async {
                  final work = Work(
                    id: workId ?? 0,
                    title: workTitle,
                  );
                  final track = TrackNode(
                    type: 'audio',
                    title: title,
                    hash: rec?.trackHash ?? name,
                  );
                  await deps.player.playQueue(
                    [QueueItem(work: work, track: track)],
                    0,
                    streamUrlFor: (_) => '',
                    localPathFor: (_) => file.path,
                  );
                  if (!mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PlayerPage(deps: deps, work: work),
                    ),
                  );
                  await _load();
                },
              ),
            ),
            IconButton(
              icon: const Icon(Icons.delete, size: 20),
              color: WebColors.dim,
              tooltip: 'Hapus file',
              onPressed: () async {
                await file.delete();
                await deps.store.removeDownloadRecord(name);
                await _load();
              },
            ),
          ],
        ),
      ),
    );
  }
}
