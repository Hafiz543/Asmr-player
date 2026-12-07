// Test v0.4.0 (web-mirror): formatter, token desain, model playlist /
// riwayat / unduhan, AppStore baru, backup (token TIDAK ikut), dan
// potong WAV murni.
import 'dart:convert';
import 'dart:typed_data';

import 'package:asmr_player/models/library.dart';
import 'package:asmr_player/models/work.dart';
import 'package:asmr_player/player/trim.dart';
import 'package:asmr_player/services/app_store.dart';
import 'package:asmr_player/services/update_checker.dart';
import 'package:asmr_player/ui/format.dart';
import 'package:asmr_player/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WAV PCM16 mono 8000 Hz sintetis sepanjang [seconds] detik.
Uint8List makeWav({int seconds = 2, int sampleRate = 8000}) {
  final dataSize = seconds * sampleRate * 2;
  final total = 44 + dataSize;
  final b = ByteData(total);
  void str(int off, String s) {
    for (var i = 0; i < s.length; i++) {
      b.setUint8(off + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  b.setUint32(4, total - 8, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little); // PCM
  b.setUint16(22, 1, Endian.little); // mono
  b.setUint32(24, sampleRate, Endian.little);
  b.setUint32(28, sampleRate * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  str(36, 'data');
  b.setUint32(40, dataSize, Endian.little);
  return b.buffer.asUint8List();
}

void main() {
  group('Formatter ala web', () {
    test('angka id-ID pakai titik ribuan', () {
      expect(formatIdNumber(62978), '62.978');
      expect(formatIdNumber(1234), '1.234');
      expect(formatIdNumber(42), '42');
    });

    test('durasi m:ss dan h:mm:ss', () {
      expect(formatDuration(const Duration(seconds: 86)), '1:26');
      expect(formatDuration(const Duration(seconds: 342)), '5:42');
      expect(formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
          '1:02:03');
    });

    test('ukuran file', () {
      expect(formatSize(800), '800 B');
      expect(formatSize(2048), '2 KB');
      expect(formatSize(12 * 1024 * 1024 + 512 * 1024), '12.5 MB');
      expect(formatSize(2 * 1024 * 1024 * 1024), '2.0 GB');
    });

    test('tanggal id-ID', () {
      expect(
        formatIdDateTime(DateTime(2026, 12, 6, 23, 54)),
        '6 Des 23:54',
      );
      expect(backupFileName(DateTime(2026, 12, 6)), 'suara-asmr-backup-2026-12-06.json');
    });
  });

  group('Token desain web', () {
    // v0.5.0: target cerminan BUKAN lagi web Suara ASMR Server (gelap
    // + pink), melainkan situs asli asmr.one (terang + biru).
    test('warna sama persis dengan spec asmr.one', () {
      expect(WebColors.bg, const Color(0xFFF5F5F7));
      expect(WebColors.surface, const Color(0xFFFFFFFF));
      expect(WebColors.surface2, const Color(0xFFECEEF1));
      expect(WebColors.text, const Color(0xFF1A1A1A));
      expect(WebColors.dim, const Color(0xFF757575));
      expect(WebColors.border, const Color(0xFFE0E0E0));
      expect(WebColors.accent, const Color(0xFF2196F3));
      expect(WebColors.accentDim, const Color(0xFF1565C0));
    });
  });

  group('Model playlist / riwayat / unduhan', () {
    test('Playlist round-trip JSON', () {
      const pl = Playlist(id: '1', name: 'Malam', tracks: [
        PlaylistTrack(
          workId: 1426915,
          workTitle: 'Karya A',
          trackHash: '1426915/0',
          trackTitle: '01.mp3',
          durationMs: 86000,
        ),
      ]);
      final back = Playlist.fromJson(pl.toJson());
      expect(back.name, 'Malam');
      expect(back.tracks.first.key, '1426915/1426915/0');
      expect(back.tracks.first.durationMs, 86000);
    });

    test('HistoryEntry round-trip JSON', () {
      final e = HistoryEntry(
        workId: 7,
        workTitle: 'Karya B',
        trackHash: '7/0',
        trackTitle: '02.mp3',
        positionMs: 86000,
        durationMs: 342000,
        savedAt: DateTime(2026, 12, 6, 23, 54),
      );
      final back = HistoryEntry.fromJson(e.toJson());
      expect(back.positionMs, 86000);
      expect(back.savedAt, DateTime(2026, 12, 6, 23, 54));
    });

    test('decodeJsonList: entri rusak dilewati', () {
      final out = decodeJsonList<Playlist>(
        '[{"id":"1","name":"Ok"}, "bukan map", 42]',
        Playlist.fromJson,
      );
      expect(out.length, 1);
      expect(out.first.name, 'Ok');
      expect(decodeJsonList<Playlist>('bukan json', Playlist.fromJson),
          isEmpty);
    });
  });

  group('AppStore v0.4: playlist, riwayat, subtitle, backup', () {
    test('playlist CRUD + duplikat ditolak', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.playlists, isEmpty);
      final pl = await store.createPlaylist('Favoritku');
      expect(pl.name, 'Favoritku');
      const track = PlaylistTrack(
        workId: 1,
        workTitle: 'A',
        trackHash: '1/0',
        trackTitle: '01.mp3',
      );
      expect(await store.addTrackToPlaylist(pl.id, track), isTrue);
      expect(await store.addTrackToPlaylist(pl.id, track), isFalse);
      expect(store.playlists.first.tracks.length, 1);
      await store.removeTrackFromPlaylist(pl.id, track.key);
      expect(store.playlists.first.tracks, isEmpty);
      await store.renamePlaylist(pl.id, 'Baru');
      expect(store.playlists.first.name, 'Baru');
      await store.deletePlaylist(pl.id);
      expect(store.playlists, isEmpty);
    });

    test('riwayat maks 40, terbaru dulu, hapus per entri', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      for (var i = 0; i < 45; i++) {
        await store.saveHistoryEntry(
          HistoryEntry(
            workId: i,
            workTitle: 'Karya $i',
            trackHash: '$i/0',
            trackTitle: 't.mp3',
            savedAt: DateTime(2026, 12, 6),
          ),
        );
      }
      expect(store.historyEntries.length, 40);
      expect(store.historyEntries.first.workId, 44);
      await store.removeHistoryEntry('44/44/0');
      expect(store.historyEntries.length, 39);
      await store.clearHistoryEntries();
      expect(store.historyEntries, isEmpty);
    });

    test('subtitle mode & skala default + diubah', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.subtitleMode, 'asli');
      expect(store.subtitleScale, 1.0);
      expect(store.subtitleDual, isTrue);
      await store.setSubtitleMode('indonesia');
      await store.setSubtitleScale(1.4);
      await store.setSubtitleDual(false);
      expect(store.subtitleMode, 'indonesia');
      expect(store.subtitleScale, 1.4);
      expect(store.subtitleDual, isFalse);
      expect(store.subtitleSize, closeTo(22.4, 0.01));
    });

    test('favorit menyimpan Work lengkap (offline)', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      const work = Work(id: 1426915, title: 'Karya A');
      await store.setFavorite(work, true);
      expect(store.isFavorite(1426915), isTrue);
      expect(store.favoriteWorks.map((w) => w.title), ['Karya A']);
      await store.setFavorite(work, false);
      expect(store.favoriteWorks, isEmpty);
    });

    test('backup: format web, token TIDAK ikut diekspor', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.setAccountToken('RAHASIA-TOKEN-123');
      await store.createPlaylist('P1');
      await store.setFavorite(
        const Work(id: 1, title: 'A'),
        true,
      );
      final json = store.exportBackup();
      expect(json['app'], 'suara-asmr');
      expect(json['version'], 1);
      expect(jsonEncode(json).contains('RAHASIA-TOKEN-123'), isFalse);
      expect(jsonEncode(json).contains('accountToken'), isFalse);
    });

    test('backup: impor memulihkan playlist + favorit', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.createPlaylist('P1');
      final json = jsonEncode(store.exportBackup());
      SharedPreferences.setMockInitialValues({});
      final store2 = await AppStore.load();
      final counts = await store2.importBackup(json);
      expect(counts['playlists'], 1);
      expect(store2.playlists.first.name, 'P1');
      await expectLater(
        store2.importBackup('{"app":"lain"}'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Potong WAV (sliceWav)', () {
    test('potong 0.5–1.5 dtk dari WAV 2 dtk', () {
      final wav = makeWav(seconds: 2);
      final sliced = sliceWav(
        wav,
        const Duration(milliseconds: 500),
        const Duration(milliseconds: 1500),
      );
      expect(sliced, isNotNull);
      // 1 detik * 8000 Hz * 2 byte = 16000 byte PCM + header 44.
      expect(sliced!.length, 44 + 16000);
      expect(String.fromCharCodes(sliced.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(sliced.sublist(8, 12)), 'WAVE');
      final data = ByteData.view(sliced.buffer);
      expect(data.getUint32(40, Endian.little), 16000);
    });

    test('bukan WAV / segmen tidak valid -> null', () {
      expect(
        sliceWav(
          Uint8List.fromList(List.filled(100, 0)),
          Duration.zero,
          const Duration(seconds: 1),
        ),
        isNull,
      );
      final wav = makeWav(seconds: 2);
      expect(
        sliceWav(
          wav,
          const Duration(seconds: 1),
          const Duration(seconds: 1),
        ),
        isNull,
      );
    });
  });

  group('Versi v0.9.0', () {
    test('konstanta update checker cocok dengan pubspec', () {
      expect(kAppVersion, '0.9.0');
      expect(kAppBuildNumber, 13);
    });
  });
}
