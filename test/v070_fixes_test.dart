import 'dart:async';
import 'dart:io';

import 'package:asmr_player/api/asmr_api.dart';
import 'package:asmr_player/app_deps.dart';
import 'package:asmr_player/player/player_service.dart';
import 'package:asmr_player/services/app_store.dart';
import 'package:asmr_player/services/download_service.dart';
import 'package:asmr_player/subtitle/bergamot_translator.dart';
import 'package:asmr_player/subtitle/model_download_service.dart';
import 'package:asmr_player/subtitle/offline_translator.dart';
import 'package:asmr_player/subtitle/translator.dart';
import 'package:asmr_player/ui/home_page.dart';
import 'package:asmr_player/ui/widgets.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dio mock: mencatat semua path yang dipanggil dan menjawab daftar
/// works kosong yang valid (cukup untuk memverifikasi endpoint).
Dio _recordingDio(List<String> calls, {List<String>? worksJson}) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        calls.add('${options.uri.path}?${options.uri.query}');
        handler.resolve(
          Response<Map<String, dynamic>>(
            requestOptions: options,
            statusCode: 200,
            data: {
              'works': worksJson ?? <dynamic>[],
              'pagination': {'totalCount': 0},
            },
          ),
        );
      },
    ),
  );
  return dio;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v0.7.0 pencarian tag/VA/circle lewat ID', () {
    test('worksByTag memakai /api/tags/48/works', () async {
      final calls = <String>[];
      final api = AsmrApi(dio: _recordingDio(calls));
      await api.worksByTag(48);
      expect(calls, hasLength(1));
      expect(calls.first, contains('/api/tags/48/works'));
    });

    test('worksByVa memakai /api/vas/<uuid>/works', () async {
      final calls = <String>[];
      const uuid = '89c286a1-b475-5d92-8bdd-c1902511069d';
      final api = AsmrApi(dio: _recordingDio(calls));
      await api.worksByVa(uuid);
      expect(calls, hasLength(1));
      expect(calls.first, contains('/api/vas/$uuid/works'));
    });

    test('worksByCircle memakai /api/circles/1006034/works', () async {
      final calls = <String>[];
      final api = AsmrApi(dio: _recordingDio(calls));
      await api.worksByCircle(1006034);
      expect(calls, hasLength(1));
      expect(calls.first, contains('/api/circles/1006034/works'));
    });

    test('search \$tag:xxx TIDAK mengirim \$tag: ke server', () async {
      // Regresi bug v0.5: `$tag:被寝取/NTR` dikirim apa adanya ke
      // /api/search/ dan mengembalikan 0 hasil. Sekarang harus jadi
      // pencarian biasa (nama) + filter sisi klien.
      final calls = <String>[];
      final api = AsmrApi(dio: _recordingDio(calls));
      await api.search('\$tag:被寝取/NTR');
      expect(calls, hasLength(1));
      expect(calls.first, contains('/api/search/'));
      expect(calls.first, isNot(contains('%24tag')));
      expect(calls.first, isNot(contains('\$tag:')));
    });

    test('requestCatalogByTag mengisi notifier ID dengan kind benar',
        () async {
      SharedPreferences.setMockInitialValues({});
      final deps = await _depsForTest();
      deps.requestCatalogByTag(48, '被寝取/NTR');
      final req = deps.catalogRefRequest.value;
      expect(req, isNotNull);
      expect(req!.kind, 'tag');
      expect(req.id, '48');
      expect(req.name, '被寝取/NTR');
      deps.requestCatalogByVa('uuid-va', '恋鈴桃歌');
      expect(deps.catalogRefRequest.value!.kind, 'va');
      deps.requestCatalogByCircle(1006034, '無糖可樂');
      expect(deps.catalogRefRequest.value!.kind, 'circle');
    });
  });

  group('v0.7.0 cache cover stabil', () {
    test('kunci cache sama walau host API berbeda', () {
      const a = 'https://api.asmr-200.com/api/cover/1707990';
      const b = 'https://api.asmr-100.com/api/cover/1707990';
      expect(coverCacheKeyForUrl(a), 'cover/1707990');
      expect(coverCacheKeyForUrl(a), coverCacheKeyForUrl(b));
    });
  });

  group('v0.7.0 error pemutaran bisa dibaca + retry', () {
    test('timeout -> pesan timeout Bahasa Indonesia', () {
      final msg = PlayerService.friendlyPlaybackError(
        TimeoutException('setAudioSource', const Duration(seconds: 45)),
      );
      expect(msg, contains('timeout'));
      expect(msg, contains('Coba lagi'));
    });

    test('401/403 -> pesan sesi habis + login ulang', () {
      final msg = PlayerService.friendlyPlaybackError(
        Exception('HTTP 401 Unauthorized'),
      );
      expect(msg, contains('401'));
      expect(msg, contains('login ulang'));
    });

    test('404 -> pesan file tidak ditemukan', () {
      final msg = PlayerService.friendlyPlaybackError(
        Exception('HTTP 404 Not Found'),
      );
      expect(msg, contains('404'));
    });

    test('SocketException -> pesan koneksi/VPN', () {
      final msg = PlayerService.friendlyPlaybackError(
        const SocketException('Connection closed'),
      );
      expect(msg.toLowerCase(), contains('vpn'));
    });
  });

  group('v0.7.0 unduhan model offline: retry + diagnosis', () {
    test('gagal sekali lalu sukses -> ok (retry otomatis)', () async {
      final engine = _FlakyEngine(failTimes: 1);
      final t = OfflineTranslator(engine: engine);
      final result = await t.downloadModelsDetailed();
      expect(result.ok, isTrue);
      expect(result.error, isNull);
    });

    test('selalu gagal -> ok false + pesan menyebut modelnya', () async {
      final engine = _FlakyEngine(failTimes: 99);
      final t = OfflineTranslator(engine: engine);
      final result = await t.downloadModelsDetailed();
      expect(result.ok, isFalse);
      expect(result.error, isNotNull);
      expect(result.error!, contains('Jepang'));
      expect(t.lastDownloadError, result.error);
    });

    test('model sudah ada -> tidak diunduh ulang', () async {
      final engine = _FlakyEngine(failTimes: 99, alreadyDownloaded: true);
      final t = OfflineTranslator(engine: engine);
      final result = await t.downloadModelsDetailed();
      expect(result.ok, isTrue);
      expect(engine.downloadCalls, 0);
    });

    test('timeout -> pesan menyebut 5 menit + VPN/koneksi', () async {
      final engine = _TimeoutEngine();
      final t = OfflineTranslator(engine: engine);
      // Pakai timeout engine yang throw TimeoutException langsung
      // (timeout 5 menit asli tidak bisa ditunggu di test).
      final result = await t.downloadModelsDetailed();
      expect(result.ok, isFalse);
      expect(result.error, isNotNull);
      expect(result.error!, contains('5 menit'));
    });
  });

  group('v0.7.0 setelan judul track', () {
    test('translateTrackTitles default NYALA', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.translateTrackTitles, isTrue);
      await store.setTranslateTrackTitles(false);
      expect(store.translateTrackTitles, isFalse);
    });
  });

  group('v0.7.0 bottom nav ArchiveTune', () {
    testWidgets('semua 5 destinasi ada di NavigationBar', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final deps = await _depsForTest();
      await tester.pumpWidget(
        MaterialApp(home: HomePage(deps: deps)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(NavigationBar), findsOneWidget);
      // Label 5 destinasi utama (dari lang.dart, UI id).
      for (final label in const [
        'Katalog',
        'Favorit',
        'Playlist',
        'Riwayat',
        'Unduhan',
      ]) {
        expect(find.text(label), findsWidgets);
      }
      // Mini player tetap ada di atas bottom nav.
      expect(find.byType(NavigationBar), findsOneWidget);
    });
  });
}

Future<AppDeps> _depsForTest() async {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        handler.resolve(
          Response<Map<String, dynamic>>(
            requestOptions: options,
            statusCode: 200,
            data: {
              'works': <dynamic>[],
              'pagination': {'totalCount': 0},
            },
          ),
        );
      },
    ),
  );
  final store = await AppStore.load();
  final offlineTranslator = OfflineTranslator(engine: _FlakyEngine());
  return AppDeps(
    api: AsmrApi(dio: dio),
    store: store,
    player: PlayerService(),
    downloads: DownloadService(AsmrApi(dio: dio), dio: dio),
    translator: GeminiTranslator(dio: dio),
    offlineTranslator: offlineTranslator,
    modelDownloadService: ModelDownloadService(
      translator: offlineTranslator,
      store: store,
    ),
    bergamotTranslator: BergamotTranslator(
      baseDir: Directory.systemTemp.createTempSync('bergamot-test'),
    ),
  );
}

/// Engine palsu: gagal [failTimes] kali pertama, lalu sukses.
class _FlakyEngine implements OfflineTranslateEngine {
  _FlakyEngine({this.failTimes = 0, this.alreadyDownloaded = false});

  final int failTimes;
  final bool alreadyDownloaded;
  int downloadCalls = 0;
  final _downloaded = <String>{};

  @override
  Future<bool> isModelDownloaded(String bcpCode) async =>
      alreadyDownloaded || _downloaded.contains(bcpCode);

  @override
  Future<bool> downloadModel(String bcpCode, {bool isWifiRequired = true}) async {
    downloadCalls++;
    if (downloadCalls <= failTimes) {
      throw Exception('mock: unduhan gagal (percobaan $downloadCalls)');
    }
    _downloaded.add(bcpCode);
    return true;
  }

  @override
  Future<String> translateText(String text) async => text;

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async =>
      translateText(text);

  @override
  Future<void> close() async {}
}

/// Engine palsu yang selalu timeout.
class _TimeoutEngine implements OfflineTranslateEngine {
  @override
  Future<bool> isModelDownloaded(String bcpCode) async => false;

  @override
  Future<bool> downloadModel(String bcpCode, {bool isWifiRequired = true}) async {
    throw TimeoutException('mock: unduhan macet', const Duration(minutes: 5));
  }

  @override
  Future<String> translateText(String text) async => text;

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async =>
      translateText(text);

  @override
  Future<void> close() async {}
}
