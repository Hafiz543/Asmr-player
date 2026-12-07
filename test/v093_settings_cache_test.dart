import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:asmr_player/api/asmr_api.dart';
import 'package:asmr_player/models/work.dart';
import 'package:asmr_player/services/app_store.dart';
import 'package:asmr_player/services/audio_cache.dart';
import 'package:asmr_player/services/download_service.dart';
import 'package:asmr_player/ui/theme.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.9.3 — area Pengaturan / penyimpanan / cache / unduhan:
/// item 21 (tag blacklist), item 4 (mode subtitle tersimpan),
/// item 11 (tema gelap + penyimpanan themeMode),
/// item 18 (AudioCache + download dari cache),
/// item 20 (streamingQuality — saklar perilaku pemutar),
/// item 23 (folder unduhan eksternal + .nomedia).
///
/// Item 19 (galeri) hanya recon live API — tidak ada kode galeri di
/// sini; hasil recon ada di laporan build (contoh: RJ276179).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const work = Work(id: 276179, title: 'Work tes');
  TrackNode track(String title, {String hash = 'h1'}) => TrackNode(
        type: 'audio',
        title: title,
        hash: hash,
        mediaStreamUrl: 'https://cdn.example/$hash.mp3',
      );

  Future<Directory> tempDir(String name) async {
    final dir = await Directory.systemTemp.createTemp('v093_$name');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    return dir;
  }

  group('item 21 — blockedTagIds di AppStore', () {
    test('default kosong; tambah/hapus/set persisten', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.blockedTagIds, isEmpty);

      await store.addBlockedTagId(37);
      expect(store.blockedTagIds, {37});
      expect(store.isTagBlocked(37), isTrue);
      expect(store.isTagBlocked(38), isFalse);

      await store.addBlockedTagId(122);
      await store.setBlockedTagId(37, false);
      expect(store.blockedTagIds, {122});

      // Persisten antar load (pola sama seperti favorit).
      final store2 = await AppStore.load();
      expect(store2.blockedTagIds, {122});
    });

    test('nilai bukan angka di SharedPreferences dilewati', () async {
      SharedPreferences.setMockInitialValues({
        'blocked_tag_ids': ['37', 'bukan-angka', '12'],
      });
      final store = await AppStore.load();
      expect(store.blockedTagIds, {37, 12});
    });

    test('ikut backup lalu pulih', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.addBlockedTagId(37);
      await store.addBlockedTagId(122);
      final json = store.exportBackup();
      expect(
        (json['settings'] as Map)['blockedTagIds'],
        containsAll([37, 122]),
      );

      SharedPreferences.setMockInitialValues({});
      final store2 = await AppStore.load();
      await store2.importBackup(jsonEncode(json));
      expect(store2.blockedTagIds, {37, 122});
    });
  });

  group('item 4 — mode subtitle tersimpan (store.setSubtitleMode)', () {
    test('default asli; roundtrip mati/indonesia; nilai rusak → asli',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.subtitleMode, 'asli');

      await store.setSubtitleMode('mati');
      expect(store.subtitleMode, 'mati');
      await store.setSubtitleMode('indonesia');
      expect(store.subtitleMode, 'indonesia');

      SharedPreferences.setMockInitialValues({
        'subtitle_mode': 'bukan-mode',
      });
      final store2 = await AppStore.load();
      expect(store2.subtitleMode, 'asli');
    });
  });

  group('item 11 — tema gelap + penyimpanan themeMode', () {
    test('default system; roundtrip gelap/terang; nilai rusak → system',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.themeMode, 'system');

      await store.setThemeMode('dark');
      expect(store.themeMode, 'dark');
      await store.setThemeMode('light');
      expect(store.themeMode, 'light');
      await store.setThemeMode('bukan-tema');
      expect(store.themeMode, 'system');

      SharedPreferences.setMockInitialValues({'theme_mode': 'gelap'});
      final store2 = await AppStore.load();
      expect(store2.themeMode, 'system');
    });

    test('themeModeFromString memetakan ketiga nilai', () {
      expect(themeModeFromString('system'), ThemeMode.system);
      expect(themeModeFromString('light'), ThemeMode.light);
      expect(themeModeFromString('dark'), ThemeMode.dark);
      expect(themeModeFromString('apa pun'), ThemeMode.system);
    });

    test('webThemeDark gelap: bg #131016, aksen #ff5d73', () {
      final dark = webThemeDark();
      expect(dark.brightness, Brightness.dark);
      expect(dark.scaffoldBackgroundColor, DarkColors.bg);
      expect(DarkColors.bg.toARGB32(), 0xFF131016);
      expect(DarkColors.accent.toARGB32(), 0xFFFF5D73);
      expect(dark.colorScheme.primary, DarkColors.accent);
      expect(dark.colorScheme.surface, DarkColors.surface);
      expect(dark.colorScheme.onSurface, DarkColors.text);
      // Tema terang tidak berubah.
      final light = webTheme();
      expect(light.brightness, Brightness.light);
      expect(light.scaffoldBackgroundColor, WebColors.bg);
    });
  });

  group('item 20 — streamingQuality di AppStore + UI Pengaturan', () {
    test('default smooth; roundtrip quality/smooth; nilai rusak → smooth',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.streamingQuality, 'smooth');

      await store.setStreamingQuality('quality');
      expect(store.streamingQuality, 'quality');
      await store.setStreamingQuality('smooth');
      expect(store.streamingQuality, 'smooth');

      // Nilai lain apa pun jatuh ke 'smooth' (bawaan web).
      await store.setStreamingQuality('transcode-320k');
      expect(store.streamingQuality, 'smooth');

      SharedPreferences.setMockInitialValues({
        'streamingQuality': 'quality',
      });
      final store2 = await AppStore.load();
      expect(store2.streamingQuality, 'quality');

      SharedPreferences.setMockInitialValues({
        'streamingQuality': 'bukan-nilai',
      });
      final store3 = await AppStore.load();
      expect(store3.streamingQuality, 'smooth');
    });

    test('key SharedPreferences persis "streamingQuality"', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.setStreamingQuality('quality');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('streamingQuality'), 'quality');
    });

    test('ikut backup lalu pulih', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.setStreamingQuality('quality');
      final json = store.exportBackup();
      expect(
        (json['settings'] as Map)['streamingQuality'],
        'quality',
      );

      SharedPreferences.setMockInitialValues({});
      final store2 = await AppStore.load();
      await store2.importBackup(jsonEncode(json));
      expect(store2.streamingQuality, 'quality');
    });

    test('UI Pengaturan: seksi Pemutar + kedua opsi ter-wire ke store',
        () async {
      final src = await File('lib/ui/settings_page.dart').readAsString();
      expect(src, contains('Streaming quality'));
      expect(src, contains('Quality first'));
      expect(src, contains('Smooth first'));
      expect(src, contains('deps.store.streamingQuality'));
      expect(src, contains('deps.store.setStreamingQuality'));
      // Jujur di UI: bukan kualitas file.
      expect(src, contains('Bukan kualitas file'));
    });
  });

  group('item 18 — AudioCache', () {
    test('fileNameFor SAMA dengan DownloadService.fileNameFor', () async {
      final tmp = await tempDir('nama');
      final api = AsmrApi();
      final cache = AudioCache(
        api,
        cacheDirResolver: () async => Directory('${tmp.path}/cache'),
      );
      final dl = DownloadService(
        api,
        downloadDirResolver: () async => Directory('${tmp.path}/dl'),
      );
      final t = track('tr01_Lagu A.mp3');
      expect(cache.fileNameFor(work, t), dl.fileNameFor(work, t));
      expect(cache.fileNameFor(work, t), '276179_tr01_Lagu A.mp3');
    });

    test('workIdOfFileName mem-parsing prefix workId', () {
      expect(AudioCache.workIdOfFileName('276179_lagu.mp3'), 276179);
      expect(AudioCache.workIdOfFileName('abc.mp3'), isNull);
      expect(AudioCache.workIdOfFileName('tanpa-prefix'), isNull);
      expect(AudioCache.workIdOfFileName('.nomedia'), isNull);
    });

    test('cachePathFor null sebelum ada, path sesudah file ditulis',
        () async {
      final tmp = await tempDir('path');
      final cache = AudioCache(
        AsmrApi(),
        cacheDirResolver: () async => Directory('${tmp.path}/cache'),
      );
      final t = track('lagu.mp3');
      expect(await cache.cachePathFor(work, t), isNull);
      final file = await cache.cacheFile(work, t);
      await file.create(recursive: true);
      await file.writeAsBytes([1, 2, 3]);
      expect(await cache.cachePathFor(work, t), file.path);
      expect(await cache.isCached(work, t), isTrue);
    });

    test('maybeCacheTrack mengunduh sekali lalu memakai file yang ada',
        () async {
      final tmp = await tempDir('dl');
      var fetches = 0;
      final dio = Dio()..httpClientAdapter = _FakeAdapter([9, 8, 7], () {
          fetches++;
        });
      // Token palsu supaya ensureLoggedIn() tidak login guest sungguhan
      // (tidak ada jaringan di test); unduhannya sendiri lewat Dio palsu.
      final api = AsmrApi()..setToken('fake-test-token');
      final cache = AudioCache(
        api,
        dio: dio,
        cacheDirResolver: () async => Directory('${tmp.path}/cache'),
      );
      final t = track('lagu.mp3');
      final first = await cache.maybeCacheTrack(work, t);
      expect(first, isNotNull);
      expect(await first!.readAsBytes(), [9, 8, 7]);
      expect(fetches, 1);
      // Panggilan kedua tidak unduh ulang.
      final second = await cache.maybeCacheTrack(work, t);
      expect(second?.path, first.path);
      expect(fetches, 1);
    });

    test('maybeCacheTrack gagal jaringan → null, tidak throw', () async {
      final tmp = await tempDir('gagal');
      final dio = Dio()..httpClientAdapter = _FailingAdapter();
      final cache = AudioCache(
        AsmrApi(),
        dio: dio,
        cacheDirResolver: () async => Directory('${tmp.path}/cache'),
      );
      final result = await cache.maybeCacheTrack(work, track('x.mp3'));
      expect(result, isNull);
    });

    test('clearAudioCache menjaga favorit + download, hapus sisanya',
        () async {
      final tmp = await tempDir('clear');
      final cacheDir = Directory('${tmp.path}/cache');
      await cacheDir.create(recursive: true);
      await File('${cacheDir.path}/276179_fav.mp3').writeAsBytes([1]);
      await File('${cacheDir.path}/111_dl.mp3').writeAsBytes([2, 2]);
      await File('${cacheDir.path}/999_lain.mp3').writeAsBytes([3, 3, 3]);
      await File('${cacheDir.path}/.nomedia').writeAsString('');
      final cache = AudioCache(
        AsmrApi(),
        cacheDirResolver: () async => cacheDir,
      );
      expect(await cache.cacheSizeBytes(), 1 + 2 + 3);

      final deleted = await cache.clearAudioCache(
        favoriteWorkIds: {276179},
        downloadedFileNames: {'111_dl.mp3'},
      );
      expect(deleted, 1);
      expect(await File('${cacheDir.path}/276179_fav.mp3').exists(), isTrue);
      expect(await File('${cacheDir.path}/111_dl.mp3').exists(), isTrue);
      expect(await File('${cacheDir.path}/999_lain.mp3').exists(), isFalse);
      expect(await File('${cacheDir.path}/.nomedia').exists(), isTrue);
      expect(await cache.cacheSizeBytes(), 1 + 2);
    });

    test('cacheSizeBytes 0 kalau folder belum ada', () async {
      final tmp = await tempDir('kosong');
      final cache = AudioCache(
        AsmrApi(),
        cacheDirResolver: () async => Directory('${tmp.path}/belum-ada'),
      );
      expect(await cache.cacheSizeBytes(), 0);
      expect(
        await cache.clearAudioCache(
          favoriteWorkIds: {},
          downloadedFileNames: {},
        ),
        0,
      );
    });
  });

  group('item 18 + 23 — DownloadService', () {
    test('downloadTrack memakai cache tanpa jaringan', () async {
      final tmp = await tempDir('cachefirst');
      final cacheDir = Directory('${tmp.path}/cache');
      await cacheDir.create(recursive: true);
      final cached = File('${cacheDir.path}/276179_lagu.mp3');
      await cached.writeAsBytes([5, 5, 5, 5]);
      var fetches = 0;
      final dio = Dio()..httpClientAdapter = _FakeAdapter([0], () {
          fetches++;
        });
      final dl = DownloadService(
        AsmrApi(),
        dio: dio,
        audioCache: AudioCache(
          AsmrApi(),
          dio: dio,
          cacheDirResolver: () async => cacheDir,
        ),
        downloadDirResolver: () async {
          final d = Directory('${tmp.path}/Downloads');
          if (!await d.exists()) await d.create(recursive: true);
          return d;
        },
      );
      final t = track('lagu.mp3');
      var progress = -1.0;
      final file = await dl.downloadTrack(
        work,
        t,
        onProgress: (p) => progress = p,
      );
      expect(await file.readAsBytes(), [5, 5, 5, 5]);
      expect(progress, 1.0);
      expect(fetches, 0, reason: 'tidak boleh unduh ulang dari jaringan');
      expect(await dl.isDownloaded(work, t), isTrue);
    });

    test('folder unduhan menulis .nomedia; listDownloads mengabaikannya',
        () async {
      final tmp = await tempDir('nomedia');
      final dl = DownloadService(
        AsmrApi(),
        downloadDirResolver: () async => Directory('${tmp.path}/Downloads'),
      );
      // downloadDir menyiapkan folder + .nomedia (via resolver injeksi).
      final dir = await dl.downloadDir;
      expect(await File('${dir.path}/.nomedia').exists(), isTrue);
      await File('${dir.path}/276179_lagu.mp3').writeAsBytes([1]);
      final listed = await dl.listDownloads();
      expect(listed.map((f) => f.path.split('/').last), ['276179_lagu.mp3']);
      expect(await dl.downloadFolderPath, dir.path);
    });

    test('AudioCache.ensureDirWithNomedia membuat folder + .nomedia',
        () async {
      final tmp = await tempDir('ensure');
      final dir = await AudioCache.ensureDirWithNomedia(
        Directory('${tmp.path}/baru'),
      );
      expect(await dir.exists(), isTrue);
      expect(await File('${dir.path}/.nomedia').exists(), isTrue);
      // Dipanggil lagi: .nomedia yang sudah ada tidak ditimpa isinya.
      await File('${dir.path}/.nomedia').writeAsString('x');
      await AudioCache.ensureDirWithNomedia(dir);
      expect(await File('${dir.path}/.nomedia').readAsString(), 'x');
    });
  });
}

/// Adapter Dio palsu: setiap fetch mengembalikan [bytes] sebagai body.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.bytes, this.onFetch);
  final List<int> bytes;
  final void Function() onFetch;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    onFetch();
    return ResponseBody(
      Stream.value(Uint8List.fromList(bytes)),
      200,
      headers: {
        Headers.contentLengthHeader: ['${bytes.length}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Adapter Dio yang selalu gagal (simulasi tidak ada jaringan).
class _FailingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    throw DioException(requestOptions: options, type: DioExceptionType.unknown);
  }

  @override
  void close({bool force = false}) {}
}
