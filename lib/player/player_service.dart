import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../models/work.dart';

/// Satu item antrean: satu track audio dari satu work.
class QueueItem {
  const QueueItem({required this.work, required this.track});
  final Work work;
  final TrackNode track;

  String get title => track.title;
  String get workTitle => work.title;
}

/// Layanan pemutar: just_audio + background.
/// URL stream sudah mengandung token (?token=) atau mediaStreamUrl dari
/// node track. Kalau file sudah diunduh, pemutar memakai file lokal.
/// v0.4.0: ChangeNotifier (mini player / full player refresh saat track
/// berganti), sisa sleep timer, dan segmen potong audio (trim).
class PlayerService extends ChangeNotifier {
  PlayerService() : _player = AudioPlayer() {
    _positionSub = _player.positionStream.listen(_onPosition);
  }

  final AudioPlayer _player;
  final List<QueueItem> _queue = [];
  int _index = -1;
  QueueItem? _current;
  Timer? _sleepTimer;
  DateTime? _sleepEndsAt;
  String? _localPathOverride;

  /// Segmen potong audio aktif (null = tidak ada segmen).
  Duration? segmentStart;
  Duration? segmentEnd;
  bool segmentLoop = false;

  StreamSubscription<Duration>? _positionSub;

  void _onPosition(Duration pos) {
    final end = segmentEnd;
    final start = segmentStart;
    if (end == null || start == null) return;
    if (pos >= end) {
      if (segmentLoop) {
        unawaited(_player.seek(start));
      } else {
        // Berhenti di akhir segmen, kembali ke awal segmen.
        unawaited(_player.pause().then((_) => _player.seek(start)));
      }
    }
  }

  void setSegment(Duration start, Duration end, {bool loop = false}) {
    segmentStart = start;
    segmentEnd = end;
    segmentLoop = loop;
    notifyListeners();
  }

  void clearSegment() {
    segmentStart = null;
    segmentEnd = null;
    segmentLoop = false;
    notifyListeners();
  }

  bool get hasSegment => segmentStart != null && segmentEnd != null;

  /// Sisa waktu sleep timer (null kalau tidak aktif).
  Duration? get sleepRemaining {
    final end = _sleepEndsAt;
    if (end == null || !hasSleepTimer) return null;
    final left = end.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  DateTime? get sleepEndsAt => _sleepEndsAt;

  AudioPlayer get player => _player;
  List<QueueItem> get queue => List.unmodifiable(_queue);
  int get currentIndex => _index;
  QueueItem? get current => _current;

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  Stream<SequenceState?> get sequenceStateStream =>
      _player.sequenceStateStream;

  Duration? get duration => _player.duration;

  Future<void> playQueue(
    List<QueueItem> items,
    int startIndex, {
    required String Function(QueueItem item) streamUrlFor,
    String? Function(QueueItem item)? localPathFor,
  }) async {
    _queue
      ..clear()
      ..addAll(items);
    _index = startIndex;
    await _playCurrent(
      streamUrlFor: streamUrlFor,
      localPathFor: localPathFor,
    );
  }

  Future<void> _playCurrent({
    required String Function(QueueItem item) streamUrlFor,
    String? Function(QueueItem item)? localPathFor,
  }) async {
    if (_index < 0 || _index >= _queue.length) return;
    final item = _queue[_index];
    _current = item;
    // Track baru: segmen potong tidak ikut pindah track.
    clearSegment();
    _localPathOverride = localPathFor?.call(item);
    final local = _localPathOverride;
    final source = local != null
        ? AudioSource.file(
            local,
            tag: MediaItem(
              id: '${item.work.id}/${item.track.hash}',
              title: item.track.title,
              album: item.work.title,
              artist: item.work.vas.isNotEmpty
                  ? item.work.vas.map((v) => v.name).join(', ')
                  : (item.work.circle?.name ?? ''),
            ),
          )
        : AudioSource.uri(
            Uri.parse(streamUrlFor(item)),
            tag: MediaItem(
              id: '${item.work.id}/${item.track.hash}',
              title: item.track.title,
              album: item.work.title,
              artist: item.work.vas.isNotEmpty
                  ? item.work.vas.map((v) => v.name).join(', ')
                  : (item.work.circle?.name ?? ''),
            ),
          );
    await _player.setAudioSource(source);
    await _player.play();
    notifyListeners();
  }

  Future<void> playIndex(
    int index, {
    required String Function(QueueItem item) streamUrlFor,
    String? Function(QueueItem item)? localPathFor,
  }) async {
    if (index < 0 || index >= _queue.length) return;
    _index = index;
    await _playCurrent(streamUrlFor: streamUrlFor, localPathFor: localPathFor);
  }

  Future<void> next({
    required String Function(QueueItem item) streamUrlFor,
    String? Function(QueueItem item)? localPathFor,
  }) async {
    if (_index + 1 < _queue.length) {
      await playIndex(_index + 1,
          streamUrlFor: streamUrlFor, localPathFor: localPathFor);
    }
  }

  Future<void> previous({
    required String Function(QueueItem item) streamUrlFor,
    String? Function(QueueItem item)? localPathFor,
  }) async {
    if (_index > 0) {
      await playIndex(_index - 1,
          streamUrlFor: streamUrlFor, localPathFor: localPathFor);
    }
  }

  Future<void> togglePlayPause() async {
    if (_player.playing) {
      await _player.pause();
    } else {
      await _player.play();
    }
  }

  Future<void> seek(Duration position) => _player.seek(position);

  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  Future<void> setSleepTimer(Duration duration, VoidCallback onDone) async {
    _sleepTimer?.cancel();
    _sleepEndsAt = DateTime.now().add(duration);
    _sleepTimer = Timer(duration, () async {
      _sleepEndsAt = null;
      await _player.pause();
      onDone();
      notifyListeners();
    });
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepEndsAt = null;
    notifyListeners();
  }

  bool get hasSleepTimer => _sleepTimer?.isActive ?? false;

  /// Berhenti total dan kosongkan antrean (tombol X di mini player).
  Future<void> stop() async {
    clearSegment();
    await _player.stop();
    _queue.clear();
    _index = -1;
    _current = null;
    _localPathOverride = null;
    notifyListeners();
  }

  @override
  Future<void> dispose() async {
    _sleepTimer?.cancel();
    await _positionSub?.cancel();
    await _player.dispose();
    super.dispose();
  }
}
