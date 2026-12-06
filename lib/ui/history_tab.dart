// Tab Riwayat ala web: "<n> riwayat putar" + "Hapus semua", tiap
// entri ada cover, progress bar, meta posisi/durasi + tanggal, tombol
// resume (putar dari posisi tersimpan) dan hapus.
import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/library.dart';
import '../models/work.dart';
import '../player/player_service.dart';
import 'detail_page.dart';
import 'format.dart';
import 'player_page.dart';
import 'theme.dart';
import 'widgets.dart';

class HistoryTab extends StatefulWidget {
  const HistoryTab({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  String? _resumingKey;

  AppDeps get deps => widget.deps;

  Future<void> _resume(HistoryEntry entry) async {
    setState(() => _resumingKey = entry.key);
    try {
      final work = Work(id: entry.workId, title: entry.workTitle);
      // Kalau file-nya sudah diunduh, putar lokal tanpa butuh internet
      // sama sekali (tidak perlu fetch pohon track dari server).
      final localTrack = TrackNode(
        type: 'audio',
        title: entry.trackTitle,
        hash: entry.trackHash,
      );
      if (await deps.downloads.isDownloaded(work, localTrack)) {
        final file = await deps.downloads.localFile(work, localTrack);
        await deps.player.playQueue(
          [QueueItem(work: work, track: localTrack)],
          0,
          streamUrlFor: (_) => '',
          localPathFor: (_) => file.path,
        );
        if (entry.positionMs > 0) {
          await deps.player.seek(Duration(milliseconds: entry.positionMs));
        }
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PlayerPage(deps: deps, work: work),
          ),
        );
        return;
      }
      final roots = await deps.api.getTracks(entry.workId);
      final audios = roots.expand((r) => r.allAudio).toList();
      final idx = audios.indexWhere((a) => a.hash == entry.trackHash);
      if (audios.isEmpty || idx < 0) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Track riwayat ini tidak ditemukan lagi.'),
            ),
          );
        }
        return;
      }
      final items =
          audios.map((t) => QueueItem(work: work, track: t)).toList();
      final localPaths = <String, String>{};
      for (final t in audios) {
        final file = await deps.downloads.localFile(work, t);
        if (await file.exists()) localPaths[t.hash] = file.path;
      }
      await deps.player.playQueue(
        items,
        idx,
        streamUrlFor: (item) => deps.streamUrlFor(
          item.track.mediaStreamUrl,
          item.track.hash,
        ),
        localPathFor: (item) => localPaths[item.track.hash],
      );
      if (entry.positionMs > 0) {
        await deps.player.seek(Duration(milliseconds: entry.positionMs));
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PlayerPage(deps: deps, work: work),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal melanjutkan: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _resumingKey = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: deps.store,
      builder: (context, _) {
        final entries = deps.store.historyEntries;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 160),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${entries.length} riwayat putar',
                    style: bodyStyle(size: 14, color: WebColors.dim),
                  ),
                ),
                if (entries.isNotEmpty)
                  GestureDetector(
                    onTap: () => deps.store.clearHistoryEntries(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: WebColors.surface,
                        border: Border.all(color: WebColors.border),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        'Hapus semua',
                        style: TextStyle(fontSize: 12, color: WebColors.dim),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text(
                  'Belum ada riwayat. Work yang kamu putar akan muncul di '
                  'sini dengan posisi terakhirnya.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: WebColors.dim, fontSize: 14),
                ),
              )
            else
              ...entries.map((e) => _entryRow(e)),
          ],
        );
      },
    );
  }

  Widget _entryRow(HistoryEntry e) {
    final progress = e.durationMs > 0
        ? (e.positionMs / e.durationMs).clamp(0.0, 1.0)
        : 0.0;
    final resuming = _resumingKey == e.key;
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
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: () async {
                try {
                  final work = await deps.api.getWork(e.workId);
                  if (!mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DetailPage(deps: deps, work: work),
                    ),
                  );
                } catch (err) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Tidak ada internet — buka karya butuh internet. '
                          'File unduhan bisa diputar offline dari tab Unduhan.',
                        ),
                      ),
                    );
                  }
                }
              },
              child: coverImage(
                deps.api.coverUrl(e.workId.toString().padLeft(8, '0')),
                size: 48,
                radius: 8,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.trackTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: soraStyle(size: 14, weight: FontWeight.w600),
                  ),
                  Text(
                    e.workTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: bodyStyle(size: 12, color: WebColors.dim),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 4,
                      backgroundColor: WebColors.surface2,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        WebColors.accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${formatDuration(Duration(milliseconds: e.positionMs))} / '
                    '${formatDuration(Duration(milliseconds: e.durationMs))} · '
                    '${formatIdDateTime(e.savedAt)}',
                    style: bodyStyle(size: 11, color: WebColors.dim),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: WebColors.accent,
                shape: BoxShape.circle,
              ),
              child: resuming
                  ? const Padding(
                      padding: EdgeInsets.all(11),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : IconButton(
                      icon: const Icon(Icons.play_arrow, size: 20),
                      color: Colors.white,
                      padding: EdgeInsets.zero,
                      tooltip: 'Lanjutkan',
                      onPressed: () => _resume(e),
                    ),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 18),
              color: WebColors.dim,
              tooltip: 'Hapus',
              onPressed: () => deps.store.removeHistoryEntry(e.key),
            ),
          ],
        ),
      ),
    );
  }
}
