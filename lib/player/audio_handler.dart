// Notifikasi media + putar di background lewat audio_service
// LANGSUNG (v0.9.3, item 15).
//
// Latar: `just_audio_background` DIHAPUS v0.9.2 karena melempar
// "supports only a single player instance" di HP Fiz (v0.8.4,
// v0.9.0, v0.9.1) — JANGAN PERNAH dikembalikan. Error itu berasal
// dari plugin background itu sendiri, BUKAN dari `audio_service`,
// jadi jalur ini tidak membawa kembali error itu.
//
// Desain: handler ini HANYA pembungkus/penjembatan. SATU AudioPlayer
// seumur hidup aplikasi tetap milik `PlayerService` (tidak ada
// player kedua — handler tidak pernah membuat `AudioPlayer`):
//  - handler mengamati `PlayerService` (ChangeNotifier) + stream
//    player-nya, lalu mendorong `mediaItem` / `queue` /
//    `playbackState` ke audio_service, supaya Android menampilkan
//    notifikasi media (judul, cover, play/pause/next/prev, seek).
//  - perintah dari notifikasi (tombol / headset / Android Auto)
//    diteruskan balik ke metode publik `PlayerService` (`play()` /
//    `pause()` / `skipToNext()` / `skipToPrevious()` / `seek()`).
//
// Init dilakukan di `main()` lewat `initAsmrAudioService` —
// fire-and-forget + timeout, tidak pernah menahan frame pertama
// (pelajaran v0.1/v0.2: init audio sebelum runApp pernah membuat
// splash nyangkut). Kalau init gagal, aplikasi tetap jalan normal,
// hanya tanpa notifikasi.
//
// Izin POST_NOTIFICATIONS (Android 13+): dideklarasikan di
// AndroidManifest.xml. Notifikasi FGS tetap bisa jalan tanpa izin
// itu (service tetap dipromosikan), tapi TIDAK TAMPIL di drawer
// notifikasi sampai pengguna mengizinkan — karena itu handler
// meminta izin runtime sekali saat pemutaran pertama lewat
// `requestNotificationPermission()` (MethodChannel
// `com.fiz.asmrplayer/notification_permission`). Sisi native
// (MainActivity.kt: `Activity.requestPermissions` untuk
// POST_NOTIFICATIONS di API 33+) ditambahkan tahap integrasi v0.9.3.
// JANGAN tambah dependensi permission_handler diam-diam untuk ini:
// itu di luar lingkup v0.9.3 (pubspec hanya boleh tambah
// audio_service).
import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import 'player_service.dart';

/// AudioHandler pembungkus `PlayerService` (lihat doc file).
class AsmrAudioHandler extends BaseAudioHandler {
  AsmrAudioHandler(this._service, {required this.artUriFor}) {
    _service.addListener(_onServiceChanged);
    _onServiceChanged();
  }

  final PlayerService _service;

  /// Cover track untuk notifikasi (main() mengisinya dari
  /// `api.coverUrl(work.idPadded)` — service tidak tahu URL cover).
  final Uri Function(QueueItem item) artUriFor;

  /// Channel izin notifikasi runtime (sisi native ada di
  /// MainActivity.kt sejak integrasi v0.9.3).
  static const _permissionChannel = MethodChannel(
    'com.fiz.asmrplayer/notification_permission',
  );

  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  QueueItem? _lastItem;
  bool _permissionRequested = false;

  /// Minta izin POST_NOTIFICATIONS (Android 13+) sekali per sesi.
  /// Tidak pernah throw: channel belum ada / izin ditolak / platform
  /// bukan Android semuanya berakhir diam-diam — notifikasi FGS
  /// tetap jalan, hanya tidak tampil di drawer sampai izin diberikan
  /// manual di Pengaturan aplikasi.
  static Future<void> requestNotificationPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _permissionChannel.invokeMethod<bool>(
        'requestPostNotifications',
      );
    } catch (_) {
      // Sisi native belum ada, atau sistem menolak — bukan error
      // pemutaran; jangan ganggu pengguna dengan pesan.
    }
  }

  void _onServiceChanged() {
    _attachPlayerIfNeeded();
    final current = _service.current;
    if (current != _lastItem) {
      _lastItem = current;
      if (current == null) {
        mediaItem.add(null);
        queue.add(const <MediaItem>[]);
      } else {
        mediaItem.add(_toMediaItem(current));
        queue.add(
          _service.queue.map(_toMediaItem).toList(growable: false),
        );
      }
    }
    // Dorong state sinkron terbaru juga — event playing=true bisa
    // sudah lewat sebelum langganan stream dipasang.
    final player = _service.player;
    if (player != null) {
      _pushPlayerState(player.playerState, position: player.position);
    }
  }

  void _attachPlayerIfNeeded() {
    final player = _service.player;
    if (player == null || _playerStateSub != null) return;
    _playerStateSub = player.playerStateStream.listen(_onPlayerState);
    _positionSub = player.positionStream.listen(_onPosition);
    _durationSub = player.durationStream.listen(_onDuration);
    _pushPlayerState(player.playerState, position: player.position);
    if (player.duration != null) _pushDuration(player.duration);
  }

  void _onPlayerState(PlayerState state) {
    if (state.playing && !_permissionRequested) {
      // Fitur dipakai pertama kali: minta izin notifikasi runtime.
      _permissionRequested = true;
      unawaited(requestNotificationPermission());
    }
    _pushPlayerState(state);
  }

  void _onPosition(Duration position) {
    _pushPlayerState(
      _service.player?.playerState ??
          PlayerState(false, ProcessingState.idle),
      position: position,
    );
  }

  void _onDuration(Duration? duration) {
    _pushDuration(duration);
  }

  void _pushDuration(Duration? duration) {
    final item = mediaItem.valueOrNull;
    if (item == null || duration == null) return;
    if (item.duration == duration) return;
    mediaItem.add(item.copyWith(duration: duration));
  }

  void _pushPlayerState(PlayerState state, {Duration? position}) {
    final player = _service.player;
    final playing = state.playing;
    playbackState.add(
      PlaybackState(
        processingState: _toAudioProcessingState(state.processingState),
        playing: playing,
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        updatePosition: position ?? player?.position ?? Duration.zero,
        bufferedPosition: player?.bufferedPosition ?? Duration.zero,
        speed: player?.speed ?? 1.0,
        queueIndex: _service.currentIndex >= 0
            ? _service.currentIndex
            : null,
      ),
    );
  }

  static AudioProcessingState _toAudioProcessingState(
    ProcessingState state,
  ) {
    switch (state) {
      case ProcessingState.idle:
        return AudioProcessingState.idle;
      case ProcessingState.loading:
        return AudioProcessingState.loading;
      case ProcessingState.buffering:
        return AudioProcessingState.buffering;
      case ProcessingState.ready:
        return AudioProcessingState.ready;
      case ProcessingState.completed:
        return AudioProcessingState.completed;
    }
  }

  MediaItem _toMediaItem(QueueItem item) => MediaItem(
        id: item.track.hash,
        title: item.track.title,
        album: item.work.title,
        artUri: artUriFor(item),
        duration: _service.duration,
      );

  // ---- Perintah dari notifikasi / headset / Android Auto ----------

  @override
  Future<void> play() => _service.play();

  @override
  Future<void> pause() => _service.pause();

  @override
  Future<void> seek(Duration position) => _service.seek(position);

  @override
  Future<void> skipToNext() => _service.skipToNext();

  @override
  Future<void> skipToPrevious() => _service.skipToPrevious();

  @override
  Future<void> setSpeed(double speed) => _service.setSpeed(speed);

  @override
  Future<void> stop() async {
    await _service.stop();
    // Default BaseAudioHandler.stop(): processingState -> idle,
    // yang mematikan notifikasi di sisi platform.
    await super.stop();
  }

  /// Dipakai test (handler hidup seumur aplikasi di produksi).
  @visibleForTesting
  void dispose() {
    _service.removeListener(_onServiceChanged);
    unawaited(_playerStateSub?.cancel());
    unawaited(_positionSub?.cancel());
    unawaited(_durationSub?.cancel());
    _playerStateSub = null;
    _positionSub = null;
    _durationSub = null;
  }
}

/// Init audio_service (dipanggil main() — fire-and-forget, tidak
/// pernah menahan frame pertama). Mengembalikan handler, atau null
/// kalau init gagal (mis. platform tidak mendukung / plugin belum
/// siap) — aplikasi tetap jalan tanpa notifikasi.
Future<AsmrAudioHandler?> initAsmrAudioService(
  PlayerService service, {
  required Uri Function(QueueItem item) artUriFor,
}) async {
  try {
    final handler = await AudioService.init(
      builder: () => AsmrAudioHandler(service, artUriFor: artUriFor),
      config: const AudioServiceConfig(
        androidNotificationChannelId:
            'com.fiz.asmrplayer.channel.audio',
        androidNotificationChannelName: 'Pemutaran audio',
        androidNotificationChannelDescription:
            'Kontrol pemutaran Suara ASMR',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
        androidNotificationIcon: 'mipmap/ic_launcher',
      ),
    );
    return handler;
  } catch (_) {
    return null;
  }
}
