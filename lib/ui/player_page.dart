import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../app_deps.dart';
import '../models/work.dart';
import '../subtitle/offline_translator.dart';
import '../subtitle/subtitle.dart';

/// Mini player di bawah (dipakai Beranda + Detail).
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.deps});
  final AppDeps deps;

  @override
  Widget build(BuildContext context) {
    final player = deps.player;
    final current = player.current;
    if (current == null) return const SizedBox.shrink();
    return Material(
      elevation: 4,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PlayerPage(deps: deps, work: current.work),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: CachedNetworkImage(
                  imageUrl: deps.api.coverUrl(current.work.idPadded),
                  width: 44,
                  height: 44,
                  fit: BoxFit.cover,
                  errorWidget: (context, url, error) =>
                      const Icon(Icons.audiotrack),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      current.track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      current.work.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              StreamBuilder<PlayerState>(
                stream: player.playerStateStream,
                builder: (context, snapshot) {
                  final playing = snapshot.data?.playing ?? false;
                  return IconButton(
                    icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                    onPressed: () => player.togglePlayPause(),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Player penuh: cover besar, kontrol, kecepatan, sleep timer,
/// subtitle live sinkron + terjemahan JP -> ID.
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.deps, required this.work});
  final AppDeps deps;
  final Work work;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  List<SubtitleLine> _lines = [];
  List<String> _translated = [];
  bool _subtitleLoading = false;
  String? _subtitleError;
  String _subtitleName = '';
  int _loadedForIndex = -1;
  bool _translating = false;
  bool _offlineModelsMissing = false;
  double _speed = 1.0;

  AppDeps get deps => widget.deps;

  @override
  void initState() {
    super.initState();
    _maybeLoadSubtitle();
  }

  String _streamUrlFor(dynamic item) {
    // item adalah QueueItem; hindari import sirkular dengan dynamic.
    try {
      final track = item.track as TrackNode;
      return deps.streamUrlFor(track.mediaStreamUrl, track.hash);
    } catch (_) {
      return '';
    }
  }

  Future<void> _maybeLoadSubtitle() async {
    final current = deps.player.current;
    if (current == null) return;
    final idx = deps.player.currentIndex;
    if (idx == _loadedForIndex && _lines.isNotEmpty) return;
    _loadedForIndex = idx;
    setState(() {
      _subtitleLoading = true;
      _subtitleError = null;
      _lines = [];
      _translated = [];
      _offlineModelsMissing = false;
    });
    try {
      // 1) Cari node subtitle di pohon track karya ini.
      final roots = await deps.api.getTracks(current.work.id);
      TrackNode? subNode;
      for (final root in roots) {
        subNode ??= root.subtitleFor(current.track);
      }
      // 2) Kalau tidak ada di pohon, coba check-lrc.
      String? text;
      String ext = '.lrc';
      if (subNode != null) {
        ext = subNode.extension;
        _subtitleName = subNode.title;
        text = await deps.api.fetchText(subNode);
      } else {
        final hash = await deps.api.checkLrc(current.track.hash);
        if (hash != null) {
          _subtitleName = 'subtitle.lrc';
          text = await deps.api.fetchText(
            TrackNode(type: 'text', title: 'subtitle.lrc', hash: hash),
          );
        }
      }
      if (!mounted) return;
      if (text == null || text.trim().isEmpty) {
        setState(() {
          _subtitleLoading = false;
          _subtitleError = 'Karya/track ini tidak punya subtitle.';
        });
        return;
      }
      final lines = parseSubtitle(text, ext);
      setState(() {
        _lines = lines;
        _translated = List<String>.filled(lines.length, '');
        _subtitleLoading = false;
      });
      await _translateLines(lines);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _subtitleLoading = false;
        _subtitleError = 'Gagal memuat subtitle: $e';
      });
    }
  }

  /// Terjemahkan baris subtitle sesuai mode di Pengaturan.
  /// - Gemini: butuh kunci API (perilaku lama, tidak berubah).
  /// - Offline (ML Kit): tanpa kunci, tanpa internet — tapi model harus
  ///   sudah diunduh; kalau belum, tampilkan petunjuk, jangan crash,
  ///   subtitle tetap Jepang apa adanya.
  /// - Otomatis: Gemini kalau ada kunci, kalau tidak ada kunci Offline.
  /// Cache terjemahan dipakai ulang; entri Offline dipisah dengan
  /// awalan 'offline|' supaya tidak tercampur hasil Gemini.
  Future<void> _translateLines(List<SubtitleLine> lines) async {
    if (!deps.store.translateEnabled) return;
    final mode = parseTranslationMode(deps.store.translationMode);
    final key = deps.store.geminiKey;
    final useOffline = useOfflineTranslator(
      mode: mode,
      hasGeminiKey: key.trim().isNotEmpty,
    );
    if (!useOffline && key.trim().isEmpty) return;
    if (useOffline && !await deps.offlineTranslator.checkModels()) {
      if (mounted) {
        setState(() => _offlineModelsMissing = true);
      }
      return;
    }
    setState(() => _translating = true);
    final cache = deps.store.translationCache;
    var changed = false;
    const batchSize = 20;
    for (var start = 0; start < lines.length; start += batchSize) {
      final end = (start + batchSize).clamp(0, lines.length);
      final batch = lines.sublist(start, end);
      final toTranslate = <int>[];
      final texts = <String>[];
      for (var i = 0; i < batch.length; i++) {
        final ctx = _cacheContext(lines, start + i, useOffline);
        final cached = cache.get(batch[i].text, ctx);
        if (cached != null) {
          _translated[start + i] = cached;
        } else {
          toTranslate.add(start + i);
          texts.add(batch[i].text);
        }
      }
      if (texts.isNotEmpty) {
        final List<String> result;
        if (useOffline) {
          result = await deps.offlineTranslator.translateBatch(texts) ??
              texts;
        } else {
          final before = start > 0
              ? lines
                  .sublist((start - 3).clamp(0, start), start)
                  .map((e) => e.text)
                  .toList()
              : <String>[];
          final after = end < lines.length
              ? lines
                  .sublist(end, (end + 3).clamp(0, lines.length))
                  .map((e) => e.text)
                  .toList()
              : <String>[];
          result = await deps.translator.translateBatch(
            texts,
            key,
            contextBefore: before,
            contextAfter: after,
          );
        }
        for (var i = 0; i < toTranslate.length; i++) {
          final idx = toTranslate[i];
          final ctx = _cacheContext(lines, idx, useOffline);
          _translated[idx] = result[i];
          cache.put(lines[idx].text, ctx, result[i]);
          changed = true;
        }
      }
      if (mounted) setState(() {});
    }
    if (changed) await deps.store.saveTranslationCache(cache);
    if (mounted) setState(() => _translating = false);
  }

  String _cacheContext(List<SubtitleLine> lines, int idx, bool offline) {
    final ctx = _contextFor(lines, idx);
    return offline ? 'offline|$ctx' : ctx;
  }

  String _contextFor(List<SubtitleLine> lines, int idx) {
    final before = idx > 0 ? lines[idx - 1].text : '';
    final after = idx + 1 < lines.length ? lines[idx + 1].text : '';
    return '$before|$after';
  }

  String _format(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final h = d.inHours;
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  Future<void> _next() async {
    await deps.player.next(
      streamUrlFor: (item) => _streamUrlFor(item),
    );
    _loadedForIndex = -1;
    await _maybeLoadSubtitle();
  }

  Future<void> _previous() async {
    await deps.player.previous(
      streamUrlFor: (item) => _streamUrlFor(item),
    );
    _loadedForIndex = -1;
    await _maybeLoadSubtitle();
  }

  @override
  Widget build(BuildContext context) {
    final player = deps.player;
    final current = player.current;
    if (current == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Player')),
        body: const Center(child: Text('Belum ada track yang diputar.')),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(current.work.title, maxLines: 1),
        actions: [
          PopupMenuButton<double>(
            icon: const Icon(Icons.speed),
            tooltip: 'Kecepatan',
            onSelected: (v) async {
              await player.setSpeed(v);
              setState(() => _speed = v);
            },
            itemBuilder: (_) => [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
                .map((v) => PopupMenuItem(
                      value: v,
                      child: Text('${v}x${v == _speed ? ' ✓' : ''}'),
                    ))
                .toList(),
          ),
          PopupMenuButton<int>(
            icon: const Icon(Icons.bedtime),
            tooltip: 'Sleep timer',
            onSelected: (minutes) async {
              if (minutes == 0) {
                player.cancelSleepTimer();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Sleep timer dimatikan')),
                  );
                }
                return;
              }
              await player.setSleepTimer(Duration(minutes: minutes), () {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Sleep timer selesai')),
                  );
                }
              });
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Berhenti dalam $minutes menit')),
                );
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 15, child: Text('15 menit')),
              PopupMenuItem(value: 30, child: Text('30 menit')),
              PopupMenuItem(value: 60, child: Text('60 menit')),
              PopupMenuItem(value: 0, child: Text('Matikan')),
            ],
          ),
        ],
      ),
      body: StreamBuilder<Duration>(
        stream: player.positionStream,
        builder: (context, snapshot) {
          final position = snapshot.data ?? Duration.zero;
          // Track berganti? Muat ulang subtitle.
          if (player.currentIndex != _loadedForIndex &&
              player.currentIndex >= 0) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _maybeLoadSubtitle();
            });
          }
          final duration = player.duration ?? Duration.zero;
          final offset =
              Duration(milliseconds: deps.store.subtitleOffsetMs);
          final adjusted = position + offset;
          final currentLine = _lines.isEmpty
              ? null
              : lineAt(_lines, adjusted);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: CachedNetworkImage(
                    imageUrl: deps.api.coverUrl(current.work.idPadded),
                    width: 240,
                    height: 240,
                    fit: BoxFit.cover,
                    errorWidget: (context, url, error) =>
                        const Icon(Icons.broken_image, size: 64),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                current.track.title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(
                current.work.title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Slider(
                value: duration.inMilliseconds > 0
                    ? position.inMilliseconds
                        .clamp(0, duration.inMilliseconds)
                        .toDouble()
                    : 0,
                max: duration.inMilliseconds > 0
                    ? duration.inMilliseconds.toDouble()
                    : 1,
                onChanged: (v) =>
                    player.seek(Duration(milliseconds: v.toInt())),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_format(position)),
                  Text(_format(duration)),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    icon: const Icon(Icons.skip_previous, size: 36),
                    onPressed: _previous,
                  ),
                  StreamBuilder<PlayerState>(
                    stream: player.playerStateStream,
                    builder: (context, snap) {
                      final playing = snap.data?.playing ?? false;
                      return IconButton(
                        icon: Icon(
                          playing ? Icons.pause_circle : Icons.play_circle,
                          size: 64,
                        ),
                        onPressed: () => player.togglePlayPause(),
                      );
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.skip_next, size: 36),
                    onPressed: _next,
                  ),
                ],
              ),
              Text(
                'Kecepatan ${_speed}x'
                '${player.hasSleepTimer ? ' • Sleep timer aktif' : ''}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              const Divider(),
              _buildSubtitleSection(currentLine, adjusted),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSubtitleSection(SubtitleLine? currentLine, Duration position) {
    final title = Row(
      children: [
        const Icon(Icons.subtitles),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            _subtitleName.isEmpty ? 'Subtitle' : 'Subtitle: $_subtitleName',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        if (_translating)
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
      ],
    );
    if (_subtitleLoading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          const SizedBox(height: 12),
          const Center(child: CircularProgressIndicator()),
        ],
      );
    }
    if (_subtitleError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          const SizedBox(height: 8),
          Text(_subtitleError!),
          if (_offlineModelsMissing)
            const Text(
              'Model terjemahan offline belum diunduh. Buka Pengaturan → '
              'Terjemahan offline → Unduh model.',
            )
          else if (deps.store.geminiKey.trim().isEmpty)
            const Text(
              'Tips: isi kunci Gemini di Pengaturan untuk mengaktifkan terjemahan, '
              'atau pilih mode Offline dan unduh modelnya.',
            ),
        ],
      );
    }
    if (_lines.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [title, const Text('Tidak ada subtitle.')],
      );
    }
    final currentIndex =
        currentLine == null ? -1 : _lines.indexOf(currentLine);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title,
        if (_offlineModelsMissing)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Model terjemahan offline belum diunduh — buka Pengaturan → '
              'Terjemahan offline → Unduh model. Subtitle tampil Jepang dulu.',
            ),
          ),
        if (currentLine != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  currentLine.text,
                  style: TextStyle(
                    fontSize: deps.store.subtitleSize,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (currentIndex >= 0 &&
                    _translated[currentIndex].isNotEmpty &&
                    _translated[currentIndex] != currentLine.text)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _translated[currentIndex],
                      style: TextStyle(fontSize: deps.store.subtitleSize),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        const Text('Semua baris (ketuk untuk loncat):'),
        const SizedBox(height: 8),
        ...List.generate(_lines.length, (i) {
          final line = _lines[i];
          final isCurrent = i == currentIndex;
          return ListTile(
            tileColor: isCurrent
                ? Theme.of(context)
                    .colorScheme
                    .primaryContainer
                    .withValues(alpha: 0.5)
                : null,
            title: Text(line.text),
            subtitle: _translated[i].isNotEmpty && _translated[i] != line.text
                ? Text(_translated[i])
                : null,
            leading: Text(
              _format(line.start),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            onTap: () => deps.player.seek(line.start),
          );
        }),
      ],
    );
  }
}
