import 'dart:convert';

import 'package:asmr_player/api/asmr_api.dart';
import 'package:asmr_player/services/app_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dio mock yang menjawab berdasarkan host yang dipanggil.
/// [failHosts] = host yang menolak dengan connectionError.
/// [forbiddenHosts] = host yang menjawab HTTP 403.
/// Host lain menjawab daftar works kosong yang valid.
Dio hostMockDio({
  required List<String> calls,
  Set<String> failHosts = const {},
  Set<String> forbiddenHosts = const {},
  Set<String> notFoundHosts = const {},
}) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        final host = options.uri.host;
        calls.add('$host${options.uri.path}');
        if (failHosts.contains(host)) {
          handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.connectionError,
              error: 'mock: host $host tidak terjangkau',
            ),
          );
          return;
        }
        // Dio asli melempar DioException (badResponse) untuk status
        // non-2xx; handler.resolve TIDAK memicu validasi status, jadi
        // mock harus reject seperti Dio asli.
        if (forbiddenHosts.contains(host)) {
          handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.badResponse,
              response: Response<Map<String, dynamic>>(
                requestOptions: options,
                statusCode: 403,
                data: {'error': 'forbidden'},
              ),
            ),
          );
          return;
        }
        if (notFoundHosts.contains(host)) {
          handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.badResponse,
              response: Response<Map<String, dynamic>>(
                requestOptions: options,
                statusCode: 404,
                data: {'error': 'not found'},
              ),
            ),
          );
          return;
        }
        handler.resolve(
          Response<Map<String, dynamic>>(
            requestOptions: options,
            data: {
              'works': [
                {'id': 1, 'title': 'A'},
                {'id': 2, 'title': 'B'},
              ],
              'pagination': {'totalCount': 50},
            },
          ),
        );
      },
    ),
  );
  return dio;
}

void main() {
  group('Validasi URL proxy (v0.6.0)', () {
    test('URL Worker valid dinormalisasi (trailing slash dibuang)', () {
      expect(
        AsmrApi.validateProxyUrl(
          'https://suara-asmr-xxx.username.workers.dev/',
        ),
        'https://suara-asmr-xxx.username.workers.dev',
      );
      expect(
        AsmrApi.validateProxyUrl('https://suara-asmr-xxx.workers.dev'),
        'https://suara-asmr-xxx.workers.dev',
      );
    });

    test('http / kosong / sampah / path / query ditolak', () {
      expect(
        AsmrApi.validateProxyUrl('http://suara-asmr-xxx.workers.dev'),
        isNull,
      );
      expect(AsmrApi.validateProxyUrl(''), isNull);
      expect(AsmrApi.validateProxyUrl('   '), isNull);
      expect(AsmrApi.validateProxyUrl('bukan url'), isNull);
      expect(
        AsmrApi.validateProxyUrl(
          'https://suara-asmr-xxx.workers.dev/api',
        ),
        isNull,
      );
      expect(
        AsmrApi.validateProxyUrl(
          'https://suara-asmr-xxx.workers.dev/?x=1',
        ),
        isNull,
      );
    });
  });

  group('Mode proxy: semua URL lewat proxy', () {
    test('base/stream/download/cover memakai URL proxy', () {
      final api = AsmrApi(
        proxyUrl: 'https://suara-asmr-xxx.username.workers.dev/',
      );
      expect(api.usingProxy, isTrue);
      expect(
        api.baseUrl,
        'https://suara-asmr-xxx.username.workers.dev',
      );
      expect(api.proxyUrl, api.baseUrl);
      api.setToken('tok123');
      expect(
        api.url('/api/works'),
        'https://suara-asmr-xxx.username.workers.dev/api/works',
      );
      expect(
        api.streamUrl('1426915/0'),
        startsWith(
          'https://suara-asmr-xxx.username.workers.dev/api/media/stream/',
        ),
      );
      expect(
        api.coverUrl('01426915'),
        'https://suara-asmr-xxx.username.workers.dev/api/cover/01426915',
      );
    });

    test('setProxyUrl tidak valid -> ArgumentError; clearProxy kembali', () {
      final api = AsmrApi(baseUrl: 'https://api.asmr-200.com');
      expect(api.usingProxy, isFalse);
      expect(() => api.setProxyUrl('http://relay-publik.example'),
          throwsArgumentError);
      expect(api.usingProxy, isFalse);
      api.setProxyUrl('https://suara-asmr-xxx.workers.dev');
      expect(api.usingProxy, isTrue);
      api.clearProxy();
      expect(api.usingProxy, isFalse);
      expect(api.proxyUrl, isNull);
      expect(api.baseUrl, 'https://api.asmr-200.com');
    });
  });

  group('Fallback host otomatis (v0.6.0)', () {
    test('getWorks: host pertama connection-error, host kedua sukses', () async {
      final calls = <String>[];
      final notified = <String>[];
      final api = AsmrApi(
        baseUrl: 'https://api.asmr-200.com',
        dio: hostMockDio(
          calls: calls,
          failHosts: {'api.asmr-200.com'},
        ),
        onWorkingHost: notified.add,
      );
      final page = await api.getWorks();
      expect(page.works.length, 2);
      expect(page.totalCount, 50);
      // Host pertama dicoba, lalu pindah ke host kedua dan berhasil.
      expect(calls.first, startsWith('api.asmr-200.com'));
      expect(calls.any((c) => c.startsWith('api.asmr.one')), isTrue);
      // Host yang berhasil diingat sebagai base + dilaporkan.
      expect(api.baseUrl, 'https://api.asmr.one');
      expect(notified, ['https://api.asmr.one']);
    });

    test('getWorks: 403 di host pertama -> pindah host', () async {
      final calls = <String>[];
      final api = AsmrApi(
        baseUrl: 'https://api.asmr-200.com',
        dio: hostMockDio(
          calls: calls,
          forbiddenHosts: {'api.asmr-200.com'},
        ),
      );
      final page = await api.getWorks();
      expect(page.works.length, 2);
      expect(api.baseUrl, 'https://api.asmr.one');
      expect(calls.length, 2);
    });

    test('search: fallback host sama seperti getWorks', () async {
      final calls = <String>[];
      final api = AsmrApi(
        baseUrl: 'https://api.asmr-200.com',
        dio: hostMockDio(
          calls: calls,
          failHosts: {'api.asmr-200.com', 'api.asmr.one'},
        ),
      );
      final page = await api.search('test');
      expect(page.works.length, 2);
      expect(api.baseUrl, 'https://api.asmr-100.com');
      expect(
        calls.map((c) => c.split('/').first).toList(),
        ['api.asmr-200.com', 'api.asmr.one', 'api.asmr-100.com'],
      );
    });

    test('getWorks: semua host gagal -> throw setelah coba ke-4 host', () async {
      final calls = <String>[];
      final api = AsmrApi(
        baseUrl: 'https://api.asmr-200.com',
        dio: hostMockDio(
          calls: calls,
          failHosts: {
            'api.asmr-200.com',
            'api.asmr.one',
            'api.asmr-100.com',
            'api.asmr-300.com',
          },
        ),
      );
      await expectLater(api.getWorks(), throwsA(isA<DioException>()));
      final hosts = calls.map((c) => c.split('/').first).toList();
      expect(hosts, [
        'api.asmr-200.com',
        'api.asmr.one',
        'api.asmr-100.com',
        'api.asmr-300.com',
      ]);
    });

    test('getWorks: 404 bukan alasan pindah host (hanya 1 percobaan)', () async {
      final calls = <String>[];
      final api = AsmrApi(
        baseUrl: 'https://api.asmr-200.com',
        dio: hostMockDio(
          calls: calls,
          notFoundHosts: {'api.asmr-200.com'},
        ),
      );
      await expectLater(api.getWorks(), throwsA(isA<DioException>()));
      expect(calls.length, 1);
    });

    test('mode proxy: gagal -> TIDAK pindah ke host api.asmr-*', () async {
      final calls = <String>[];
      final api = AsmrApi(
        proxyUrl: 'https://suara-asmr-xxx.workers.dev',
        dio: hostMockDio(
          calls: calls,
          failHosts: {'suara-asmr-xxx.workers.dev'},
        ),
      );
      await expectLater(api.getWorks(), throwsA(isA<DioException>()));
      expect(calls.length, 1);
      expect(calls.first, startsWith('suara-asmr-xxx.workers.dev'));
      expect(api.baseUrl, 'https://suara-asmr-xxx.workers.dev');
    });
  });

  group('AppStore: proxy + working host tersimpan', () {
    test('proxyUrl + workingHost save/load/clear', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.proxyUrl, isEmpty);
      expect(store.workingHost, isEmpty);

      await store.setProxyUrl('https://suara-asmr-xxx.workers.dev');
      expect(store.proxyUrl, 'https://suara-asmr-xxx.workers.dev');
      await store.setWorkingHost('https://api.asmr.one');
      expect(store.workingHost, 'https://api.asmr.one');
      await store.clearProxyUrl();
      expect(store.proxyUrl, isEmpty);
      // workingHost tidak ikut terhapus saat proxy dihapus.
      expect(store.workingHost, 'https://api.asmr.one');
    });

    test('backup: proxyUrl ikut diekspor & dipulihkan; yang invalid diabaikan',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      await store.setProxyUrl('https://suara-asmr-xxx.workers.dev');
      final backup = store.exportBackup();
      expect(
        (backup['settings'] as Map)['proxyUrl'],
        'https://suara-asmr-xxx.workers.dev',
      );

      SharedPreferences.setMockInitialValues({});
      final store2 = await AppStore.load();
      await store2.importBackup(jsonEncode(backup));
      expect(store2.proxyUrl, 'https://suara-asmr-xxx.workers.dev');

      // Backup berisi proxy tidak valid -> diabaikan, bukan crash.
      SharedPreferences.setMockInitialValues({});
      final store3 = await AppStore.load();
      final bad = Map<String, dynamic>.from(backup);
      bad['settings'] = {
        ...backup['settings'] as Map<String, dynamic>,
        'proxyUrl': 'http://relay-jahat.example/x',
      };
      await store3.importBackup(jsonEncode(bad));
      expect(store3.proxyUrl, isEmpty);
    });
  });
}
