// Mini player + full player (tema terang ala asmr.one):
// mini player fixed bottom (progress bar accent di tepi atas, baris
// subtitle aktif sebagai baris kedua, sisa sleep timer, X untuk stop),
// full player overlay (cover 320px, slider custom, transport, pill
// kecepatan/unduh/potong, sleep timer, subtitle Mati/Asli/Indonesia,
// daftar cue dengan auto-scroll, panel potong audio).
import 'dart:async';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../app_deps.dart';
import '../models/library.dart';
import '../models/work.dart';
import '../player/player_service.dart';
import '../player/trim.dart';
import '../subtitle/model_download_service.dart';
import '../subtitle/offline_translator.dart';
import '../subtitle/subtitle.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

/// Mini player fixed di bawah (dipakai Beranda / Detail / Playlist).
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.deps});
  final AppDeps deps;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: deps.player,
      builder: (context, _) {
        final player = deps.player;
        final current = player.current;
        if (current == null) return const SizedBox.shrink();
        // v0.9.4 (Bug D): buka full player — dipakai tap dan fling
        // ke atas dari mini player.
        void openPlayer() {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PlayerPage(deps: deps, work: current.work),
            ),
          );
        }
        return Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 1024),
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            decoration: BoxDecoration(
              color: WebColors.surface,
              border: Border.all(color: WebColors.border),
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black54,
                  blurRadius: 16,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Progress bar accent 2px di tepi atas.
                  StreamBuilder<Duration>(
                    stream: player.positionStream,
                    builder: (context, snap) {
                      final pos = snap.data ?? Duration.zero;
                      final dur = player.duration ?? Duration.zero;
                      final v = dur.inMilliseconds > 0
                          ? (pos.inMilliseconds / dur.inMilliseconds)
                              .clamp(0.0, 1.0)
                          : 0.0;
                      return LinearProgressIndicator(
                        value: v,
                        minHeight: 2,
                        backgroundColor: Colors.transparent,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          WebColors.accent,
                        ),
                      );
                    },
                  ),
                  InkWell(
                    onTap: openPlayer,
                    child: GestureDetector(
                      // v0.9.4 (Bug D): fling ke atas dari mini player
                      // = buka full player (sebelumnya hanya tap).
                      // Tap tombol play/close di dalam tetap jalan —
                      // drag vertikal dan tap tidak berebut arena.
                      // behavior opaque WAJIB: tanpa ini, swipe yang
                      // mulai di ruang kosong bar (di luar teks/gambar)
                      // tidak pernah sampai ke detector (deferToChild).
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragEnd: (details) {
                        if (details.velocity.pixelsPerSecond.dy < -300) {
                          openPlayer();
                        }
                      },
                      child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          coverImage(
                            deps.api.coverUrl(current.work.idPadded),
                            size: 44,
                            radius: 8,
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
                                  style: soraStyle(
                                    size: 14,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                ValueListenableBuilder<String?>(
                                  valueListenable: deps.activeSubtitleLine,
                                  builder: (context, line, _) => Text(
                                    line ?? current.work.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: bodyStyle(
                                      size: 12,
                                      color: WebColors.dim,
                                    ),
                                  ),
                                ),
                                if (player.hasSleepTimer)
                                  StreamBuilder<Duration>(
                                    stream: player.positionStream,
                                    builder: (context, _) {
                                      final left = player.sleepRemaining;
                                      if (left == null) {
                                        return const SizedBox.shrink();
                                      }
                                      return Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.bedtime,
                                            size: 12,
                                            color: WebColors.dim,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            formatDuration(left),
                                            style: bodyStyle(
                                              size: 12,
                                              color: WebColors.dim,
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                              ],
                            ),
                          ),
                          Container(
                            width: 44,
                            height: 44,
                            decoration: const BoxDecoration(
                              color: WebColors.accent,
                              shape: BoxShape.circle,
                            ),
                            child: StreamBuilder<PlayerState>(
                              stream: player.playerStateStream,
                              builder: (context, snap) {
                                final playing =
                                    snap.data?.playing ?? false;
                                // v0.9.3 (item 2): spinner hanya kalau
                                // loading DAN belum bunyi — kalau audio
                                // sudah jalan, tampilkan tombol pause.
                                final loading = snap.data?.processingState ==
                                        ProcessingState.loading &&
                                    !playing;
                                if (loading) {
                                  return const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  );
                                }
                                return IconButton(
                                  icon: Icon(
                                    playing
                                        ? Icons.pause
                                        : Icons.play_arrow,
                                    size: 22,
                                  ),
                                  color: Colors.white,
                                  padding: EdgeInsets.zero,
                                  onPressed: () => player.togglePlayPause(),
                                );
                              },
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, size: 20),
                            color: WebColors.dim,
                            tooltip: 'Berhenti',
                            onPressed: () async {
                              deps.activeSubtitleLine.value = null;
                              await player.stop();
                            },
                          ),
                        ],
                      ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Player penuh: cover besar, kontrol, kecepatan, sleep timer,
/// subtitle live sinkron + terjemahan JP -> ID, panel potong audio.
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
  bool _translateFailed = false;
  bool _offlineModelsMissing = false;

  /// v0.9.5 — unduh otomatis model Cina saat subtitle Cina butuh
  /// terjemahan (akar bug v0.9.4: logika deteksi sudah benar, tapi
  /// tidak ada mesin Cina di HP Fiz — model Cina belum terunduh dan
  /// baris Cina dikembalikan apa adanya, diam-diam):
  /// [_chineseDownloadTriggered] = guard sekali per track/mode,
  /// direset tiap ganti track di [_maybeLoadSubtitle]; jangan spam
  /// start tiap setState / ganti mode.
  bool _chineseDownloadTriggered = false;

  /// True selama menunggu unduhan model Cina yang dipicu otomatis —
  /// dipakai banner progres + penjaga supaya kegagalan tidak
  /// ditandai sebelum unduhan selesai.
  bool _downloadingChineseModel = false;

  /// Unduhan model Cina yang ditunggu player gagal (phase error /
  /// cancelled) — tampilkan pesan jujur + tombol coba lagi.
  bool _modelDownloadFailed = false;

  /// Unduhan otomatis sudah pernah gagal di sesi player ini — jangan
  /// auto-trigger lagi di track berikutnya; pengguna menekan
  /// "Unduh model Cina" secara eksplisit kalau mau mencoba lagi.
  bool _chineseDownloadFailedOnce = false;

  /// Kegagalan terjemah disebabkan model Cina belum ada — banner
  /// gagal menampilkan tombol "Unduh model Cina".
  bool _needsChineseModel = false;

  /// Unduhan selesai saat terjemahan sedang berjalan — terjemah
  /// ulang sekali setelah run yang sedang jalan selesai.
  bool _retranslatePending = false;
  late String _subtitleMode;
  int _speedIndex = 2; // 1.0x
  int _sleepMinutes = 0;
  int _sleepSliderMinutes = 30;
  final _cueScrollController = ScrollController();
  int _lastActiveIndex = -1;
  String? _lastMiniLine;

  /// Judul track terjemahan (v0.7.0) — judul asli tampil di bawahnya.
  String? _translatedTrackTitle;

  /// Judul karya terjemahan (v0.9.3, item 3 — tahap integrasi):
  /// pipeline yang sama dengan judul track; tampil sebagai baris
  /// utama di bawah judul track dan di baris "Track X dari Y · …",
  /// judul asli sebagai sub-baris bila ada.
  String? _translatedWorkTitle;

  /// Geser ke bawah untuk menutup (v0.9.3, item 5, ala ArchiveTune):
  /// player penuh kini `DraggableScrollableSheet` yang NGIKUTIN JARI
  /// (naik = penuh, turun = mini) — bukan lagi threshold 120px saat
  /// jari diangkat. Ditarik sampai batas bawah (0.25) + lepas =
  /// tutup (pop lewat `DraggableScrollableNotification`). Warna
  /// tetap warna tema (keputusan Fiz — background warna cover
  /// TIDAK dipakai).
  final _sheetController = DraggableScrollableController();
  bool _sheetClosing = false;

  // Panel antrean (v0.9.3, item 5).
  bool _queueOpen = false;

  // Panel potong audio.
  bool _trimOpen = false;
  Duration _trimStart = Duration.zero;
  Duration _trimEnd = Duration.zero;
  bool _trimLoop = false;
  bool _trimBusy = false;
  String? _trimNote;
  final _trimStartController = TextEditingController();
  final _trimEndController = TextEditingController();

  AppDeps get deps => widget.deps;

  static const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  @override
  void initState() {
    super.initState();
    _subtitleMode = deps.store.subtitleMode;
    // v0.9.5: dengarkan unduhan model — selesai = terjemah ulang
    // otomatis; gagal = tampilkan pesan jujur + tombol coba lagi.
    deps.modelDownloadService.addListener(_onModelDownloadChanged);
    _maybeLoadSubtitle();
  }

  @override
  void dispose() {
    deps.modelDownloadService.removeListener(_onModelDownloadChanged);
    _cueScrollController.dispose();
    _sheetController.dispose();
    _trimStartController.dispose();
    _trimEndController.dispose();
    _saveHistoryEntry();
    deps.activeSubtitleLine.value = null;
    super.dispose();
  }

  /// v0.9.5: reaksi atas perubahan ModelDownloadService — hanya
  /// bertindak kalau player ini yang sedang menunggu unduhan model
  /// Cina ([_downloadingChineseModel]). Listener dipanggil juga tiap
  /// detik oleh timer waktu-berlalu service — penjaga di atas
  /// membuatnya murah (langsung return kalau tidak menunggu).
  void _onModelDownloadChanged() {
    if (!_downloadingChineseModel) return;
    if (!mounted) return;
    final svc = deps.modelDownloadService;
    switch (svc.phase) {
      case ModelDownloadPhase.done:
        _downloadingChineseModel = false;
        if (_translating) {
          // Terjemahan masih jalan — tunda terjemah ulang sampai
          // run itu selesai (dikonsumsi di akhir _translateLines).
          _retranslatePending = true;
          return;
        }
        if (_subtitleMode == 'indonesia' &&
            _lines.isNotEmpty &&
            _needsTranslation()) {
          unawaited(_translateLines(_lines));
        } else {
          setState(() {});
        }
      case ModelDownloadPhase.error:
      case ModelDownloadPhase.cancelled:
        _downloadingChineseModel = false;
        _modelDownloadFailed = true;
        _chineseDownloadFailedOnce = true;
        setState(() {});
      case ModelDownloadPhase.idle:
      case ModelDownloadPhase.checking:
      case ModelDownloadPhase.downloading:
        break;
    }
  }

  /// v0.9.5: coba lagi unduh model Cina dari banner gagal — reset
  /// guard supaya unduhan otomatis bisa jalan lagi.
  void _retryChineseModelDownload() {
    setState(() {
      _chineseDownloadTriggered = false;
      _chineseDownloadFailedOnce = false;
      _modelDownloadFailed = false;
      _translateFailed = false;
      _needsChineseModel = false;
    });
    if (_lines.isNotEmpty) unawaited(_translateLines(_lines));
  }

  void _saveHistoryEntry() {
    final current = deps.player.current;
    if (current == null) return;
    final pos = deps.player.player?.position ?? Duration.zero;
    final dur = deps.player.duration ?? Duration.zero;
    unawaited(
      deps.store.saveHistoryEntry(
        HistoryEntry(
          workId: current.work.id,
          workTitle: current.work.title,
          trackHash: current.track.hash,
          trackTitle: current.track.title,
          positionMs: pos.inMilliseconds,
          durationMs: dur.inMilliseconds,
          savedAt: DateTime.now(),
        ),
      ),
    );
  }

  Future<void> _maybeLoadSubtitle() async {
    final current = deps.player.current;
    if (current == null) return;
    final idx = deps.player.currentIndex;
    if (idx == _loadedForIndex && _lines.isNotEmpty) return;
    _loadedForIndex = idx;
    _lastActiveIndex = -1;
    // v0.7.0: terjemahkan judul track (di-cache di AppDeps) — jalan
    // paralel dengan pemuatan subtitle, gagalnya tidak mengganggu.
    _translatedTrackTitle = null;
    _translatedWorkTitle = null;
    if (deps.store.translateTrackTitles) {
      unawaited(
        deps
            .translateTrackTitles([current.track.title])
            .then((map) {
              final t = map[current.track.title];
              if (mounted && t != null && t.isNotEmpty && t != current.track.title) {
                setState(() => _translatedTrackTitle = t);
              }
            })
            .catchError((_) {}),
      );
      // v0.9.3 (item 3 — tahap integrasi): judul karya lewat pipeline
      // yang sama. Penjaga karya: antrean bisa berisi karya lain —
      // hasil untuk karya lama tidak boleh menimpa judul karya baru.
      final workTitle = current.work.title;
      unawaited(
        deps
            .translateTrackTitles([workTitle])
            .then((map) {
              final t = map[workTitle];
              if (!mounted) return;
              if (t == null || t.isEmpty || t == workTitle) return;
              if (deps.player.current?.work.title != workTitle) return;
              setState(() => _translatedWorkTitle = t);
            })
            .catchError((_) {}),
      );
    }
    setState(() {
      _subtitleLoading = true;
      _subtitleError = null;
      _lines = [];
      _translated = [];
      _translateFailed = false;
      _offlineModelsMissing = false;
      // v0.9.5: guard unduh-model-Cina direset per track — track baru
      // boleh memicu unduhan lagi. [_chineseDownloadFailedOnce]
      // TIDAK direset (level sesi player): unduhan yang sudah
      // terbukti gagal tidak diulang otomatis tiap ganti track.
      _chineseDownloadTriggered = false;
      _downloadingChineseModel = false;
      _modelDownloadFailed = false;
      _needsChineseModel = false;
    });
    try {
      final roots = await deps.api.getTracks(current.work.id);
      TrackNode? subNode;
      for (final root in roots) {
        subNode ??= root.subtitleFor(current.track);
      }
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
          _subtitleError = 'Track ini tidak punya subtitle yang cocok.';
        });
        return;
      }
      final lines = parseSubtitle(text, ext);
      setState(() {
        _lines = lines;
        _translated = List<String>.filled(lines.length, '');
        _subtitleLoading = false;
      });
      if (_subtitleMode == 'indonesia') {
        await _translateLines(lines);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _subtitleLoading = false;
        _subtitleError = 'Gagal memuat subtitle: $e';
      });
    }
  }

  /// Terjemahkan baris subtitle sesuai mode di Pengaturan (batch 40).
  Future<void> _translateLines(List<SubtitleLine> lines) async {
    if (!deps.store.translateEnabled) {
      if (mounted) {
        setState(() => _translateFailed = true);
      }
      return;
    }
    final mode = parseTranslationMode(deps.store.translationMode);
    final key = deps.store.geminiKey;
    final useOffline = useOfflineTranslator(
      mode: mode,
      hasGeminiKey: key.trim().isNotEmpty,
    );
    if (!useOffline && key.trim().isEmpty) {
      if (mounted) setState(() => _translateFailed = true);
      return;
    }
    if (useOffline && !await deps.offlineTranslator.checkModels()) {
      if (mounted) {
        setState(() => _offlineModelsMissing = true);
      }
      return;
    }
    // v0.9.5: subtitle Cina butuh model Cina. Kalau model Cina belum
    // ada, unduh OTOMATIS di background — jangan diam-diam
    // menampilkan teks Cina sebagai "Indonesia" (bug v0.9.4: logika
    // deteksi sudah benar, tapi tidak ada mesin Cina di HP yang bisa
    // menerjemahkan; baris Cina dikembalikan apa adanya tanpa error
    // dan tanpa peringatan). Service yang sama dipakai Pengaturan —
    // unduhannya sudah termasuk model Cina (langkah 3/5) dan tidak
    // memakai timeout (model ~30 MB, VPN Fiz lambat).
    var chineseModelMissing = false;
    if (useOffline) {
      final needsChinese = lines.any(
        (l) => OfflineTranslator.isChineseDominant(l.text),
      );
      if (needsChinese &&
          !await deps.offlineTranslator.checkChineseModels()) {
        chineseModelMissing = true;
        if (deps.modelDownloadService.isRunning) {
          // Sudah berjalan (dari Pengaturan / track sebelumnya) —
          // tunggu saja hasilnya, jangan mulai yang kedua.
          _chineseDownloadTriggered = true;
          _downloadingChineseModel = true;
        } else if (!_chineseDownloadTriggered &&
            !_chineseDownloadFailedOnce) {
          _chineseDownloadTriggered = true;
          _downloadingChineseModel = true;
          _modelDownloadFailed = false;
          unawaited(deps.modelDownloadService.startDownload());
        }
      }
    }
    setState(() {
      _translating = true;
      _translateFailed = false;
      _needsChineseModel = false;
    });
    final cache = deps.store.translationCache;
    var changed = false;
    var failed = false;
    const batchSize = 40;
    for (var start = 0; start < lines.length; start += batchSize) {
      final end = (start + batchSize).clamp(0, lines.length);
      final batch = lines.sublist(start, end);
      final toTranslate = <int>[];
      final texts = <String>[];
      for (var i = 0; i < batch.length; i++) {
        final ctx = _cacheContext(lines, start + i, useOffline);
        final cached = cache.get(batch[i].text, ctx);
        // v0.9.4 (Bug A): entri cache yang isinya sama dengan aslinya
        // BUKAN terjemahan (peninggalan v0.9.3: hasil jalur Jepang
        // yang tak-berubah ikut di-cache) — anggap belum ada.
        if (cached != null &&
            OfflineTranslator.isRealTranslation(batch[i].text, cached)) {
          _translated[start + i] = cached;
        } else {
          toTranslate.add(start + i);
          texts.add(batch[i].text);
        }
      }
      if (texts.isNotEmpty) {
        final List<String> result;
        if (useOffline) {
          // v0.9.4 (Bug A): subtitle juga memakai pemilihan jalur
          // per baris (Cina -> jalur Cina). Tanpa ini, baris Cina
          // lewat jalur Jepang, dikembalikan apa adanya, lalu
          // di-cache sebagai "terjemahan Indonesia".
          result = await deps.offlineTranslator.translateBatch(
                texts,
                tryChineseFallback: true,
              ) ??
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
        if (result.length != texts.length) failed = true;
        for (var i = 0; i < toTranslate.length; i++) {
          final idx = toTranslate[i];
          final ctx = _cacheContext(lines, idx, useOffline);
          _translated[idx] = result[i];
          // v0.9.4 (Bug A): jangan cache hasil yang tidak berubah
          // dari aslinya — kalau di-cache, baris itu tidak pernah
          // diterjemahkan ulang.
          if (OfflineTranslator.isRealTranslation(
            lines[idx].text,
            result[i],
          )) {
            cache.put(lines[idx].text, ctx, result[i]);
            changed = true;
          }
        }
      }
      if (mounted) setState(() {});
    }
    if (changed) await deps.store.saveTranslationCache(cache);
    // v0.9.5: keadaan gagal yang jujur — kalau TIDAK ADA satu pun
    // baris yang benar-benar terjemahan (semua kembali apa adanya)
    // dan tidak ada unduhan model yang sedang berjalan / ditunda,
    // jangan tampilkan teks asli sebagai "Indonesia" tanpa penanda.
    // Berlaku untuk jalur offline saja (jalur Gemini tidak diubah).
    var anyReal = false;
    for (var i = 0; i < lines.length; i++) {
      if (i < _translated.length &&
          OfflineTranslator.isRealTranslation(
            lines[i].text,
            _translated[i],
          )) {
        anyReal = true;
        break;
      }
    }
    final downloadPending = _downloadingChineseModel ||
        deps.modelDownloadService.isRunning;
    final deferred = _retranslatePending;
    final allUntranslated =
        useOffline && lines.isNotEmpty && !anyReal;
    if (mounted) {
      setState(() {
        _translating = false;
        _translateFailed = failed ||
            (allUntranslated && !downloadPending && !deferred);
        _needsChineseModel = allUntranslated &&
            !downloadPending &&
            !deferred &&
            chineseModelMissing;
      });
    }
    if (_retranslatePending) {
      _retranslatePending = false;
      if (mounted &&
          _subtitleMode == 'indonesia' &&
          _lines.isNotEmpty &&
          _needsTranslation()) {
        unawaited(_translateLines(_lines));
      }
    }
  }

  String _cacheContext(List<SubtitleLine> lines, int idx, bool offline) {
    final ctx = _contextFor(lines, idx);
    // Sertakan nama file subtitle supaya cache terikat ke file-nya.
    if (!offline) return '$_subtitleName|$ctx';
    // v0.9.4 (Bug A): sertakan bahasa sumber + versi konteks.
    // Entri v0.9.3 bisa berisi teks Cina yang "diterjemahkan" lewat
    // jalur Jepang — kunci baru membuat entri itu tidak terpakai
    // (dan diterjemahkan ulang dengan jalur yang benar).
    final lang = OfflineTranslator.isChineseDominant(lines[idx].text)
        ? 'zh'
        : 'ja';
    return 'v2|offline|$lang|$_subtitleName|$ctx';
  }

  String _contextFor(List<SubtitleLine> lines, int idx) {
    final before = idx > 0 ? lines[idx - 1].text : '';
    final after = idx + 1 < lines.length ? lines[idx + 1].text : '';
    return '$before|$after';
  }

  Future<void> _next() async {
    _saveHistoryEntry();
    await deps.playNext();
    _loadedForIndex = -1;
    await _maybeLoadSubtitle();
  }

  Future<void> _previous() async {
    _saveHistoryEntry();
    await deps.playPrevious();
    _loadedForIndex = -1;
    await _maybeLoadSubtitle();
  }

  void _setSubtitleMode(String mode) {
    setState(() => _subtitleMode = mode);
    unawaited(deps.store.setSubtitleMode(mode));
    // v0.9.4 (Bug A): terjemahkan ulang kalau ADA baris yang belum
    // punya terjemahan asli — termasuk baris yang "terjemahannya"
    // sama dengan teks aslinya (peninggalan v0.9.3). Gate lama
    // (every(isEmpty)) membuat ganti mode tidak pernah menerjemahkan
    // ulang sekali _translated terisi, walau isinya teks Cina asli.
    if (mode == 'indonesia' && _lines.isNotEmpty && _needsTranslation()) {
      unawaited(_translateLines(_lines));
    }
  }

  /// true kalau ada baris subtitle yang belum punya terjemahan asli
  /// (kosong, atau sama persis dengan teks aslinya).
  bool _needsTranslation() {
    if (_translated.length != _lines.length) return true;
    for (var i = 0; i < _lines.length; i++) {
      if (!OfflineTranslator.isRealTranslation(
        _lines[i].text,
        _translated[i],
      )) {
        return true;
      }
    }
    return false;
  }

  /// v0.9.3 (item 4): tombol CC di dekat transport — putar mode
  /// Mati -> Asli -> Indonesia. Selalu terlihat, tidak tergantung
  /// mode tersimpan, supaya selalu ada jalan mengaktifkan subtitle
  /// lagi (pemilih mode lengkap di Pengaturan dikerjakan agen lain).
  void _cycleSubtitleMode() {
    final next = _subtitleMode == 'mati'
        ? 'asli'
        : _subtitleMode == 'asli'
            ? 'indonesia'
            : 'mati';
    _setSubtitleMode(next);
  }

  void _cycleSpeed() {
    setState(() => _speedIndex = (_speedIndex + 1) % _speeds.length);
    unawaited(deps.player.setSpeed(_speeds[_speedIndex]));
  }

  void _setSleepTimer(int minutes) {
    setState(() {
      _sleepMinutes = minutes;
      _sleepSliderMinutes = minutes;
    });
    unawaited(
      deps.player.setSleepTimer(Duration(minutes: minutes), () {
        if (mounted) {
          setState(() => _sleepMinutes = 0);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Sleep timer selesai')),
          );
        }
      }),
    );
  }

  /// v0.9.3 (item 13): mode "Akhir lagu" — berhenti begitu track
  /// yang sedang diputar selesai (service: setSleepTimerEndOfTrack).
  void _setSleepEndOfTrack() {
    setState(() => _sleepMinutes = 0);
    deps.player.setSleepTimerEndOfTrack(() {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sleep timer selesai (akhir lagu)'),
          ),
        );
      }
    });
  }

  void _cancelSleep() {
    setState(() => _sleepMinutes = 0);
    deps.player.cancelSleepTimer();
  }

  // ---- Potong audio ------------------------------------------------------
  Duration? _parseMmSs(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    if (s.contains(':')) {
      final parts = s.split(':');
      if (parts.length != 2) return null;
      final m = int.tryParse(parts[0]);
      final sec = double.tryParse(parts[1]);
      if (m == null || sec == null) return null;
      return Duration(milliseconds: ((m * 60 + sec) * 1000).round());
    }
    final sec = double.tryParse(s);
    if (sec == null) return null;
    return Duration(milliseconds: (sec * 1000).round());
  }

  void _openTrim(Duration duration) {
    final total = duration.inMilliseconds > 0
        ? duration
        : const Duration(minutes: 5);
    final end = deps.player.hasSegment && deps.player.segmentEnd != null
        ? deps.player.segmentEnd!
        : total;
    final start = deps.player.hasSegment && deps.player.segmentStart != null
        ? deps.player.segmentStart!
        : Duration.zero;
    setState(() {
      _trimOpen = true;
      _trimStart = start;
      _trimEnd = end;
      _trimLoop = deps.player.segmentLoop;
      _trimNote = null;
      _trimStartController.text = formatDuration(_trimStart);
      _trimEndController.text = formatDuration(_trimEnd);
    });
  }

  void _applyTrimField(bool isStart) {
    final parsed = _parseMmSs(
      isStart ? _trimStartController.text : _trimEndController.text,
    );
    if (parsed == null) return;
    setState(() {
      if (isStart) {
        _trimStart = parsed;
      } else {
        _trimEnd = parsed;
      }
    });
  }

  String? _trimValidation() {
    if (_trimEnd <= _trimStart + const Duration(milliseconds: 500)) {
      return 'Posisi akhir harus minimal 0,5 detik setelah posisi mulai.';
    }
    return null;
  }

  Future<void> _playSegment() async {
    final err = _trimValidation();
    if (err != null) {
      setState(() => _trimNote = err);
      return;
    }
    deps.player.setSegment(_trimStart, _trimEnd, loop: _trimLoop);
    await deps.player.seek(_trimStart);
    await deps.player.player?.play();
    setState(() => _trimNote = 'Potongan sedang aktif.');
  }

  Future<void> _downloadSegmentWav() async {
    final err = _trimValidation();
    if (err != null) {
      setState(() => _trimNote = err);
      return;
    }
    final current = deps.player.current;
    if (current == null) return;
    setState(() {
      _trimBusy = true;
      _trimNote = null;
    });
    try {
      final file = await deps.downloads.localFile(current.work, current.track);
      if (!await file.exists()) {
        setState(() {
          _trimBusy = false;
          _trimNote = 'Potongan WAV butuh file track yang sudah diunduh '
              'dulu (Unduh di halaman detail). File ini belum ada di HP.';
        });
        return;
      }
      if (!file.path.toLowerCase().endsWith('.wav')) {
        setState(() {
          _trimBusy = false;
          _trimNote = 'File ini ${file.path.split('.').last.toUpperCase()}, '
              'bukan WAV — aplikasi tidak bisa mengubah MP3/M4A menjadi '
              'WAV di HP. Gunakan "Putar potongan" untuk mendengar '
              'potongannya.';
        });
        return;
      }
      final bytes = await file.readAsBytes();
      final sliced = sliceWav(
        Uint8List.fromList(bytes),
        _trimStart,
        _trimEnd,
      );
      if (sliced == null) {
        setState(() {
          _trimBusy = false;
          _trimNote = 'File WAV ini tidak bisa dipotong (format tidak didukung).';
        });
        return;
      }
      final base = current.track.title.replaceAll(
        RegExp(r'\.[^.]+$'),
        '',
      );
      final outName =
          '${current.work.id}_${base}_potongan.wav'.replaceAll(
        RegExp(r'[\\/:*?"<>|]'),
        '_',
      );
      final out = await deps.downloads.saveDownloadBytes(outName, sliced);
      await deps.store.recordDownload(
        DownloadRecord(
          workId: current.work.id,
          workTitle: current.work.title,
          trackHash: current.track.hash,
          trackTitle: '$base (potongan)',
          fileName: out.path.split('/').last,
          sizeBytes: sliced.length,
          savedAt: DateTime.now(),
        ),
      );
      if (!mounted) return;
      setState(() {
        _trimBusy = false;
        _trimNote = 'Potongan WAV tersimpan di tab Unduhan.';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _trimBusy = false;
          _trimNote = 'Gagal membuat WAV: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = deps.player;
    final current = player.current;
    if (current == null) {
      return Scaffold(
        backgroundColor: WebColors.bg,
        appBar: AppBar(
          backgroundColor: WebColors.bg,
          title: const Text('Player'),
        ),
        body: const Center(child: Text('Belum ada track yang diputar.')),
      );
    }
    return Scaffold(
      backgroundColor: WebColors.bg,
      body: SafeArea(
        child: StreamBuilder<Duration>(
          stream: player.positionStream,
          builder: (context, snapshot) {
            final position = snapshot.data ?? Duration.zero;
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
            final activeIndex =
                currentLine == null ? -1 : _lines.indexOf(currentLine);
            // Baris subtitle aktif untuk mini player + auto-scroll cue.
            final miniLine = _subtitleMode == 'mati'
                ? null
                : currentLine == null
                    ? null
                    : _primaryText(activeIndex);
            if (miniLine != _lastMiniLine) {
              _lastMiniLine = miniLine;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                deps.activeSubtitleLine.value = miniLine;
              });
            }
            if (activeIndex != _lastActiveIndex && activeIndex >= 0) {
              _lastActiveIndex = activeIndex;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (_cueScrollController.hasClients) {
                  _cueScrollController.animateTo(
                    (activeIndex * 56.0 - 120).clamp(
                      0.0,
                      _cueScrollController.position.maxScrollExtent,
                    ),
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                  );
                }
              });
            }
            return _buildBody(
              context,
              current,
              position,
              duration,
              currentLine,
              activeIndex,
            );
          },
        ),
      ),
    );
  }

  /// Teks utama baris subtitle ke-[index] sesuai mode.
  String _primaryText(int index) {
    if (index < 0 || index >= _lines.length) return '';
    if (_subtitleMode == 'indonesia' &&
        _translated[index].isNotEmpty) {
      return _translated[index];
    }
    return _lines[index].text;
  }

  /// Teks kedua (bilingual) atau null.
  String? _secondaryText(int index) {
    if (!deps.store.subtitleDual) return null;
    if (index < 0 || index >= _lines.length) return null;
    if (_subtitleMode == 'indonesia') {
      final orig = _lines[index].text;
      return orig == _translated[index] ? null : orig;
    }
    if (_translated[index].isNotEmpty &&
        _translated[index] != _lines[index].text) {
      return _translated[index];
    }
    return null;
  }

  Widget _buildBody(
    BuildContext context,
    QueueItem current,
    Duration position,
    Duration duration,
    SubtitleLine? currentLine,
    int activeIndex,
  ) {
    final player = deps.player;
    final queue = player.queue;
    final scale = deps.store.subtitleScale;
    final hasSegment = player.hasSegment;
    // v0.9.3 (item 5): player penuh = DraggableScrollableSheet yang
    // ngikutin jari. Ditarik ke bawah sampai batas bawah (0.25) lalu
    // lepas = tutup (pop). Snap hanya di [0.25, 1.0]: lepas di bawah
    // tengah -> meluncur ke 0.25 -> pop; lepas di atas tengah ->
    // kembali penuh. Tidak mengganggu slider seek (gerakannya
    // horizontal) maupun scroll daftar cue (punya controller sendiri).
    return NotificationListener<DraggableScrollableNotification>(
      onNotification: (notification) {
        if (notification.extent <= notification.minExtent + 0.001 &&
            !_sheetClosing) {
          _sheetClosing = true;
          // Pop di microtask — jangan pop di tengah dispatch
          // notifikasi. Navigator diambil dulu supaya tidak ada
          // BuildContext yang melewati async gap.
          final navigator = Navigator.of(context);
          Future.microtask(() {
            if (mounted) navigator.pop();
          });
        }
        return true;
      },
      child: DraggableScrollableSheet(
        initialChildSize: 1.0,
        minChildSize: 0.25,
        maxChildSize: 1.0,
        snap: true,
        snapSizes: const [0.25, 1.0],
        controller: _sheetController,
        builder: (context, scrollController) {
          return SingleChildScrollView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  children: [
                    // Pegangan geser (drag handle).
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: WebColors.border,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(height: 4),
                    // Bar atas: tutup | ♪ RJxxxxxxxx | spacer.
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(
                            Icons.keyboard_arrow_down,
                            size: 28,
                          ),
                          color: WebColors.dim,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Expanded(
                          child: Text(
                            '♪ ${current.work.rjCode}',
                            textAlign: TextAlign.center,
                            style: bodyStyle(size: 12, color: WebColors.dim),
                          ),
                        ),
                        const SizedBox(width: 40),
                      ],
                    ),
              const SizedBox(height: 8),
              // Cover 320px.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: CachedNetworkImage(
                      imageUrl: deps.api.coverUrl(current.work.idPadded),
                      cacheKey: coverCacheKeyForUrl(
                        deps.api.coverUrl(current.work.idPadded),
                      ),
                      memCacheWidth: 640,
                      fit: BoxFit.cover,
                      placeholder: (context, _) => Container(
                        color: WebColors.surface2,
                        child: const Center(
                          child: Icon(Icons.image, color: WebColors.dim),
                        ),
                      ),
                      errorWidget: (context, _, _) => Container(
                        color: WebColors.surface2,
                        child: const Center(
                          child: Icon(
                            Icons.image_not_supported,
                            color: WebColors.dim,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                // v0.7.0: judul terjemahan jadi judul utama; judul asli
                // Jepang tampil kecil di bawahnya.
                _translatedTrackTitle ?? current.track.title,
                textAlign: TextAlign.center,
                style: soraStyle(size: 18, weight: FontWeight.bold),
              ),
              if (_translatedTrackTitle != null)
                Text(
                  current.track.title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: bodyStyle(size: 12, color: WebColors.dim),
                ),
              Text(
                // v0.9.3 (item 3 — tahap integrasi): judul karya
                // terjemahan jadi baris utama; judul asli tampil kecil
                // di bawahnya (pola yang sama seperti judul track).
                _translatedWorkTitle ?? current.work.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: bodyStyle(size: 14, color: WebColors.dim),
              ),
              if (_translatedWorkTitle != null)
                Text(
                  current.work.title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: bodyStyle(size: 12, color: WebColors.dim),
                ),
              const SizedBox(height: 12),
              _buildSubtitleArea(currentLine, activeIndex, scale),
              const SizedBox(height: 16),
              _buildSeek(position, duration, hasSegment),
              const SizedBox(height: 8),
              _buildTransport(),
              // v0.7.0: kalau pemutaran gagal total, tampilkan alasan +
              // tombol "Coba lagi" — jangan pernah diam di 0:00 lagi.
              if (player.playbackError != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFDECEA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFF5C6CB)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        player.playbackError!,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF7A1F1F),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: WebColors.accent,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () => player.retryCurrent(),
                            icon: const Icon(Icons.refresh, size: 18),
                            label: const Text('Coba lagi'),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () => player.clearPlaybackError(),
                            child: const Text('Tutup'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              // v0.9.3 (item 2): banner pakai isLoading turunan
              // (isPreparing && !playing) — tidak bisa nempel
              // sementara audio sudah bunyi.
              if (player.isLoading && player.playbackError == null) ...[
                const SizedBox(height: 12),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Menyiapkan audio…',
                      style: TextStyle(color: WebColors.dim, fontSize: 13),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              _buildActionPills(duration),
              const SizedBox(height: 16),
              _buildSleepTimer(),
              // v0.9.3 (item 5): panel antrean — ketuk untuk buka,
              // ketuk track untuk lompat ke track itu.
              if (_queueOpen) ...[
                const SizedBox(height: 16),
                _buildQueuePanel(),
              ],
              if (_trimOpen) ...[
                const SizedBox(height: 16),
                _buildTrimPanel(duration),
              ],
              // v0.9.3 (item 4): kontrol subtitle SELALU tampil —
              // kalau mode 'mati', inilah jalan kembali untuk
              // mengaktifkannya (dulu kontrol hilang total dan
              // Pengaturan tidak punya pemilih mode). Daftar cue
              // tetap hanya tampil saat subtitle aktif.
              const SizedBox(height: 16),
              _buildSubtitleControls(),
              if (_subtitleMode != 'mati') ...[
                const SizedBox(height: 12),
                _buildCueList(activeIndex, scale),
              ],
              const SizedBox(height: 16),
              Text(
                // v0.9.3 (item 3 — tahap integrasi): judul karya di
                // baris bawah ini ikut diterjemahkan (pipeline sama).
                'Track ${player.currentIndex + 1} dari ${queue.length}'
                '${queue.length > 1 ? ' · ${_translatedWorkTitle ?? current.work.title}' : ''}',
                textAlign: TextAlign.center,
                style: bodyStyle(size: 12, color: WebColors.dim),
              ),
            ],
          ),
        ),
      ),
    );
        },
      ),
    );
  }

  /// v0.9.3 (item 5): lompat ke track antrean ke-[index] (dipakai
  /// panel antrean). Callback pemutaran yang sudah diingat service
  /// dipakai ulang (playIndexStored) — tidak perlu callback baru.
  Future<void> _playQueueIndex(int index) async {
    final before = deps.player.currentIndex;
    _saveHistoryEntry();
    await deps.player.playIndexStored(index);
    if (deps.player.currentIndex == before) return;
    _loadedForIndex = -1;
    await _maybeLoadSubtitle();
  }

  /// v0.9.3 (item 5): panel antrean — daftar track, track yang
  /// sedang diputar ditandai, ketuk untuk lompat.
  Widget _buildQueuePanel() {
    final player = deps.player;
    final queue = player.queue;
    return Container(
      decoration: BoxDecoration(
        color: WebColors.surface,
        border: Border.all(color: WebColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              'Antrean (${queue.length})',
              style: soraStyle(size: 14, weight: FontWeight.bold),
            ),
          ),
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: queue.length,
            itemBuilder: (context, i) {
              final item = queue[i];
              final isCurrent = i == player.currentIndex;
              return InkWell(
                onTap: () => _playQueueIndex(i),
                child: Container(
                  color:
                      isCurrent ? WebColors.surface2 : Colors.transparent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isCurrent ? Icons.play_arrow : Icons.music_note,
                        size: 18,
                        color: isCurrent
                            ? WebColors.accent
                            : WebColors.dim,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: isCurrent
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                                color: WebColors.text,
                              ),
                            ),
                            Text(
                              item.workTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: bodyStyle(size: 12, color: WebColors.dim),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildSubtitleArea(
    SubtitleLine? currentLine,
    int activeIndex,
    double scale,
  ) {
    if (_subtitleMode == 'mati') return const SizedBox.shrink();
    Widget content;
    if (_subtitleLoading) {
      content = const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: WebColors.accent,
            ),
          ),
          SizedBox(width: 8),
          Text('Memuat subtitle…', style: TextStyle(color: WebColors.dim)),
        ],
      );
    } else if (_subtitleError != null) {
      content = Text(
        _subtitleError!,
        textAlign: TextAlign.center,
        style: const TextStyle(color: WebColors.dim, fontSize: 14),
      );
    } else if (currentLine == null) {
      content = const Text(
        '♪',
        textAlign: TextAlign.center,
        style: TextStyle(color: WebColors.dim, fontSize: 16),
      );
    } else {
      final primary = _primaryText(activeIndex);
      final secondary = _secondaryText(activeIndex);
      content = Column(
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Text(
              primary,
              key: ValueKey(primary),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16 * scale,
                fontWeight: FontWeight.w500,
                color: WebColors.text,
              ),
            ),
          ),
          if (secondary != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                secondary,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14 * scale,
                  color: WebColors.dim,
                ),
              ),
            ),
        ],
      );
    }
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      alignment: Alignment.center,
      child: content,
    );
  }

  Widget _buildSeek(Duration position, Duration duration, bool hasSegment) {
    final player = deps.player;
    return Column(
      children: [
        SliderTheme(
          data: const SliderThemeData(
            trackHeight: 6,
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: 9),
            overlayShape: RoundSliderOverlayShape(overlayRadius: 16),
            activeTrackColor: WebColors.accent,
            inactiveTrackColor: WebColors.surface2,
            thumbColor: Colors.white,
          ),
          child: Slider(
            value: duration.inMilliseconds > 0
                ? position.inMilliseconds
                    .clamp(0, duration.inMilliseconds)
                    .toDouble()
                : 0,
            max: duration.inMilliseconds > 0
                ? duration.inMilliseconds.toDouble()
                : 1,
            onChanged: (v) => player.seek(Duration(milliseconds: v.toInt())),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              formatDuration(position),
              style: bodyStyle(size: 12, color: WebColors.dim),
            ),
            if (hasSegment)
              Text(
                'Potongan ${formatDuration(player.segmentStart ?? Duration.zero)}'
                '–${formatDuration(player.segmentEnd ?? Duration.zero)}',
                style: bodyStyle(size: 12, color: WebColors.accentDim),
              ),
            Text(
              formatDuration(duration),
              style: bodyStyle(size: 12, color: WebColors.dim),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTransport() {
    final player = deps.player;
    final atStart = player.currentIndex <= 0;
    final atEnd = player.currentIndex >= player.queue.length - 1;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          icon: const Icon(Icons.skip_previous, size: 36),
          color: WebColors.text.withValues(alpha: atStart ? 0.35 : 1),
          onPressed: atStart ? null : _previous,
        ),
        const SizedBox(width: 8),
        Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(
            color: WebColors.accent,
            shape: BoxShape.circle,
          ),
          child: StreamBuilder<PlayerState>(
            stream: player.playerStateStream,
            builder: (context, snap) {
              final playing = snap.data?.playing ?? false;
              // v0.9.3 (item 2): spinner hanya kalau loading DAN belum
              // bunyi — kalau audio sudah jalan, tampilkan tombol pause.
              final loading = snap.data?.processingState ==
                      ProcessingState.loading &&
                  !playing;
              if (loading) {
                return const Padding(
                  padding: EdgeInsets.all(18),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                );
              }
              return IconButton(
                icon: Icon(
                  playing ? Icons.pause : Icons.play_arrow,
                  size: 28,
                ),
                color: Colors.white,
                padding: EdgeInsets.zero,
                onPressed: () => player.togglePlayPause(),
              );
            },
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          icon: const Icon(Icons.skip_next, size: 36),
          color: WebColors.text.withValues(alpha: atEnd ? 0.35 : 1),
          onPressed: atEnd ? null : _next,
        ),
        const SizedBox(width: 8),
        // v0.9.3 (item 4): tombol subtitle (CC) SELALU terlihat di
        // dekat transport — tidak tergantung mode tersimpan.
        IconButton(
          icon: Icon(
            _subtitleMode == 'mati'
                ? Icons.closed_caption_off
                : Icons.closed_caption,
            size: 26,
          ),
          color: _subtitleMode == 'mati'
              ? WebColors.dim
              : WebColors.accent,
          tooltip: 'Subtitle: $_subtitleMode (ketuk untuk ganti)',
          onPressed: _cycleSubtitleMode,
        ),
      ],
    );
  }

  Widget _buildActionPills(Duration duration) {
    final player = deps.player;
    final speed = _speeds[_speedIndex];
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton(
          style: surfacePillStyle(),
          onPressed: _cycleSpeed,
          child: Text('${speed}x'),
        ),
        FilledButton(
          style: surfacePillStyle(),
          onPressed: () async {
            final current = player.current;
            if (current == null) return;
            final ok = await _downloadCurrentTrack(current);
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    ok
                        ? 'Terunduh: ${current.track.title}'
                        : 'Gagal mengunduh: ${current.track.title}',
                  ),
                ),
              );
            }
          },
          child: const Text('Unduh'),
        ),
        FilledButton(
          style: (player.hasSegment || _trimOpen)
              ? pinkPillStyle()
              : surfacePillStyle(),
          onPressed: () {
            if (_trimOpen) {
              setState(() => _trimOpen = false);
            } else {
              _openTrim(duration);
            }
          },
          child: const Text('Potong'),
        ),
        FilledButton(
          style: _queueOpen ? pinkPillStyle() : surfacePillStyle(),
          onPressed: () => setState(() => _queueOpen = !_queueOpen),
          child: Text('Antrean (${player.queue.length})'),
        ),
      ],
    );
  }

  Future<bool> _downloadCurrentTrack(QueueItem current) async {
    try {
      final file = await deps.downloads.downloadTrack(
        current.work,
        current.track,
      );
      var size = 0;
      try {
        size = await file.length();
      } catch (_) {}
      await deps.store.recordDownload(
        DownloadRecord(
          workId: current.work.id,
          workTitle: current.work.title,
          trackHash: current.track.hash,
          trackTitle: current.track.title,
          fileName: file.path.split('/').last,
          sizeBytes: size,
          savedAt: DateTime.now(),
        ),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Widget _buildSleepTimer() {
    final player = deps.player;
    final endOfTrack = player.sleepEndOfTrack;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'Timer tidur',
              style: bodyStyle(size: 14, color: WebColors.dim),
            ),
            const SizedBox(width: 8),
            _sleepChip(
              'Mati',
              _sleepMinutes == 0 && !endOfTrack,
              _cancelSleep,
            ),
            _sleepChip('Akhir lagu', endOfTrack, _setSleepEndOfTrack),
          ],
        ),
        // v0.9.3 (item 13): slider durasi bebas 5–120 menit (langkah
        // 5 menit) menggantikan pilihan tetap [0, 15, 30, 60].
        // Timer dipasang saat jari dilepas (onChangeEnd), bukan tiap
        // geseran — supaya timer tidak di-reset berkali-kali.
        Row(
          children: [
            Expanded(
              child: SliderTheme(
                data: const SliderThemeData(
                  trackHeight: 6,
                  thumbShape: RoundSliderThumbShape(enabledThumbRadius: 9),
                  overlayShape: RoundSliderOverlayShape(overlayRadius: 16),
                  activeTrackColor: WebColors.accent,
                  inactiveTrackColor: WebColors.surface2,
                  thumbColor: Colors.white,
                ),
                child: Slider(
                  value: _sleepSliderMinutes.toDouble(),
                  min: 5,
                  max: 120,
                  divisions: 23,
                  label: '$_sleepSliderMinutes mnt',
                  onChanged: (v) => setState(
                    () => _sleepSliderMinutes = v.round(),
                  ),
                  onChangeEnd: (v) => _setSleepTimer(v.round()),
                ),
              ),
            ),
            SizedBox(
              width: 68,
              child: Text(
                _sleepMinutes > 0
                    ? '$_sleepMinutes mnt'
                    : '$_sleepSliderMinutes mnt',
                textAlign: TextAlign.center,
                style: bodyStyle(size: 13, color: WebColors.dim),
              ),
            ),
          ],
        ),
        if (player.hasSleepTimer)
          StreamBuilder<Duration>(
            stream: player.positionStream,
            builder: (context, _) {
              final left = player.sleepRemaining;
              if (left == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Berhenti dalam ${formatDuration(left)}',
                  style: const TextStyle(
                    color: WebColors.accentDim,
                    fontSize: 13,
                  ),
                ),
              );
            },
          ),
        if (endOfTrack)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Berhenti di akhir lagu ini',
              style: TextStyle(
                color: WebColors.accentDim,
                fontSize: 13,
              ),
            ),
          ),
      ],
    );
  }

  Widget _sleepChip(String label, bool active, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: active ? WebColors.accent : WebColors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active ? WebColors.accent : WebColors.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: active ? Colors.white : WebColors.dim,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSubtitleControls() {
    const modes = [
      ('mati', 'Mati'),
      ('asli', 'Asli'),
      ('indonesia', 'Indonesia'),
    ];
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: WebColors.surface,
            border: Border.all(color: WebColors.border),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: modes.map((m) {
              final active = _subtitleMode == m.$1;
              return Padding(
                padding: const EdgeInsets.only(right: 4),
                child: GestureDetector(
                  onTap: () => _setSubtitleMode(m.$1),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color:
                          active ? WebColors.accent : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      m.$2,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: active ? Colors.white : WebColors.dim,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        if (_subtitleMode != 'indonesia' && _lines.isNotEmpty) ...[
          const SizedBox(width: 8),
          FilledButton(
            style: surfacePillStyle(),
            onPressed: _translating
                ? null
                : () {
                    _setSubtitleMode('indonesia');
                  },
            child: _translating
                ? const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 6),
                      Text('Menerjemahkan…'),
                    ],
                  )
                : const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.translate, size: 15),
                      SizedBox(width: 4),
                      Text('Terjemahkan'),
                    ],
                  ),
          ),
        ],
      ],
    );
  }

  Widget _buildCueList(int activeIndex, double scale) {
    if (_subtitleLoading) {
      return const Center(
        child: CircularProgressIndicator(color: WebColors.accent),
      );
    }
    if (_lines.isEmpty) {
      return Text(
        _subtitleError ?? 'Track ini tidak punya subtitle yang cocok.',
        textAlign: TextAlign.center,
        style: bodyStyle(size: 14, color: WebColors.dim),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // v0.9.5: status jujur saat model Cina sedang diunduh
        // otomatis — progres + waktu berlalu langsung dari service
        // (ListenableBuilder supaya langkahnya hidup), bukan subtitle
        // Cina yang disamarkan sebagai Indonesia.
        if (_downloadingChineseModel)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ListenableBuilder(
              listenable: deps.modelDownloadService,
              builder: (context, _) {
                final svc = deps.modelDownloadService;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Mengunduh model Cina…',
                            style: TextStyle(
                              color: WebColors.accentDim,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            '${svc.step} '
                            '(${formatDuration(svc.elapsed)})',
                            style: const TextStyle(
                              color: WebColors.dim,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        // v0.9.5: unduhan model Cina gagal — alasan dari service +
        // aksi coba lagi (bukan diam-diam menampilkan teks asli).
        if (_modelDownloadFailed && !_downloadingChineseModel)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Unduhan model Cina gagal: '
                  '${deps.modelDownloadService.lastError ?? deps.modelDownloadService.step}',
                  style: const TextStyle(
                    color: WebColors.accentDim,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: _retryChineseModelDownload,
                  child: const Text('Coba unduh lagi'),
                ),
              ],
            ),
          ),
        if (_translateFailed && !_downloadingChineseModel)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Terjemahan gagal dibuat; subtitle asli tetap ditampilkan.',
                  style: TextStyle(color: WebColors.accentDim, fontSize: 12),
                ),
                // v0.9.5: kegagalan karena model Cina belum ada —
                // tampilkan alasannya + tombol unduh model Cina.
                if (_needsChineseModel) ...[
                  const SizedBox(height: 2),
                  Text(
                    deps.modelDownloadService.chineseFailed
                        ? deps.modelDownloadService.step
                        : 'Model Cina belum tersedia di HP ini.',
                    style: const TextStyle(
                      color: WebColors.accentDim,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: _retryChineseModelDownload,
                    child: const Text('Unduh model Cina'),
                  ),
                ],
              ],
            ),
          ),
        if (_offlineModelsMissing)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Model terjemahan offline belum diunduh — buka Pengaturan → '
              'Terjemahan offline → Unduh model. Subtitle tampil Jepang dulu.',
              style: TextStyle(color: WebColors.accentDim, fontSize: 12),
            ),
          ),
        Container(
          constraints: const BoxConstraints(maxHeight: 288),
          decoration: BoxDecoration(
            color: WebColors.surface,
            border: Border.all(color: WebColors.border),
            borderRadius: BorderRadius.circular(16),
          ),
          child: ListView.builder(
            controller: _cueScrollController,
            shrinkWrap: true,
            itemCount: _lines.length,
            itemBuilder: (context, i) {
              final line = _lines[i];
              final isActive = i == activeIndex;
              final primary = _primaryText(i);
              final secondary = _secondaryText(i);
              return Container(
                color: isActive ? WebColors.surface2 : Colors.transparent,
                child: InkWell(
                  onTap: () => deps.player.seek(line.start),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 52,
                          child: Text(
                            formatDuration(line.start),
                            style: bodyStyle(
                              size: 12,
                              color: WebColors.dim,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                primary,
                                style: TextStyle(
                                  fontSize: 14 * scale,
                                  color: isActive
                                      ? WebColors.text
                                      : WebColors.dim,
                                ),
                              ),
                              if (secondary != null)
                                Text(
                                  secondary,
                                  style: TextStyle(
                                    fontSize: 13 * scale,
                                    color: WebColors.dim,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTrimPanel(Duration duration) {
    final maxMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds.toDouble()
        : 1.0;
    final validation = _trimValidation();
    final segment = _trimEnd - _trimStart;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: WebColors.surface,
        border: Border.all(color: WebColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Potong audio',
                  style: soraStyle(size: 14, weight: FontWeight.bold),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 20),
                color: WebColors.dim,
                onPressed: () => setState(() => _trimOpen = false),
              ),
            ],
          ),
          Center(
            child: Text(
              '${formatDuration(_trimStart)} → ${formatDuration(_trimEnd)}',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Center(
            child: Text(
              'Durasi potongan ${formatDuration(segment)}'
              '${deps.player.hasSegment ? ' · potongan sedang aktif' : ''}',
              style: bodyStyle(size: 12, color: WebColors.dim),
            ),
          ),
          const SizedBox(height: 12),
          _trimRow(
            'Mulai',
            _trimStart.inMilliseconds.toDouble(),
            maxMs,
            _trimStartController,
            (v) {
              setState(() {
                _trimStart = Duration(milliseconds: v.toInt());
                _trimStartController.text = formatDuration(_trimStart);
              });
            },
            () => _applyTrimField(true),
          ),
          _trimRow(
            'Akhir',
            _trimEnd.inMilliseconds.toDouble(),
            maxMs,
            _trimEndController,
            (v) {
              setState(() {
                _trimEnd = Duration(milliseconds: v.toInt());
                _trimEndController.text = formatDuration(_trimEnd);
              });
            },
            () => _applyTrimField(false),
          ),
          if (validation != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                validation,
                style: const TextStyle(
                  color: WebColors.accentDim,
                  fontSize: 12,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Checkbox(
                value: _trimLoop,
                onChanged: (v) => setState(() => _trimLoop = v ?? false),
              ),
              const Text('Ulangi potongan (loop)'),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              pinkButton('Putar potongan', _playSegment),
              FilledButton(
                style: surfacePillStyle(),
                onPressed: _trimBusy ? null : _downloadSegmentWav,
                child: _trimBusy
                    ? const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 6),
                          Text('Memotong…'),
                        ],
                      )
                    : const Text('Unduh potongan (WAV)'),
              ),
              if (deps.player.hasSegment)
                FilledButton(
                  style: surfacePillStyle(),
                  onPressed: () {
                    deps.player.clearSegment();
                    setState(() => _trimNote = null);
                  },
                  child: const Text('Matikan potongan'),
                ),
            ],
          ),
          if (_trimNote != null) ...[
            const SizedBox(height: 8),
            Text(
              _trimNote!,
              style: bodyStyle(size: 12, color: WebColors.dim),
            ),
          ],
          const SizedBox(height: 8),
          const Text(
            'Potongan diputar dari audio yang sudah dimuat; file WAV '
            'dibuat di HP dari file WAV yang sudah diunduh.',
            style: TextStyle(color: WebColors.dim, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _trimRow(
    String label,
    double value,
    double max,
    TextEditingController controller,
    ValueChanged<double> onSlider,
    VoidCallback onFieldSubmitted,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Text(
            label,
            style: bodyStyle(size: 12, color: WebColors.dim),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: const SliderThemeData(
              trackHeight: 6,
              thumbShape: RoundSliderThumbShape(enabledThumbRadius: 9),
              activeTrackColor: WebColors.accent,
              inactiveTrackColor: WebColors.surface2,
              thumbColor: Colors.white,
            ),
            child: Slider(
              value: value.clamp(0, max),
              max: max,
              divisions: (max ~/ 500).clamp(1, 10000),
              onChanged: onSlider,
            ),
          ),
        ),
        SizedBox(
          width: 64,
          child: TextField(
            controller: controller,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
              contentPadding: EdgeInsets.symmetric(
                horizontal: 4,
                vertical: 8,
              ),
            ),
            onSubmitted: (_) => onFieldSubmitted(),
          ),
        ),
      ],
    );
  }
}
