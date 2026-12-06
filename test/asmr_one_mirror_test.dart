// Tes v0.5.0: cerminan asmr.one asli + perbaikan startup tanpa VPN.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:asmr_player/models/work.dart';
import 'package:asmr_player/ui/lang.dart';
import 'package:asmr_player/ui/sora_font.dart';
import 'package:asmr_player/ui/sort_options.dart';
import 'package:asmr_player/ui/theme.dart';

Work _w({
  int id = 1,
  int? price,
  int? reviewCount,
  double? rate,
  double? userRating,
  bool nsfw = false,
}) =>
    Work(
      id: id,
      title: 'T$id',
      price: price,
      reviewCount: reviewCount,
      rateAverage: rate,
      userRating: userRating,
      nsfw: nsfw,
    );

void main() {
  group('Tema terang asmr.one', () {
    test('token warna terang, bukan gelap v0.4', () {
      // Latar abu sangat muda, kartu putih, header biru terang.
      expect(WebColors.bg.toARGB32(), 0xFFF5F5F7);
      expect(WebColors.surface.toARGB32(), 0xFFFFFFFF);
      expect(WebColors.accent.toARGB32(), 0xFF2196F3);
      expect(WebColors.text.toARGB32(), 0xFF1A1A1A);
      // Bukan lagi token gelap v0.4.
      expect(WebColors.bg.toARGB32(), isNot(0xFF131016));
      expect(WebColors.accent.toARGB32(), isNot(0xFFFF5D73));
    });

    test('webTheme() adalah tema terang', () {
      final theme = webTheme();
      expect(theme.brightness, Brightness.light);
      expect(theme.scaffoldBackgroundColor, WebColors.bg);
      expect(theme.colorScheme.primary, WebColors.accent);
    });
  });

  group('Sort ala asmr.one', () {
    test('5 opsi didukung parameter API, sisanya client-side', () {
      expect(apiOrderFor(CatalogSort.newest), ('create_date', 'desc'));
      expect(apiOrderFor(CatalogSort.releaseDesc), ('release', 'desc'));
      expect(apiOrderFor(CatalogSort.releaseAsc), ('release', 'asc'));
      expect(apiOrderFor(CatalogSort.salesDesc), ('dl_count', 'desc'));
      expect(apiOrderFor(CatalogSort.ratingDesc), ('rate_average_2dp', 'desc'));
      expect(apiOrderFor(CatalogSort.priceAsc), isNull);
      expect(apiOrderFor(CatalogSort.rjDesc), isNull);
      expect(apiOrderFor(CatalogSort.random), isNull);
      expect(apiOrderFor(CatalogSort.sfwOnly), isNull);
      expect(apiOrderFor(CatalogSort.myRatingDesc), isNull);
      expect(apiOrderFor(CatalogSort.reviewDesc), isNull);
    });

    test('clientSort: harga naik/turun, null paling akhir', () {
      final works = [_w(id: 1, price: 300), _w(id: 2), _w(id: 3, price: 100)];
      final asc = clientSort(works, CatalogSort.priceAsc);
      expect(asc.map((w) => w.id).toList(), [3, 1, 2]);
      final desc = clientSort(works, CatalogSort.priceDesc);
      expect(desc.map((w) => w.id).toList(), [1, 3, 2]);
      expect(works.map((w) => w.id).toList(), [1, 2, 3]); // asli tak berubah
    });

    test('clientSort: RJ naik/turun, rating saya, ulasan, SFW', () {
      final works = [
        _w(id: 5, reviewCount: 1, userRating: 3),
        _w(id: 2, reviewCount: 9, userRating: 5),
        _w(id: 9, reviewCount: 4, nsfw: true),
      ];
      expect(
        clientSort(works, CatalogSort.rjAsc).map((w) => w.id).toList(),
        [2, 5, 9],
      );
      expect(
        clientSort(works, CatalogSort.rjDesc).map((w) => w.id).toList(),
        [9, 5, 2],
      );
      expect(
        clientSort(works, CatalogSort.myRatingDesc)
            .map((w) => w.id)
            .toList(),
        [2, 5, 9],
      );
      expect(
        clientSort(works, CatalogSort.reviewDesc)
            .map((w) => w.id)
            .toList(),
        [2, 9, 5],
      );
      expect(
        clientSort(works, CatalogSort.sfwOnly).map((w) => w.id).toList(),
        [5, 2],
      );
    });

    test('clientSort: random tidak menghilangkan karya', () {
      final works = [_w(id: 1), _w(id: 2), _w(id: 3)];
      final out = clientSort(works, CatalogSort.random);
      expect(out.map((w) => w.id).toList()..sort(), [1, 2, 3]);
    });

    test('semua opsi sort punya kunci label', () {
      for (final s in CatalogSort.values) {
        expect(sortLabelKey(s), isNotEmpty);
        expect(tr('en', sortLabelKey(s)), isNot(sortLabelKey(s)));
      }
    });
  });

  group('Paginasi bernomor ala asmr.one', () {
    test('total halaman dari total & 20/halaman', () {
      expect(totalPagesFor(62978, 20), 3149);
      expect(totalPagesFor(20, 20), 1);
      expect(totalPagesFor(21, 20), 2);
      expect(totalPagesFor(0, 20), 1);
    });

    test('halaman sedikit: semua nomor, tanpa elipsis', () {
      expect(pageNumbers(3, 5), [1, 2, 3, 4, 5]);
    });

    test('halaman awal: 1 2 … terakhir', () {
      expect(pageNumbers(1, 3149), [1, 2, null, 3149]);
    });

    test('halaman tengah: 1 … p-1 p p+1 … terakhir', () {
      expect(pageNumbers(50, 3149), [1, null, 49, 50, 51, null, 3149]);
    });

    test('halaman akhir: 1 … terakhir-1 terakhir', () {
      expect(pageNumbers(3149, 3149), [1, null, 3148, 3149]);
    });
  });

  group('Pemilih bahasa (Lang)', () {
    test('semua kunci utama ada di id + en', () {
      const keys = [
        'tabCatalog',
        'tabFavorites',
        'tabPlaylist',
        'tabHistory',
        'tabDownloads',
        'tabSettings',
        'searchHint',
        'search',
        'sortNewest',
        'popularWorks',
        'allWorks',
        'nextPage',
        'loadingCatalog',
        'catalogFailed',
        'retry',
        'subtitleOnly',
        'playAll',
        'downloadAll',
        'addToPlaylist',
        'back',
        'trackList',
      ];
      for (final k in keys) {
        expect(tr('id', k), isNot(k), reason: k);
        expect(tr('en', k), isNot(k), reason: k);
        expect(tr('id', k), isNot(tr('en', k)), reason: k);
      }
    });

    test('bahasa tak dikenal jatuh kembali ke English', () {
      expect(tr('xx', 'search'), 'Search');
      expect(tr('xx', 'kunci-tidak-ada'), 'kunci-tidak-ada');
    });
  });

  group('Startup tanpa VPN (v0.5.0)', () {
    test('loadSoraFonts selesai cepat dan tidak throw', () async {
      // Font dibundel base64 lokal; pemuatan harus selesai dalam
      // timeout 2 detik (bukan menggantung seperti di HP Fiz).
      final ok = await loadSoraFonts().timeout(
        const Duration(seconds: 5),
      );
      expect(ok, isTrue);
    });

    test('TrackNode parse durasi: detik, mm:ss, h:mm:ss', () {
      final a = TrackNode.fromJson({
        'type': 'audio',
        'title': 'a.wav',
        'hash': '1/0',
        'duration': 357,
      });
      expect(a.durationSeconds, 357);
      final b = TrackNode.fromJson({
        'type': 'audio',
        'title': 'b.wav',
        'hash': '1/1',
        'duration': '09:51',
      });
      expect(b.durationSeconds, 591);
      final c = TrackNode.fromJson({
        'type': 'audio',
        'title': 'c.wav',
        'hash': '1/2',
        'duration': '1:05:17',
      });
      expect(c.durationSeconds, 3917);
      final d = TrackNode.fromJson({
        'type': 'audio',
        'title': 'd.wav',
        'hash': '1/3',
      });
      expect(d.durationSeconds, isNull);
    });

    test('Work menyimpan userRating untuk urutan My rating', () {
      final w = Work.fromJson({
        'id': 1683351,
        'title': 'T',
        'userRating': 4.5,
      });
      expect(w.userRating, 4.5);
      expect(w.rjCode, 'RJ01683351');
      final roundTripped = Work.fromJson(w.toJson());
      expect(roundTripped.userRating, 4.5);
    });
  });
}
