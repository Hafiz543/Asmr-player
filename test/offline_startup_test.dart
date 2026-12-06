import 'package:asmr_player/api/asmr_api.dart';
import 'package:asmr_player/models/work.dart';
import 'package:asmr_player/services/app_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dio yang selalu gagal cepat (tanpa jaringan asli): menolak semua
/// request dengan connectionError, sambil mencatat berapa kali login
/// guest dicoba dan endpoint apa saja yang dipanggil.
Dio failingDio({required List<String> calls}) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        calls.add('${options.method} ${options.path}');
        handler.reject(
          DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
            error: 'tidak ada internet (mock)',
          ),
        );
      },
    ),
  );
  return dio;
}

void main() {
  group('Cache katalog offline (Work toJson/fromJson + AppStore)', () {
    test('Work round-trip toJson -> fromJson utuh', () {
      const work = Work(
        id: 1426915,
        title: 'Contoh Karya',
        circle: NamedRef(id: 'RG123', name: 'Circle A'),
        tags: [NamedRef(id: '1', name: 'ASMR')],
        vas: [NamedRef(id: 'v1', name: 'VA Satu')],
        release: '2024-01-02',
        price: 1320,
        dlCount: 1234,
        rateAverage: 4.75,
        reviewCount: 42,
        nsfw: true,
      );
      final back = Work.fromJson(work.toJson());
      expect(back.id, 1426915);
      expect(back.title, 'Contoh Karya');
      expect(back.rjCode, 'RJ01426915');
      expect(back.circle?.name, 'Circle A');
      expect(back.tags.first.name, 'ASMR');
      expect(back.vas.first.name, 'VA Satu');
      expect(back.release, '2024-01-02');
      expect(back.dlCount, 1234);
      expect(back.rateAverage, 4.75);
      expect(back.nsfw, isTrue);
    });

    test('AppStore: kosong secara default, lalu save/load utuh', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      expect(store.cachedWorks, isEmpty);
      expect(store.cachedWorksTotal, 0);
      expect(store.cachedWorksSavedAt, isNull);

      await store.saveCachedWorks(
        const [
          Work(id: 1, title: 'A'),
          Work(id: 2, title: 'B'),
        ],
        50,
      );
      expect(store.cachedWorks.map((w) => w.id), [1, 2]);
      expect(store.cachedWorks.map((w) => w.title), ['A', 'B']);
      expect(store.cachedWorksTotal, 50);
      expect(store.cachedWorksSavedAt, isNotNull);
    });

    test('AppStore: cache rusak tidak crash, kembali kosong', () async {
      SharedPreferences.setMockInitialValues(
        {'cached_works': 'bukan json {{['},
      );
      final store = await AppStore.load();
      expect(store.cachedWorks, isEmpty);
    });
  });

  group('Login guest startup tidak memblokir / tidak throw', () {
    test('loginGuestBackground gagal cepat -> null, tanpa throw', () async {
      final calls = <String>[];
      final api = AsmrApi(
        baseUrl: 'https://api.asmr-200.com',
        dio: failingDio(calls: calls),
      );
      final token = await api.loginGuestBackground();
      expect(token, isNull);
      expect(api.hasToken, isFalse);
    });

    test('loginGuest startup maksimal 2 host, bukan 4', () async {
      final calls = <String>[];
      final api = AsmrApi(
        baseUrl: 'https://api.asmr-200.com',
        dio: failingDio(calls: calls),
      );
      await expectLater(api.loginGuest(), throwsA(isA<DioException>()));
      final authCalls =
          calls.where((c) => c.contains('/api/auth/me')).toList();
      expect(authCalls.length, 2);
    });
  });

  group('Katalog tidak menunggu login', () {
    test('getWorks memanggil /api/works tanpa POST /api/auth/me', () async {
      final calls = <String>[];
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            calls.add('${options.method} ${options.path}');
            if (options.path.endsWith('/api/works')) {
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
              return;
            }
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.connectionError,
              ),
            );
          },
        ),
      );
      final api = AsmrApi(baseUrl: 'https://api.asmr-200.com', dio: dio);
      final page = await api.getWorks();
      expect(page.works.length, 2);
      expect(page.totalCount, 50);
      expect(api.hasToken, isFalse);
      expect(calls.any((c) => c.contains('/api/auth/me')), isFalse);
    });
  });
}
