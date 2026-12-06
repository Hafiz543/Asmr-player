// Opsi urutan ala asmr.one + paginasi bernomor + urutan client-side.
// Fungsi murni (tanpa jaringan) supaya bisa dites unit.
//
// Urutan situs: Release date descending, Newest, My rating descending,
// Release date ascending, Sales count descending, Price ascending,
// Price descending, Rating descending, Review count descending,
// RJ code descending, RJ code ascending, SFW only, Random.
// Hanya sebagian yang didukung parameter `order` API asmr.one
// (create_date / release / dl_count / rate_average_2dp); sisanya
// diurutkan/disaring di sisi client dari halaman yang sudah diambil —
// tidak pernah mengarang nilai.
import '../models/work.dart';

enum CatalogSort {
  newest,
  releaseDesc,
  releaseAsc,
  myRatingDesc,
  salesDesc,
  priceAsc,
  priceDesc,
  ratingDesc,
  reviewDesc,
  rjDesc,
  rjAsc,
  sfwOnly,
  random,
}

/// Kunci label i18n untuk tiap opsi urutan.
String sortLabelKey(CatalogSort sort) => switch (sort) {
      CatalogSort.newest => 'sortNewest',
      CatalogSort.releaseDesc => 'sortReleaseDesc',
      CatalogSort.releaseAsc => 'sortReleaseAsc',
      CatalogSort.myRatingDesc => 'sortMyRatingDesc',
      CatalogSort.salesDesc => 'sortSalesDesc',
      CatalogSort.priceAsc => 'sortPriceAsc',
      CatalogSort.priceDesc => 'sortPriceDesc',
      CatalogSort.ratingDesc => 'sortRatingDesc',
      CatalogSort.reviewDesc => 'sortReviewDesc',
      CatalogSort.rjDesc => 'sortRjDesc',
      CatalogSort.rjAsc => 'sortRjAsc',
      CatalogSort.sfwOnly => 'sortSfwOnly',
      CatalogSort.random => 'sortRandom',
    };

/// (order API, sort API) kalau didukung server; null = urutan client-side
/// (atau filter, untuk SFW only).
(String, String)? apiOrderFor(CatalogSort sort) => switch (sort) {
      CatalogSort.newest => ('create_date', 'desc'),
      CatalogSort.releaseDesc => ('release', 'desc'),
      CatalogSort.releaseAsc => ('release', 'asc'),
      CatalogSort.salesDesc => ('dl_count', 'desc'),
      CatalogSort.ratingDesc => ('rate_average_2dp', 'desc'),
      _ => null,
    };

/// Urutan client-side untuk opsi yang tidak didukung API.
/// Mengembalikan salinan baru; daftar asli tidak diubah.
/// - myRatingDesc: rating user (null paling akhir).
/// - priceAsc/priceDesc: harga (null paling akhir).
/// - reviewDesc: jumlah ulasan.
/// - rjDesc/rjAsc: kode RJ (id numerik).
/// - random: acak.
/// - sfwOnly: BUKAN urutan — saring nsfw, urutan dipertahankan.
List<Work> clientSort(List<Work> works, CatalogSort sort) {
  final list = List<Work>.of(works);
  switch (sort) {
    case CatalogSort.myRatingDesc:
      list.sort((a, b) => _cmpNullableDesc(a.userRating, b.userRating));
    case CatalogSort.priceAsc:
      list.sort((a, b) => _cmpNullableAsc(a.price, b.price));
    case CatalogSort.priceDesc:
      list.sort((a, b) => _cmpNullableDesc(a.price, b.price));
    case CatalogSort.reviewDesc:
      list.sort((a, b) => _cmpNullableDesc(a.reviewCount, b.reviewCount));
    case CatalogSort.rjDesc:
      list.sort((a, b) => b.id.compareTo(a.id));
    case CatalogSort.rjAsc:
      list.sort((a, b) => a.id.compareTo(b.id));
    case CatalogSort.random:
      list.shuffle();
    case CatalogSort.sfwOnly:
      return list.where((w) => !w.nsfw).toList();
    case CatalogSort.newest:
    case CatalogSort.releaseDesc:
    case CatalogSort.releaseAsc:
    case CatalogSort.salesDesc:
    case CatalogSort.ratingDesc:
      break;
  }
  return list;
}

int _cmpNullableAsc(num? a, num? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return a.compareTo(b);
}

int _cmpNullableDesc(num? a, num? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return b.compareTo(a);
}

/// Nomor halaman untuk paginasi ala asmr.one ("1 2 … 3149").
/// Mengembalikan daftar nomor halaman; `null` = elipsis "…".
/// Selalu menyertakan halaman pertama & terakhir, plus jendela
/// ±1 di sekitar halaman aktif.
List<int?> pageNumbers(int current, int totalPages) {
  if (totalPages <= 0) return const [1];
  if (totalPages <= 7) {
    return List<int>.generate(totalPages, (i) => i + 1);
  }
  final out = <int>{1, totalPages};
  for (var p = current - 1; p <= current + 1; p++) {
    if (p >= 1 && p <= totalPages) out.add(p);
  }
  final sorted = out.toList()..sort();
  final result = <int?>[];
  for (var i = 0; i < sorted.length; i++) {
    if (i > 0 && sorted[i] - sorted[i - 1] > 1) result.add(null);
    result.add(sorted[i]);
  }
  return result;
}

int totalPagesFor(int totalCount, int pageSize) {
  if (totalCount <= 0) return 1;
  return (totalCount + pageSize - 1) ~/ pageSize;
}
