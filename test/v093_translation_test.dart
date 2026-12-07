import 'dart:io';

import 'package:asmr_player/api/asmr_api.dart';
import 'package:asmr_player/app_deps.dart';
import 'package:asmr_player/models/work.dart';
import 'package:asmr_player/player/player_service.dart';
import 'package:asmr_player/services/app_store.dart';
import 'package:asmr_player/services/download_service.dart';
import 'package:asmr_player/subtitle/bergamot_translator.dart';
import 'package:asmr_player/subtitle/model_download_service.dart';
import 'package:asmr_player/subtitle/offline_translator.dart';
import 'package:asmr_player/subtitle/romaji.dart';
import 'package:asmr_player/subtitle/translator.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v0.9.3 — AREA TERJEMAHAN + MODEL (item 1, 3, 6, 8).
///
/// - Judul campuran: deteksi bahasa per judul, bandingkan hasil
///   Jepang vs Cina, bersihkan prefix tr01_ / .mp3, jangan cache
///   hasil yang masih >50% huruf CJK (diukur pada inti judul).
/// - Judul karya ikut diterjemahkan lewat pipeline yang sama.
/// - TagRef: i18n Inggris + displayName (fallback nama asli).
/// - VA romaji: kana otomatis (Hepburn), kanji lewat Gemini + cache,
///   tanpa kunci = kanji saja (tidak dikarang).
/// - Pencarian tag "+" di detail: nama -> ID dulu (getTags),
///   kalau tidak ketemu = null (pemanggil bilang "tidak ditemukan").
///
/// Semua tes memakai engine / Dio palsu — tanpa jaringan, tanpa
/// model ML Kit asli.

/// Engine palsu: perilaku Jepang / Cina bisa diatur per tes.
class _FakeEngine implements OfflineTranslateEngine {
  _FakeEngine({
    this.jaReady = true,
    this.zhReady = true,
    this.ja,
    this.zh,
  });

  bool jaReady;
  bool zhReady;
  String Function(String)? ja;
  String Function(String)? zh;
  int jaCalls = 0;
  int zhCalls = 0;

  @override
  Future<bool> isModelDownloaded(String bcpCode) async =>
      switch (bcpCode) {
        'ja' => jaReady,
        'zh' => zhReady,
        _ => true,
      };

  @override
  Future<bool> downloadModel(
    String bcpCode, {
    bool isWifiRequired = true,
  }) async =>
      true;

  @override
  Future<String> translateText(String text) async {
    jaCalls++;
    return ja?.call(text) ?? text;
  }

  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async {
    zhCalls++;
    if (sourceBcp == 'zh') return zh?.call(text) ?? text;
    return ja?.call(text) ?? text;
  }

  @override
  Future<void> close() async {}
}

/// Dio yang menjawab semua rute dengan JSON katalog kosong, kecuali
/// rute Gemini ([geminiReply]) dan rute [routes] khusus tes.
Dio _mockDio({
  String? geminiReply,
  dynamic Function(RequestOptions options)? routes,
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
        if (options.path.contains('generateContent') &&
            geminiReply != null) {
          return handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {
                'candidates': [
                  {
                    'content': {
                      'parts': [
                        {'text': geminiReply},
                      ],
                    },
                  },
                ],
              },
            ),
          );
        }
        final data = routes?.call(options) ??
            {
              'works': <dynamic>[],
              'pagination': {'totalCount': 0},
            };
        return handler.resolve(
          Response(requestOptions: options, statusCode: 200, data: data),
        );
      },
    ),
  );
  return dio;
}

Future<AppDeps> _depsForTest({
  _FakeEngine? engine,
  Dio? dio,
}) async {
  final d = dio ?? _mockDio();
  final store = await AppStore.load();
  final offlineTranslator = OfflineTranslator(engine: engine ?? _FakeEngine());
  return AppDeps(
    api: AsmrApi(dio: d),
    store: store,
    player: PlayerService(),
    downloads: DownloadService(AsmrApi(dio: d), dio: d),
    translator: GeminiTranslator(dio: d),
    offlineTranslator: offlineTranslator,
    modelDownloadService: ModelDownloadService(
      translator: offlineTranslator,
      store: store,
    ),
    bergamotTranslator: BergamotTranslator(
      baseDir: Directory.systemTemp.createTempSync('bergamot-v093'),
    ),
  );
}

/// Fixture tag (bentuk i18n sama seperti respons live `GET /api/tags`).
List<Map<String, dynamic>> _tagsJson() => [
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Romaji kana otomatis (item 8a)', () {
    test('kana dasar + kapitalisasi nama', () {
      expect(kanaToRomaji('ゆい'), 'yui');
      expect(autoRomaji('ゆい'), 'Yui');
      expect(autoRomaji('あいの みもり'), 'Aino Mimori');
      expect(autoRomaji('あい・ゆい'), 'Ai Yui');
    });

    test('vokal panjang ditulis makron, えい tetap "ei"', () {
      expect(kanaToRomaji('さとう'), 'satō');
      expect(kanaToRomaji('ゆうき'), 'yūki');
      expect(kanaToRomaji('コーヒー'), 'kōhī');
      expect(kanaToRomaji('せんせい'), 'sensei');
      expect(kanaToRomaji('おおさか'), 'ōsaka');
    });

    test('sokuon, yōon, dan ん sebelum vokal', () {
      expect(kanaToRomaji('がっこう'), 'gakkō');
      expect(kanaToRomaji('ちょっと'), 'chotto');
      expect(kanaToRomaji('しゃしん'), 'shashin');
      expect(kanaToRomaji('しんじゅく'), 'shinjuku');
      expect(kanaToRomaji('かんあ'), "kan'a");
      expect(kanaToRomaji('パーティー'), 'pātī');
    });

    test('kanji / Latin / angka / kosong -> null (jangan dikarang)', () {
      expect(kanaToRomaji('佐藤花'), isNull);
      expect(autoRomaji('佐藤花'), isNull);
      expect(kanaToRomaji('Yui'), isNull);
      expect(kanaToRomaji('ゆい123'), isNull);
      expect(kanaToRomaji(''), isNull);
      expect(kanaToRomaji('   '), isNull);
    });

    test('formatVaDisplayName: "Kanji (Romaji)" kalau ada', () {
      expect(formatVaDisplayName('ゆい'), 'ゆい (Yui)');
      expect(formatVaDisplayName('佐藤花'), '佐藤花');
      expect(
        formatVaDisplayName('佐藤花', romaji: 'Satou Hana'),
        '佐藤花 (Satou Hana)',
      );
      expect(formatVaDisplayName('ゆい', romaji: 'Yui'), 'ゆい (Yui)');
    });

    test('looksLikeRomaji menolak CJK dan string kosong', () {
      expect(looksLikeRomaji('Satou Hana'), isTrue);
      expect(looksLikeRomaji('Aino Mimori'), isTrue);
      expect(looksLikeRomaji('Satō Yūki'), isTrue);
      expect(looksLikeRomaji('佐藤花'), isFalse);
      expect(looksLikeRomaji(''), isFalse);
      expect(looksLikeRomaji('Yui123'), isFalse);
    });
  });

  group('GeminiRomanizer (item 8b, Dio mock)', () {
    test('romanisasi kanji dari respons Gemini', () async {
      final dio = _mockDio(geminiReply: '[1] Satou Hana\n[2] Aino Mimori');
      final out = await GeminiRomanizer(dio: dio).romanize(
        ['佐藤花', '相野美守'],
        'kunci-palsu',
      );
      expect(out, {'佐藤花': 'Satou Hana', '相野美守': 'Aino Mimori'});
    });

    test('hasil Gemini yang masih CJK dibuang', () async {
      final dio = _mockDio(geminiReply: '[1] 佐藤花');
      final out = await GeminiRomanizer(dio: dio).romanize(
        ['佐藤花'],
        'kunci-palsu',
      );
      expect(out, isEmpty);
    });

    test('tanpa kunci / daftar kosong -> kosong, tanpa request', () async {
      final dio = _mockDio(geminiReply: '[1] Satou Hana');
      expect(
        await GeminiRomanizer(dio: dio).romanize(['佐藤花'], ''),
        isEmpty,
      );
      expect(
        await GeminiRomanizer(dio: dio).romanize([], 'kunci-palsu'),
        isEmpty,
      );
    });
  });

  group('Pecah judul + deteksi bahasa (item 1)', () {
    test('splitTitleParts: prefix tr01_ + ekstensi .mp3', () {
      final p = OfflineTranslator.splitTitleParts(
        'tr01_I 是少爷的执事.mp3',
      );
      expect(p.prefix, 'tr01_I ');
      expect(p.core, '是少爷的执事');
      expect(p.suffix, '.mp3');
      expect(p.reassemble('X'), 'tr01_I X.mp3');
      expect(p.hasCore, isTrue);
    });

    test('splitTitleParts: tanpa huruf tunggal, ekstensi kapital', () {
      final p = OfflineTranslator.splitTitleParts('TR02_abc.WAV');
      expect(p.prefix, 'TR02_');
      expect(p.core, 'abc');
      expect(p.suffix, '.WAV');
    });

    test('splitTitleParts: judul biasa tidak berubah', () {
      final p = OfflineTranslator.splitTitleParts('judul biasa');
      expect(p.prefix, '');
      expect(p.core, 'judul biasa');
      expect(p.suffix, '');
    });

    test('cjkRatio + isChineseDominant', () {
      expect(OfflineTranslator.cjkRatio('是少爷'), closeTo(1.0, 0.001));
      expect(OfflineTranslator.cjkRatio('Hello'), closeTo(0.0, 0.001));
      expect(
        OfflineTranslator.cjkRatio('tertiduran 是'),
        closeTo(1 / 11, 0.001),
      );
      expect(OfflineTranslator.cjkRatio(''), 0);
      expect(OfflineTranslator.isChineseDominant('我是少爷的执事'), isTrue);
      expect(OfflineTranslator.isChineseDominant('ありがとう'), isFalse);
      expect(OfflineTranslator.isChineseDominant('こんにちは世界'), isFalse);
      expect(OfflineTranslator.isChineseDominant('Hello'), isFalse);
    });

    test('isMostlyCjk diukur pada inti judul', () {
      // Contoh laporan Fiz: utuh hanya 33% CJK, intinya 54%.
      expect(
        OfflineTranslator.isMostlyCjk(
          'tr01_I 是少爷的执事兼性 tertiduran,四之宫和子',
        ),
        isTrue,
      );
      expect(
        OfflineTranslator.isMostlyCjk('tr01_Video 1 saling mencinta.mp3'),
        isFalse,
      );
      expect(OfflineTranslator.isMostlyCjk('我是少爷的执事'), isTrue);
      expect(OfflineTranslator.isMostlyCjk('Selamat pagi dunia'), isFalse);
    });
  });

  group('TagRef (item 8)', () {
    test('fromJson membaca i18n bersarang {en-us: {name: ...}}', () {
      final tag = TagRef.fromJson(_tagsJson()[0]);
      expect(tag.id, '122');
      expect(tag.name, 'パイズリ');
      expect(tag.nameEn, 'Breast Sex');
      expect(tag.nameJa, 'パイズリ');
      expect(tag.nameZh, '乳交');
      expect(tag.count, 1234);
      expect(tag.displayName, 'Breast Sex');
    });

    test('fromJson membaca i18n datar {en-us: "nama"}', () {
      final tag = TagRef.fromJson({
        'id': 122,
        'name': 'パイズリ',
        'i18n': {'en-us': 'Breast Sex'},
      });
      expect(tag.nameEn, 'Breast Sex');
      expect(tag.displayName, 'Breast Sex');
    });

    test('displayName fallback ke nama asli kalau en-us null', () {
      final tag = TagRef.fromJson(_tagsJson()[2]);
      expect(tag.nameEn, isNull);
      expect(tag.displayName, 'AI');
      expect(TagRef.fromJson({'id': 1, 'name': 'x'}).displayName, 'x');
    });

    test('toJson -> fromJson utuh (i18n + count tidak hilang)', () {
      final tag = TagRef.fromJson(_tagsJson()[0]);
      final back = TagRef.fromJson(tag.toJson());
      expect(back.displayName, 'Breast Sex');
      expect(back.count, 1234);
    });

    test('Work.fromJson mengisi tags dengan TagRef', () {
      final work = Work.fromJson({
        'id': 1,
        'title': 'T',
        'tags': [
          {
            'id': 122,
            'name': 'パイズリ',
            'i18n': {
              'en-us': {'name': 'Breast Sex'},
            },
          },
        ],
      });
      expect(work.tags.first, isA<TagRef>());
      expect((work.tags.first as TagRef).displayName, 'Breast Sex');
      final back = Work.fromJson(work.toJson());
      expect((back.tags.first as TagRef).displayName, 'Breast Sex');
    });
  });

  group('OfflineTranslator.translateBatch (item 1)', () {
    test('mode subtitle: hanya jalur Jepang, jalur Cina tidak dipanggil',
        () async {
      final engine = _FakeEngine(ja: (t) => 'ID:$t');
      final t = OfflineTranslator(engine: engine);
      expect(
        await t.translateBatch(['こんにちは']),
        ['ID:こんにちは'],
      );
      expect(engine.zhCalls, 0);
    });

    test('tanpa model apa pun: null', () async {
      final engine = _FakeEngine(jaReady: false, zhReady: false);
      final t = OfflineTranslator(engine: engine);
      expect(
        await t.translateBatch(['こんにちは'], tryChineseFallback: true),
        isNull,
      );
    });

    test('judul dominan Cina langsung jalur Cina', () async {
      final engine = _FakeEngine(
        ja: (t) => 'JA:$t',
        zh: (t) => 'ZH:$t',
      );
      final t = OfflineTranslator(engine: engine);
      final out = await t.translateBatch(
        ['我是少爷'],
        tryChineseFallback: true,
      );
      expect(out, ['ZH:我是少爷']);
    });

    test('hasil Jepang setengah-setengah kalah dari hasil Cina yang utuh',
        () async {
      final engine = _FakeEngine(
        ja: (t) => '$t tertiduran',
        zh: (_) => 'Selamat pagi dunia',
      );
      final t = OfflineTranslator(engine: engine);
      final out = await t.translateBatch(
        ['おはようございます世界'],
        tryChineseFallback: true,
      );
      expect(out, ['Selamat pagi dunia']);
    });

    test('baris kosong dipertahankan apa adanya', () async {
      final engine = _FakeEngine(ja: (t) => 'ID:$t');
      final t = OfflineTranslator(engine: engine);
      expect(
        await t.translateBatch(['', '  ', 'こんにちは']),
        ['', '  ', 'ID:こんにちは'],
      );
    });
  });

  group('AppDeps.translateTrackTitles (item 1, ujung ke ujung)', () {
    test('judul Cina: prefix ditempel lagi, hasil bersih, lalu di-cache',
        () async {
      SharedPreferences.setMockInitialValues({});
      final engine = _FakeEngine(
        ja: (t) => '$t tertiduran',
        zh: (_) => 'Video 1 saling mencinta',
      );
      final deps = await _depsForTest(engine: engine);
      const title = 'tr01_视频1 相爱.mp3';
      final first = await deps.translateTrackTitles([title]);
      expect(first, {title: 'tr01_Video 1 saling mencinta.mp3'});
      expect(engine.zhCalls, 1);
      expect(engine.jaCalls, 0);
      // Panggilan kedua memakai cache — mesin tidak dipanggil lagi.
      final second = await deps.translateTrackTitles([title]);
      expect(second, {title: 'tr01_Video 1 saling mencinta.mp3'});
      expect(engine.zhCalls, 1);
    });

    test('judul Jepang dominan: hasil Jepang setengah kalah dari Cina',
        () async {
      SharedPreferences.setMockInitialValues({});
      final engine = _FakeEngine(
        ja: (t) => '$t tertiduran',
        zh: (_) => 'Selamat pagi dunia',
      );
      final deps = await _depsForTest(engine: engine);
      final out = await deps.translateTrackTitles(['おはようございます世界']);
      expect(out, {'おはようございます世界': 'Selamat pagi dunia'});
    });

    test('cache lama setengah jadi (>50% CJK pada inti) diabaikan',
        () async {
      SharedPreferences.setMockInitialValues({});
      final engine = _FakeEngine(
        ja: (t) => '$t tertiduran',
        zh: (_) => 'Saya adalah pelayan tuan muda',
      );
      final deps = await _depsForTest(engine: engine);
      const title = 'tr01_I 是少爷的执事兼性 tertiduran,四之宫和子';
      final cache = deps.store.translationCache;
      cache.put(title, '', title);
      await deps.store.saveTranslationCache(cache);
      final out = await deps.translateTrackTitles([title]);
      expect(
        out,
        {title: 'tr01_I Saya adalah pelayan tuan muda'},
      );
    });

    test('hasil yang masih >50% CJK tidak diterima dan tidak di-cache',
        () async {
      SharedPreferences.setMockInitialValues({});
      final engine = _FakeEngine(
        ja: (t) => t,
        zh: (_) => '我是少爷',
      );
      final deps = await _depsForTest(engine: engine);
      final out = await deps.translateTrackTitles(['我是少爷的执事']);
      expect(out, isEmpty);
      expect(deps.store.translationCache.get('我是少爷的执事', ''), isNull);
    });

    test('jalur Gemini: inti saja yang diterjemahkan, prefix ditempel',
        () async {
      SharedPreferences.setMockInitialValues({});
      final dio = _mockDio(geminiReply: '[1] Video 1 saling mencinta');
      final deps = await _depsForTest(dio: dio);
      await deps.store.setGeminiKey('kunci-palsu');
      const title = 'tr01_视频1 相爱.mp3';
      final out = await deps.translateTrackTitles([title]);
      expect(out, {title: 'tr01_Video 1 saling mencinta.mp3'});
    });
  });

  group('AppDeps.romanizeNames (item 8)', () {
    test('nama kana otomatis, tanpa kunci dan tanpa jaringan', () async {
      SharedPreferences.setMockInitialValues({});
      final deps = await _depsForTest();
      final out = await deps.romanizeNames(['ゆい', 'あいの みもり']);
      expect(out, {'ゆい': 'Yui', 'あいの みもり': 'Aino Mimori'});
    });

    test('nama kanji tanpa kunci -> kosong (tidak dikarang)', () async {
      SharedPreferences.setMockInitialValues({});
      final deps = await _depsForTest();
      expect(await deps.romanizeNames(['佐藤花']), isEmpty);
      final mixed = await deps.romanizeNames(['ゆい', '佐藤花']);
      expect(mixed, {'ゆい': 'Yui'});
    });

    test('nama kanji dari cache romaji (tanpa kunci, tanpa jaringan)',
        () async {
      SharedPreferences.setMockInitialValues({});
      final deps = await _depsForTest();
      final cache = deps.store.translationCache;
      cache.put('佐藤花', AppDeps.romajiCacheContext, 'Satou Hana');
      await deps.store.saveTranslationCache(cache);
      final out = await deps.romanizeNames(['佐藤花']);
      expect(out, {'佐藤花': 'Satou Hana'});
    });
  });

  group('AppDeps.resolveTagByName (item 6, Dio mock)', () {
    Future<AppDeps> depsWithTags() async {
      SharedPreferences.setMockInitialValues({});
      final dio = _mockDio(routes: (_) => _tagsJson());
      return _depsForTest(dio: dio);
    }

    test('cocok nama Inggris / Jepang / Cina / asli', () async {
      final deps = await depsWithTags();
      expect((await deps.resolveTagByName('Breast Sex'))?.id, '122');
      expect((await deps.resolveTagByName('breast sex'))?.id, '122');
      expect((await deps.resolveTagByName('パイズリ'))?.id, '122');
      expect((await deps.resolveTagByName('乳交'))?.id, '122');
      expect((await deps.resolveTagByName('BL'))?.id, '37');
      expect((await deps.resolveTagByName('ai'))?.id, '999');
    });

    test('cocok sebagian hanya kalau tepat satu kandidat', () async {
      final deps = await depsWithTags();
      expect((await deps.resolveTagByName('breast'))?.id, '122');
      expect(await deps.resolveTagByName('tidak ada'), isNull);
      expect(await deps.resolveTagByName(''), isNull);
    });
  });
}
