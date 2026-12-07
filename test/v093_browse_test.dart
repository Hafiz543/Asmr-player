import 'dart:io';

import 'package:asmr_player/api/asmr_api.dart';
import 'package:asmr_player/models/work.dart';
import 'package:asmr_player/ui/catalog_tab.dart';
import 'package:asmr_player/ui/tags_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// v0.9.3 — AREA BROWSE/DISCOVERY (item 6, 7, 9, 10, 16, 17, 21).
///
/// - API list: getTags / getVas / getCircles (butuh token guest).
/// - Halaman Tags: saring + urut abjad.
/// - Infinite scroll: fetchWorksBatch (isi sampai 20, halaman berikut).
/// - Pilihan cepat: topRefsFromWorks + loadQuickPicks.
/// - Blacklist: isWorkBlocked (cocok tag.id).
///
/// Semua tes memakai Dio mock (interceptor) — tanpa jaringan.
/// TagRef mengikuti kontrak model agen paralel (lib/models/work.dart):
/// id, name, nameEn, nameJa, nameZh, count opsional,
/// displayName = nameEn ?? name; fromJson membaca `i18n` API
/// (en-us / ja-jp / zh-cn) seperti yang terverifikasi live di DRAFT.

/// Dio yang menjawab rute [routes] dengan JSON canned.
/// [onTagsAuth] dipanggil dengan header Authorization yang diterima
/// GET /api/tags (untuk membuktikan token guest dipakai).
Dio mockDio({
  required dynamic Function(RequestOptions options) routes,
  void Function(String? auth)? onTagsAuth,
}) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        if (options.path.contains('/api/auth/me')) {
          return handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'token': 'guest-jwt-test'},
            ),
          );
        }
        if (options.path.contains('/api/tags') &&
            !options.path.contains('/works')) {
          onTagsAuth?.call(
            options.headers['Authorization']?.toString(),
          );
        }
        final data = routes(options);
        return handler.resolve(
          Response(requestOptions: options, statusCode: 200, data: data),
        );
      },
    ),
  );
  return dio;
}

List<Map<String, dynamic>> tagsJson() => [
      {
        'id': 122,
        'name': 'パイズリ',
        'i18n': {
          'en-us': {'name': 'Breast Sex'},
          'ja-jp': {'name': 'パイズリ'},
          'zh-cn': {'name': '乳交'},
        },
        'count': 1234,
      },
      {
        'id': 37,
        'name': 'BL',
        'i18n': {
          'en-us': {'name': "Boys' Love"},
          'ja-jp': {'name': 'BL'},
          'zh-cn': {'name': 'BL'},
        },
        'count': 567,
      },
      {
        'id': 999,
        'name': 'AI',
        'i18n': {'en-us': null, 'ja-jp': null, 'zh-cn': null},
        'count': 10,
      },
    ];

Work workWithTags(int id, List<String> tagIds, {List<String> vaIds = const []}) {
  return Work(
    id: id,
    title: 'Work $id',
    tags: tagIds.map((t) => TagRef(id: t, name: 'tag $t')).toList(),
    vas: vaIds.map((v) => NamedRef(id: v, name: 'va $v')).toList(),
  );
}

void main() {
  group('TagRef (kontrak model, item 6/7/8)', () {
    test('fromJson membaca i18n + count; displayName = nameEn', () {
      final tag = TagRef.fromJson(tagsJson()[0]);
      expect(tag.id, '122');
      expect(tag.name, 'パイズリ');
      expect(tag.nameEn, 'Breast Sex');
      expect(tag.nameJa, 'パイズリ');
      expect(tag.nameZh, '乳交');
      expect(tag.count, 1234);
      expect(tag.displayName, 'Breast Sex');
    });

    test('displayName fallback ke name kalau en-us null (tag AI)', () {
      final tag = TagRef.fromJson(tagsJson()[2]);
      expect(tag.nameEn, isNull);
      expect(tag.displayName, 'AI');
      expect(tag.count, 10);
    });
  });

  group('AsmrApi.getTags / getVas / getCircles (mock, item 6)', () {
    test('getTags memakai token guest + parse i18n/count', () async {
      String? seenAuth;
      final api = AsmrApi(
        baseUrl: 'https://api.asmr-200.com',
        dio: mockDio(
          routes: (_) => tagsJson(),
          onTagsAuth: (auth) => seenAuth = auth,
        ),
      );
      final tags = await api.getTags();
      expect(seenAuth, 'Bearer guest-jwt-test');
      expect(tags.length, 3);
      expect(tags[0].displayName, 'Breast Sex');
      expect(tags[1].displayName, "Boys' Love");
      expect(tags[2].displayName, 'AI');
    });

    test('getTags menerima respons dibungkus map {tags: [...]}', () async {
      final api = AsmrApi(
        baseUrl: 'https://api.asmr-200.com',
        dio: mockDio(routes: (_) => {'tags': tagsJson()}),
      );
      final tags = await api.getTags();
      expect(tags.length, 3);
    });

    test('getVas mengembalikan NamedRef (id UUID string, i18n kosong)',
        () async {
      final api = AsmrApi(
        baseUrl: 'https://api.asmr-200.com',
        dio: mockDio(
          routes: (_) => [
            {
              'id': 'a80980d4-1234-4abc-9def-0123456789ab',
              'name': 'ゆい',
              'count': 42,
              'i18n': {},
            },
          ],
        ),
      );
      final vas = await api.getVas();
      expect(vas.length, 1);
      expect(vas.first.id, 'a80980d4-1234-4abc-9def-0123456789ab');
      expect(vas.first.name, 'ゆい');
    });

    test('getCircles mengembalikan NamedRef', () async {
      final api = AsmrApi(
        baseUrl: 'https://api.asmr-200.com',
        dio: mockDio(
          routes: (_) => [
            {'id': 1006034, 'name': 'Circle Tes', 'count': 7},
          ],
        ),
      );
      final circles = await api.getCircles();
      expect(circles.length, 1);
      expect(circles.first.id, '1006034');
      expect(circles.first.name, 'Circle Tes');
    });
  });

  group('Halaman Tags: saring + urut abjad (item 7)', () {
    final tags = tagsJson().map(TagRef.fromJson).toList();

    test('sortTagsAlphabetically urut nama Inggris, case-insensitive', () {
      final sorted = sortTagsAlphabetically(tags);
      expect(
        sorted.map((t) => t.displayName).toList(),
        ['AI', 'Boys\' Love', 'Breast Sex'],
      );
    });

    test('filterTags cocok nama Inggris + nama asli', () {
      expect(filterTags(tags, 'breast').length, 1);
      expect(filterTags(tags, 'パイズリ').length, 1);
      expect(filterTags(tags, '乳交').length, 1);
      expect(filterTags(tags, 'BL').length, 1);
      expect(filterTags(tags, 'tidak ada'), isEmpty);
    });

    test('filterTags query kosong mengembalikan semua', () {
      expect(filterTags(tags, '  ').length, 3);
    });
  });

  group('Blacklist tag (item 21)', () {
    test('isWorkBlocked cocok tag.id, bukan nama', () {
      final blocked = {37};
      expect(isWorkBlocked(workWithTags(1, ['37']), blocked), isTrue);
      expect(isWorkBlocked(workWithTags(2, ['48']), blocked), isFalse);
      expect(isWorkBlocked(workWithTags(3, ['37', '48']), blocked), isTrue);
      expect(isWorkBlocked(workWithTags(4, []), blocked), isFalse);
      expect(isWorkBlocked(workWithTags(5, ['37']), const {}), isFalse);
    });

    test('fetchWorksBatch mengisi sampai 20 dari halaman berikut', () async {
      final requestedPages = <int>[];
      Future<WorksPage> fetchPage(int page) async {
        requestedPages.add(page);
        if (page == 1) {
          // Halaman 1 semuanya terblokir (tag 37).
          return WorksPage(
            works: List.generate(20, (i) => workWithTags(100 + i, ['37'])),
            totalCount: 60,
          );
        }
        return WorksPage(
          works: List.generate(20, (i) => workWithTags(page * 100 + i, ['48'])),
          totalCount: 60,
        );
      }

      final batch = await fetchWorksBatch(
        fetchPage: fetchPage,
        startPage: 1,
        keep: (w) => !isWorkBlocked(w, {37}),
      );
      expect(batch.works.length, 20);
      expect(batch.works.first.id, 200);
      expect(requestedPages, [1, 2]);
      expect(batch.nextPage, 3);
      expect(batch.hasMore, isTrue);
    });

    test('fetchWorksBatch berhenti di maxPages kalau semua terblokir',
        () async {
      Future<WorksPage> fetchPage(int page) async {
        return WorksPage(
          works: List.generate(20, (i) => workWithTags(page * 100 + i, ['37'])),
          totalCount: 60,
        );
      }

      final batch = await fetchWorksBatch(
        fetchPage: fetchPage,
        startPage: 1,
        maxPages: 2,
        keep: (w) => !isWorkBlocked(w, {37}),
      );
      expect(batch.works, isEmpty);
      expect(batch.nextPage, 3);
      // Masih ada halaman 3 yang belum dicoba (total 60 karya).
      expect(batch.hasMore, isTrue);
    });

    test('fetchWorksBatch hasMore false di halaman terakhir', () async {
      Future<WorksPage> fetchPage(int page) async {
        return WorksPage(
          works: List.generate(20, (i) => workWithTags(i, ['48'])),
          totalCount: 20,
        );
      }

      final batch = await fetchWorksBatch(fetchPage: fetchPage, startPage: 1);
      expect(batch.works.length, 20);
      expect(batch.nextPage, 2);
      expect(batch.hasMore, isFalse);
    });
  });

  group('Pilihan cepat (item 16)', () {
    test('topRefsFromWorks hitung frekuensi; tie-break ID asc', () {
      final works = [
        workWithTags(1, ['48', '37'], vaIds: ['va-1']),
        workWithTags(2, ['48'], vaIds: ['va-1', 'va-2']),
        workWithTags(3, ['37'], vaIds: ['va-2']),
      ];
      final refs = topRefsFromWorks(works);
      expect(refs.tagIds, [37, 48]);
      expect(refs.vaIds, ['va-1', 'va-2']);
    });

    test('loadQuickPicks dari tag favorit, buang favorit + blokir',
        () async {
      final picks = await loadQuickPicks(
        worksByTag: (tagId) async {
          if (tagId != 48) return const WorksPage(works: [], totalCount: 0);
          return WorksPage.fromJson({
            'works': [
              {'id': 1, 'title': 'Sudah favorit'},
              {
                'id': 2,
                'title': 'Karya 2',
                'tags': [
                  {'id': 48, 'name': 'x'}
                ]
              },
              {
                'id': 3,
                'title': 'Karya BL',
                'tags': [
                  {'id': 37, 'name': 'BL'}
                ]
              },
            ],
            'pagination': {'totalCount': 3},
          });
        },
        worksByVa: (_) async => const WorksPage(works: [], totalCount: 0),
        favoriteWorks: [workWithTags(1, ['48'])],
        historyWorks: const [],
        popularFallback: () async => [workWithTags(99, ['48'])],
        blockedTagIds: {37},
      );
      // Hanya karya 2 yang lolos (1 = sudah favorit, 3 = terblokir).
      expect(picks.map((w) => w.id).toList(), [2]);
    });

    test('loadQuickPicks fallback ke populer kalau favorit/riwayat kosong',
        () async {
      final picks = await loadQuickPicks(
        worksByTag: (_) async => const WorksPage(works: [], totalCount: 0),
        worksByVa: (_) async => const WorksPage(works: [], totalCount: 0),
        favoriteWorks: const [],
        historyWorks: const [],
        popularFallback: () async =>
            List.generate(5, (i) => workWithTags(10 + i, ['48'])),
        blockedTagIds: const {},
      );
      expect(picks.length, 5);
      expect(picks.map((w) => w.id).toSet(), {10, 11, 12, 13, 14});
    });
  });

  group('Paginasi bernomor benar-benar dihapus (item 17)', () {
    test('catalog_tab tidak lagi punya paginasi bernomor / Next Page',
        () async {
      final src = await File('lib/ui/catalog_tab.dart').readAsString();
      expect(src, isNot(contains('_buildPagination')));
      expect(src, isNot(contains("t('nextPage')")));
      expect(src, isNot(contains('pageNumbers(')));
      expect(src, isNot(contains("t('perPage')")));
      expect(src, contains('ScrollController'));
      expect(src, contains('_loadMore'));
      expect(src, contains('PopularWorksPage'));
    });

    test('api + tags_page punya metode/hal baru', () async {
      final apiSrc = await File('lib/api/asmr_api.dart').readAsString();
      expect(apiSrc, contains('Future<List<TagRef>> getTags()'));
      expect(apiSrc, contains('Future<List<NamedRef>> getVas()'));
      expect(apiSrc, contains('Future<List<NamedRef>> getCircles()'));
      final tagsSrc = await File('lib/ui/tags_page.dart').readAsString();
      expect(tagsSrc, contains('requestCatalogByTag'));
      expect(tagsSrc, contains('filterTags'));
    });
  });
}
