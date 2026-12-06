// Model data lokal: playlist, riwayat putar (dengan posisi), dan
// catatan unduhan. Disimpan sebagai JSON di SharedPreferences oleh
// AppStore. Format backup mengikuti web: {app:"suara-asmr", version:1}.
import 'dart:convert';

/// Satu track di dalam playlist.
class PlaylistTrack {
  const PlaylistTrack({
    required this.workId,
    required this.workTitle,
    required this.trackHash,
    required this.trackTitle,
    this.durationMs,
  });

  final int workId;
  final String workTitle;
  final String trackHash;
  final String trackTitle;
  final int? durationMs;

  String get key => '$workId/$trackHash';

  Map<String, dynamic> toJson() => {
        'workId': workId,
        'workTitle': workTitle,
        'trackHash': trackHash,
        'trackTitle': trackTitle,
        if (durationMs != null) 'durationMs': durationMs,
      };

  factory PlaylistTrack.fromJson(Map<String, dynamic> json) =>
      PlaylistTrack(
        workId: (json['workId'] as num?)?.toInt() ?? 0,
        workTitle: '${json['workTitle'] ?? ''}',
        trackHash: '${json['trackHash'] ?? ''}',
        trackTitle: '${json['trackTitle'] ?? ''}',
        durationMs: (json['durationMs'] as num?)?.toInt(),
      );
}

class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    this.tracks = const [],
  });

  final String id;
  final String name;
  final List<PlaylistTrack> tracks;

  Playlist copyWith({String? name, List<PlaylistTrack>? tracks}) =>
      Playlist(id: id, name: name ?? this.name, tracks: tracks ?? this.tracks);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'tracks': tracks.map((t) => t.toJson()).toList(),
      };

  factory Playlist.fromJson(Map<String, dynamic> json) {
    final raw = json['tracks'];
    return Playlist(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? 'Playlist'}',
      tracks: raw is List
          ? raw
              .whereType<Map<String, dynamic>>()
              .map(PlaylistTrack.fromJson)
              .toList()
          : const [],
    );
  }
}

/// Satu entri riwayat: track + posisi terakhir + tanggal. Maks 40,
/// terbaru dulu (seperti web).
class HistoryEntry {
  const HistoryEntry({
    required this.workId,
    required this.workTitle,
    required this.trackHash,
    required this.trackTitle,
    this.positionMs = 0,
    this.durationMs = 0,
    required this.savedAt,
  });

  final int workId;
  final String workTitle;
  final String trackHash;
  final String trackTitle;
  final int positionMs;
  final int durationMs;
  final DateTime savedAt;

  String get key => '$workId/$trackHash';

  Map<String, dynamic> toJson() => {
        'workId': workId,
        'workTitle': workTitle,
        'trackHash': trackHash,
        'trackTitle': trackTitle,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'savedAt': savedAt.millisecondsSinceEpoch,
      };

  factory HistoryEntry.fromJson(Map<String, dynamic> json) => HistoryEntry(
        workId: (json['workId'] as num?)?.toInt() ?? 0,
        workTitle: '${json['workTitle'] ?? ''}',
        trackHash: '${json['trackHash'] ?? ''}',
        trackTitle: '${json['trackTitle'] ?? ''}',
        positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
        savedAt: DateTime.fromMillisecondsSinceEpoch(
          (json['savedAt'] as num?)?.toInt() ?? 0,
        ),
      );
}

/// Catatan file yang sudah diunduh (supaya tab Unduhan bisa menampilkan
/// judul karya/track tanpa menebak dari nama file).
class DownloadRecord {
  const DownloadRecord({
    required this.workId,
    required this.workTitle,
    required this.trackHash,
    required this.trackTitle,
    required this.fileName,
    this.sizeBytes = 0,
    required this.savedAt,
  });

  final int workId;
  final String workTitle;
  final String trackHash;
  final String trackTitle;
  final String fileName;
  final int sizeBytes;
  final DateTime savedAt;

  Map<String, dynamic> toJson() => {
        'workId': workId,
        'workTitle': workTitle,
        'trackHash': trackHash,
        'trackTitle': trackTitle,
        'fileName': fileName,
        'sizeBytes': sizeBytes,
        'savedAt': savedAt.millisecondsSinceEpoch,
      };

  factory DownloadRecord.fromJson(Map<String, dynamic> json) =>
      DownloadRecord(
        workId: (json['workId'] as num?)?.toInt() ?? 0,
        workTitle: '${json['workTitle'] ?? ''}',
        trackHash: '${json['trackHash'] ?? ''}',
        trackTitle: '${json['trackTitle'] ?? ''}',
        fileName: '${json['fileName'] ?? ''}',
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        savedAt: DateTime.fromMillisecondsSinceEpoch(
          (json['savedAt'] as num?)?.toInt() ?? 0,
        ),
      );
}

/// Decode list JSON dengan aman: entri rusak dilewati, bukan crash.
List<T> decodeJsonList<T>(
  String? raw,
  T Function(Map<String, dynamic>) fromJson,
) {
  if (raw == null || raw.isEmpty) return <T>[];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return <T>[];
    final out = <T>[];
    for (final e in decoded) {
      if (e is Map<String, dynamic>) {
        try {
          out.add(fromJson(e));
        } catch (_) {}
      }
    }
    return out;
  } catch (_) {
    return <T>[];
  }
}

String encodeJsonList(List<Map<String, dynamic>> items) =>
    jsonEncode(items);
