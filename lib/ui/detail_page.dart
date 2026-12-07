// Detail karya ala web: bar "‹ Kembali", header cover + chip metadata,
// tombol favorit pill, "Putar semua" + "Unduh semua", daftar track
// per folder, tombol + (tambah ke playlist), file non-audio.
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_deps.dart';
import '../models/library.dart';
import '../models/work.dart';
import '../player/player_service.dart';
import 'format.dart';
import 'gallery_page.dart';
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

  /// Judul track terjemahan (hash -> judul Indonesia, v0.7.0).
  /// Diisi sekali setelah track dimuat; judul asli tetap ditampilkan
  /// sebagai sub-baris di bawahnya.
  final Map<String, String> _translatedTitles = {};

  /// Judul karya terjemahan (v0.9.3, item 3): pipeline yang sama
  /// dengan judul track; tampil sebagai baris utama, judul asli
  /// sebagai sub-baris.
  String? _translatedWorkTitle;

  /// Romaji nama VA (nama asli -> romaji, v0.9.3, item 8): kana
  /// otomatis, kanji lewat Gemini + cache. Nama kanji tanpa romaji
  /// tidak ada di peta ini — tampil kanji saja.
  final Map<String, String> _vaRomaji = {};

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
      await _translateTitles();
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

  /// Terjemahkan judul track + judul karya ke Indonesia (v0.7.0,
  /// sekali per halaman, hasilnya di-cache di AppDeps). Judul yang
  /// tidak mengandung huruf Jepang/Cina tidak diterjemahkan. Kalau
  /// mesin tidak siap (model offline belum diunduh & tanpa kunci
  /// Gemini), judul tetap Jepang — halaman tidak pernah gagal
  /// karena ini.
  ///
  /// v0.9.3: judul karya ikut diterjemahkan lewat pipeline yang sama
  /// (item 3), dan romaji nama VA diselesaikan di sini (item 8).
  Future<void> _translateTitles() async {
    if (deps.store.translateTrackTitles) {
      // Judul karya (item 3): pipeline yang sama dengan judul track.
      try {
        final translatedWork =
            await deps.translateTrackTitles([work.title]);
        final t = translatedWork[work.title];
        if (mounted && t != null && t.isNotEmpty && t != work.title) {
          setState(() => _translatedWorkTitle = t);
        }
      } catch (_) {
        // Terjemahan judul karya gagal: tampilkan judul asli saja.
      }
      final audios = _audios;
      if (audios.isNotEmpty) {
        try {
          final translated = await deps.translateTrackTitles(
            audios.map((a) => a.title).toList(),
          );
          if (mounted) {
            final map = <String, String>{};
            for (final a in audios) {
              final t = translated[a.title];
              if (t != null && t.isNotEmpty && t != a.title) {
                map[a.hash] = t;
              }
            }
            if (map.isNotEmpty) setState(() => _translatedTitles.addAll(map));
          }
        } catch (_) {
          // Terjemahan judul gagal: tampilkan judul asli saja.
        }
      }
    }
    // Romaji VA (item 8): kana otomatis, kanji lewat Gemini + cache
    // kalau ada kunci; tanpa kunci, nama kanji tetap kanji saja.
    if (work.vas.isNotEmpty) {
      try {
        final romaji = await deps.romanizeNames(
          work.vas.map((v) => v.name).toList(),
        );
        if (mounted && romaji.isNotEmpty) {
          setState(() => _vaRomaji.addAll(romaji));
        }
      } catch (_) {
        // Romaji gagal: tampilkan nama asli saja.
      }
    }
  }

  List<TrackNode> get _audios => _roots.expand((r) => r.allAudio).toList();

  /// Total durasi semua audio (detik), null kalau API tidak memberi
  /// durasi satu pun — jangan ditebak.
  int? get _totalDurationSeconds {
    final ds = _audios.map((a) => a.durationSeconds).whereType<int>().toList();
    if (ds.isEmpty) return null;
    return ds.fold<int>(0, (a, b) => a + b);
  }

  String get _workPageUrl => 'https://asmr.one/work/${work.rjCode}';

  Future<void> _openWorkPage() async {
    try {
      await launchUrl(
        Uri.parse(_workPageUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tidak bisa membuka asmr.one.')),
        );
      }
    }
  }

  /// Lanjutkan dari posisi tersimpan (PROGRESS ala asmr.one).
  Future<void> _resumeProgress() async {
    final matches = deps.store.historyEntries
        .where((e) => e.workId == work.id)
        .toList();
    if (matches.isEmpty) return;
    final entry = matches.first;
    final audios = _audios;
    final index = audios.indexWhere((a) => a.hash == entry.trackHash);
    if (index < 0) return;
    final items = audios.map((t) => QueueItem(work: work, track: t)).toList();
    final localPaths = <String, String>{};
    for (final t in audios) {
      if (_downloaded[t.hash] == true) {
        final file = await deps.downloads.localFile(work, t);
        localPaths[t.hash] = file.path;
      }
    }
    await deps.playItems(items, index, localPaths: localPaths);
    await deps.player.seek(Duration(milliseconds: entry.positionMs));
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PlayerPage(deps: deps, work: work)),
    );
    await _refreshDownloaded();
  }

  /// Cari tag dari detail: ketuk pill tag, atau tombol "+" biru di
  /// ujung baris tag (seperti situs) untuk mengetik tag sendiri.
  ///
  /// v0.9.3 (item 6): nama diselesaikan dulu jadi ID lewat
  /// `GET /api/tags`, lalu pakai jalur ID yang sama dengan pill tag
  /// (bukan pencarian nama `$tag:xxx` yang mengembalikan 0 hasil).
  /// Kalau nama tidak ketemu ID-nya, tampilkan pesan jujur dan tetap
  /// di halaman ini — jangan hasil acak.
  Future<void> _searchTag(String tagName) async {
    final name = tagName.trim();
    if (name.isEmpty) return;
    TagRef? tag;
    try {
      tag = await deps.resolveTagByName(name);
    } on UnimplementedError {
      // Pertahanan: getTags() ada di AsmrApi (kontrak item 6/7).
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pencarian tag belum tersedia di versi ini.'),
        ),
      );
      return;
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Gagal memuat daftar tag. Periksa koneksi lalu coba lagi.',
          ),
        ),
      );
      return;
    }
    if (!mounted) return;
    if (tag == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tag "$name" tidak ditemukan.')),
      );
      return;
    }
    final id = int.tryParse(tag.id);
    if (id == null || id <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tag "$name" tidak ditemukan.')),
      );
      return;
    }
    deps.requestCatalogByTag(id, tag.displayName);
    Navigator.of(context).pop();
  }

  Future<void> _searchTagDialog() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: WebColors.surface,
        title: const Text('Cari tag'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Nama tag…'),
          onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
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
            child: const Text('Cari'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) _searchTag(name);
  }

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
    await deps.playItems(items, index, localPaths: localPaths);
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
                  const SizedBox(height: 16),
                  _buildActionRow(),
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
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Breadcrumb file browser ala asmr.one.
                  Row(
                    children: [
                      const Text(
                        'ROOT / WAV',
                        style: TextStyle(
                          color: WebColors.dim,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'All files',
                        style: bodyStyle(size: 12, color: WebColors.dim),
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

  /// Baris aksi ala asmr.one: ADD TO PLAYLIST (biru), PROGRESS (biru,
  /// dropdown), WRITE A REVIEW (cyan), DOWNLOAD (hijau), FEEDBACK
  /// (abu-abu gelap).
  Widget _buildActionRow() {
    final hasProgress = deps.store.historyEntries
        .any((e) => e.workId == work.id);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton(
          style: pinkPillStyle(),
          onPressed: _audios.isEmpty
              ? null
              : () => showAddWorkToPlaylistSheet(context, deps, work),
          child: const Text('ADD TO PLAYLIST'),
        ),
        PopupMenuButton<String>(
          enabled: _audios.isNotEmpty,
          onSelected: (v) {
            if (v == 'resume') {
              _resumeProgress();
            } else if (v == 'restart') {
              _playAt(0);
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'resume',
              enabled: hasProgress,
              child: const Text('Lanjutkan dari posisi tersimpan'),
            ),
            const PopupMenuItem(
              value: 'restart',
              child: Text('Mulai dari awal'),
            ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: WebColors.accent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'PROGRESS',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: Colors.white,
                  ),
                ),
                SizedBox(width: 2),
                Icon(Icons.arrow_drop_down, size: 16, color: Colors.white),
              ],
            ),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: WebColors.cyanBtn,
            foregroundColor: Colors.white,
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            textStyle: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          onPressed: _openWorkPage,
          child: const Text('WRITE A REVIEW'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: WebColors.greenBtn,
            foregroundColor: Colors.white,
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            textStyle: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          onPressed: _audios.isEmpty ? null : _downloadAll,
          child: const Text('DOWNLOAD'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: WebColors.darkGreyBtn,
            foregroundColor: Colors.white,
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            textStyle: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          onPressed: () {
            showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                backgroundColor: WebColors.surface,
                title: const Text('Feedback'),
                content: const Text(
                  'Feedback untuk karya ini dikirim lewat halaman '
                  'work di asmr.one.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Tutup'),
                  ),
                  FilledButton(
                    style: pinkPillStyle(),
                    onPressed: () {
                      Navigator.of(context).pop();
                      _openWorkPage();
                    },
                    child: const Text('Buka halaman work'),
                  ),
                ],
              ),
            );
          },
          child: const Text('FEEDBACK'),
        ),
      ],
    );
  }

  Widget _buildHeader(bool hasSub) {
    final chips = <String>[
      work.rjCode,
      if (hasSub) 'Bersubtitle',
      if (work.release != null) 'Rilis ${work.release}',
      if (work.dlCount != null) '${formatIdNumber(work.dlCount!)} unduhan',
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
                Stack(
                  children: [
                    coverImage(
                      deps.api.coverUrl(work.idPadded),
                      size: coverSize,
                      radius: 14,
                    ),
                    Positioned(
                      left: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          work.rjCode,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    if (work.release != null)
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            work.release!,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _translatedWorkTitle ?? work.title,
                        style: soraStyle(
                          size: constraints.maxWidth >= 600 ? 24 : 18,
                          weight: FontWeight.bold,
                        ),
                      ),
                      // v0.9.3 (item 3): judul asli sebagai sub-baris,
                      // pola yang sama seperti judul track.
                      if (_translatedWorkTitle != null)
                        Text(
                          work.title,
                          style:
                              bodyStyle(size: 12, color: WebColors.dim),
                        ),
                      if (work.circle != null)
                        Text(
                          work.circle!.name,
                          style: bodyStyle(size: 14, color: WebColors.dim),
                        ),
                      const SizedBox(height: 8),
                      // Baris meta ala asmr.one: 5 bintang, "0 (0)",
                      // ikon komentar "(0)", total durasi, link DLsite.
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ratingStars(work),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.comment,
                                size: 14,
                                color: WebColors.dim,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                '(${work.reviewCount ?? 0})',
                                style: bodyStyle(
                                  size: 12,
                                  color: WebColors.dim,
                                ),
                              ),
                            ],
                          ),
                          if (_totalDurationSeconds != null)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.schedule,
                                  size: 14,
                                  color: WebColors.dim,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  formatDuration(
                                    Duration(
                                      seconds: _totalDurationSeconds!,
                                    ),
                                  ),
                                  style: bodyStyle(
                                    size: 12,
                                    color: WebColors.dim,
                                  ),
                                ),
                              ],
                            ),
                          GestureDetector(
                            onTap: () => openDlsite(context, work),
                            child: const Text(
                              'DLsite',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: WebColors.accent,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // Harga MERAH + "Sales: N" ala asmr.one.
                      if (work.price != null)
                        RichText(
                          text: TextSpan(
                            children: [
                              TextSpan(
                                text: '${formatIdNumber(work.price!)} JPY',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: WebColors.priceRed,
                                ),
                              ),
                              if (work.dlCount != null)
                                TextSpan(
                                  text:
                                      '  Sales: ${formatIdNumber(work.dlCount!)}',
                                  style: bodyStyle(
                                    size: 12,
                                    color: WebColors.dim,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: chips.map(metaChip).toList(),
                      ),
                      if (hasSub) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            multiLangBadge(),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: _openWorkPage,
                              child: const Text(
                                '日本語 / 繁體中文',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: WebColors.accent,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            // Pill tag abu-abu + tombol "+" biru di ujung (seperti situs).
            if (work.tags.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ...work.tags.map((t) => tagPill(context, deps, t)),
                  GestureDetector(
                    onTap: _searchTagDialog,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: const BoxDecoration(
                        color: WebColors.accent,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.add,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            // Pill VA hijau/oranye.
            if (work.vas.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: work.vas
                    .toList()
                    .asMap()
                    .entries
                    .map(
                      (e) => vaPill(
                        context,
                        deps,
                        e.value,
                        e.key,
                        romaji: _vaRomaji[e.value.name],
                      ),
                    )
                    .toList(),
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
          final count = node.allAudio.length;
          final dur = node.totalDurationSeconds;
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
                      // ala situs: "无SE — 10 items, 44min"
                      '${node.title} — $count items'
                      '${dur != null ? ', ${formatDuration(Duration(seconds: dur))}' : ''}',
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
          // Baris selang-seling putih / abu-abu muda ala asmr.one.
          final rowColor =
              index % 2 == 0 ? WebColors.surface : WebColors.surface2;
          widgets.add(
            Padding(
              padding: EdgeInsets.only(left: depth * 12, bottom: 4),
              child: Container(
                decoration: BoxDecoration(
                  color: playing ? WebColors.surface2 : rowColor,
                  border: Border.all(
                    color: playing ? WebColors.accent : WebColors.border,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 6),
                    // Tombol play bundar BIRU ala asmr.one.
                    Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: WebColors.accent,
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
                              // v0.7.0: judul terjemahan jadi judul utama;
                              // judul asli Jepang tampil kecil di bawahnya.
                              Text(
                                _translatedTitles[node.hash] ?? node.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: bodyStyle(
                                  size: 14,
                                  weight: FontWeight.w500,
                                ),
                              ),
                              if (_translatedTitles[node.hash] != null)
                                Text(
                                  node.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: bodyStyle(
                                    size: 11,
                                    color: WebColors.dim,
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
                                    // Durasi di bawah nama file (kalau
                                    // API memberikannya); kalau tidak,
                                    // jangan mengarang angka.
                                    node.durationSeconds != null
                                        ? formatDuration(
                                            Duration(
                                              seconds:
                                                  node.durationSeconds!,
                                            ),
                                          )
                                        : 'ketuk untuk memutar',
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
        } else if (isGalleryImage(node)) {
          // v0.9.3 (item 19): gambar tidak tampil sebagai baris
          // sendiri — dikelompokkan per folder jadi SATU baris galeri
          // di akhir daftar (lihat groupGalleryImages di bawah),
          // supaya karya ber-frame Live2D tidak menampilkan ribuan
          // baris mentah.
          continue;
        } else {
          // File non-audio: subtitle / gambar tanpa URL / lainnya.
          widgets.add(
            Padding(
              padding: EdgeInsets.only(left: depth * 12, bottom: 4),
              child: Row(
                children: [
                  Icon(
                    node.isSubtitle
                        ? Icons.description
                        : node.type == 'image'
                            ? Icons.image
                            : Icons.insert_drive_file,
                    size: 15,
                    // File subtitle (.vtt) di situs berikon dokumen
                    // biru muda; file lain tetap abu-abu.
                    color: node.isSubtitle
                        ? WebColors.accent
                        : WebColors.dim,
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
    // v0.9.3 (item 19): satu baris galeri per grup folder (bukan satu
    // baris per file). Kalau karya tidak punya gambar yang layak
    // tampil, tidak ada baris galeri sama sekali.
    final imageGroups = groupGalleryImages(_roots);
    for (final entry in imageGroups.entries) {
      widgets.add(_buildGalleryRow(entry.key, entry.value));
    }
    return widgets;
  }

  /// Satu baris galeri per grup folder (v0.9.3, item 19): ketuk untuk
  /// membuka galeri grup itu (geser kiri-kanan, pinch zoom, kualitas
  /// asli). Badge menunjukkan jumlah gambar di grup.
  Widget _buildGalleryRow(String groupName, List<TrackNode> images) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: InkWell(
        onTap: () => _openGallery(groupName, images),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: WebColors.surface2,
            border: Border.all(color: WebColors.border),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.photo_library,
                size: 18,
                color: WebColors.dim,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  groupName == 'Gambar' ? 'Galeri' : 'Galeri — $groupName',
                  style: bodyStyle(size: 13, weight: FontWeight.w600),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: WebColors.accent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${images.length} gambar',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right,
                size: 18,
                color: WebColors.dim,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Buka galeri satu grup gambar (v0.9.3, item 19).
  void _openGallery(String groupName, List<TrackNode> images) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GalleryPage(
          deps: deps,
          workTitle: work.title,
          groupName: groupName,
          images: images,
        ),
      ),
    );
  }
}
