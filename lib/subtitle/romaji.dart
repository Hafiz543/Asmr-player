import 'package:dio/dio.dart';

/// Romanisasi nama VA Jepang (v0.9.3, item 8) + helper deteksi aksara
/// CJK (dipakai penerjemah judul).
///
/// Dua jalur, sesuai keputusan Fiz:
/// (a) nama kana -> romaji OTOMATIS (transliterasi Hepburn, tanpa API
///     dan tanpa dependensi baru — tiap kana punya satu bacaan romaji,
///     jadi hasilnya akurat);
/// (b) nama kanji -> [GeminiRomanizer] (jalur Gemini yang SUDAH ADA di
///     aplikasi + cache — butuh kunci + internet, hasil disimpan supaya
///     sekali saja). Kalau kunci belum disetel, nama kanji tetap tampil
///     kanji saja — fallback jujur, JANGAN PERNAH mengarang bacaan.
///
/// Aturan jujur: fungsi di file ini TIDAK PERNAH menebak bacaan kanji.
/// [autoRomaji] mengembalikan null untuk nama ber-kanji / ber-Latin /
/// ber-angka — hanya nama kana murni yang diromanisasi otomatis.

// ---------------------------------------------------------------------------
// Deteksi aksara (dipakai juga OfflineTranslator untuk deteksi bahasa judul).
// ---------------------------------------------------------------------------

/// Hiragana (termasuk kana kecil dan dakuten).
bool isHiraganaRune(int r) => r >= 0x3041 && r <= 0x3096;

/// Katakana (termasuk kana kecil, chōonpu ー, dan katakana setengah lebar
/// tidak termasuk — aplikasi tidak pernah menerima input itu).
bool isKatakanaRune(int r) =>
    (r >= 0x30A0 && r <= 0x30FF) || (r >= 0x31F0 && r <= 0x31FF);

bool isKanaRune(int r) => isHiraganaRune(r) || isKatakanaRune(r);

/// Kanji (CJK Unified Ideographs + ekstensi + kompatibilitas) termasuk
/// tanda pengulangan 々 (U+3005, mis. "佐々木").
bool isKanjiRune(int r) =>
    r == 0x3005 ||
    (r >= 0x3400 && r <= 0x4DBF) ||
    (r >= 0x4E00 && r <= 0x9FFF) ||
    (r >= 0xF900 && r <= 0xFAFF) ||
    (r >= 0x20000 && r <= 0x2A6DF);

bool isHangulRune(int r) => r >= 0xAC00 && r <= 0xD7A3;

/// Huruf CJK apa pun: kana, kanji, atau hangul.
bool isCjkRune(int r) => isKanaRune(r) || isKanjiRune(r) || isHangulRune(r);

// ---------------------------------------------------------------------------
// Transliterasi kana -> romaji (Hepburn).
// ---------------------------------------------------------------------------

/// Satu kana -> romaji (hiragana + katakana). Kunci = kode rune.
const Map<int, String> _singleKana = {
  // a
  0x3042: 'a', 0x30A2: 'a', // あ ア
  0x3044: 'i', 0x30A4: 'i', // い イ
  0x3046: 'u', 0x30A6: 'u', // う ウ
  0x3048: 'e', 0x30A8: 'e', // え エ
  0x304A: 'o', 0x30AA: 'o', // お オ
  // k
  0x304B: 'ka', 0x30AB: 'ka', // か カ
  0x304D: 'ki', 0x30AD: 'ki', // き キ
  0x304F: 'ku', 0x30AF: 'ku', // く ク
  0x3051: 'ke', 0x30B1: 'ke', // け ケ
  0x3053: 'ko', 0x30B3: 'ko', // こ コ
  // s
  0x3055: 'sa', 0x30B5: 'sa', // さ サ
  0x3057: 'shi', 0x30B7: 'shi', // し シ
  0x3059: 'su', 0x30B9: 'su', // す ス
  0x305B: 'se', 0x30BB: 'se', // せ セ
  0x305D: 'so', 0x30BD: 'so', // そ ソ
  // t
  0x305F: 'ta', 0x30BF: 'ta', // た タ
  0x3061: 'chi', 0x30C1: 'chi', // ち チ
  0x3064: 'tsu', 0x30C4: 'tsu', // つ ツ
  0x3066: 'te', 0x30C6: 'te', // て テ
  0x3068: 'to', 0x30C8: 'to', // と ト
  // n
  0x306A: 'na', 0x30CA: 'na', // な ナ
  0x306B: 'ni', 0x30CB: 'ni', // に ニ
  0x306C: 'nu', 0x30CC: 'nu', // ぬ ヌ
  0x306D: 'ne', 0x30CD: 'ne', // ね ネ
  0x306E: 'no', 0x30CE: 'no', // の ノ
  // h
  0x306F: 'ha', 0x30CF: 'ha', // は ハ
  0x3072: 'hi', 0x30D2: 'hi', // ひ ヒ
  0x3075: 'fu', 0x30D5: 'fu', // ふ フ
  0x3078: 'he', 0x30D8: 'he', // へ ヘ
  0x307B: 'ho', 0x30DB: 'ho', // ほ ホ
  // m
  0x307E: 'ma', 0x30DE: 'ma', // ま マ
  0x307F: 'mi', 0x30DF: 'mi', // み ミ
  0x3080: 'mu', 0x30E0: 'mu', // む ム
  0x3081: 'me', 0x30E1: 'me', // め メ
  0x3082: 'mo', 0x30E2: 'mo', // も モ
  // y
  0x3084: 'ya', 0x30E4: 'ya', // や ヤ
  0x3086: 'yu', 0x30E6: 'yu', // ゆ ユ
  0x3088: 'yo', 0x30E8: 'yo', // よ ヨ
  // r
  0x3089: 'ra', 0x30E9: 'ra', // ら ラ
  0x308A: 'ri', 0x30EA: 'ri', // り リ
  0x308B: 'ru', 0x30EB: 'ru', // る ル
  0x308C: 're', 0x30EC: 're', // れ レ
  0x308D: 'ro', 0x30ED: 'ro', // ろ ロ
  // w + n
  0x308F: 'wa', 0x30EF: 'wa', // わ ワ
  0x3092: 'wo', 0x30F2: 'wo', // を ヲ
  0x3093: 'n', 0x30F3: 'n', // ん ン
  // g
  0x304C: 'ga', 0x30AC: 'ga', // が ガ
  0x304E: 'gi', 0x30AE: 'gi', // ぎ ギ
  0x3050: 'gu', 0x30B0: 'gu', // ぐ グ
  0x3052: 'ge', 0x30B2: 'ge', // げ ゲ
  0x3054: 'go', 0x30B4: 'go', // ご ゴ
  // z
  0x3056: 'za', 0x30B6: 'za', // ざ ザ
  0x3058: 'ji', 0x30B8: 'ji', // じ ジ
  0x305A: 'zu', 0x30BA: 'zu', // ず ズ
  0x305C: 'ze', 0x30BC: 'ze', // ぜ ゼ
  0x305E: 'zo', 0x30BE: 'zo', // ぞ ゾ
  // d (ぢ/づ dibaca ji/zu ala Hepburn)
  0x3060: 'da', 0x30C0: 'da', // だ ダ
  0x3062: 'ji', 0x30C2: 'ji', // ぢ ヂ
  0x3065: 'zu', 0x30C5: 'zu', // づ ヅ
  0x3067: 'de', 0x30C7: 'de', // で デ
  0x3069: 'do', 0x30C9: 'do', // ど ド
  // b
  0x3070: 'ba', 0x30D0: 'ba', // ば バ
  0x3073: 'bi', 0x30D3: 'bi', // び ビ
  0x3076: 'bu', 0x30D6: 'bu', // ぶ ブ
  0x3079: 'be', 0x30D9: 'be', // べ ベ
  0x307C: 'bo', 0x30DC: 'bo', // ぼ ボ
  // p
  0x3071: 'pa', 0x30D1: 'pa', // ぱ パ
  0x3074: 'pi', 0x30D4: 'pi', // ぴ ピ
  0x3077: 'pu', 0x30D7: 'pu', // ぷ プ
  0x307A: 'pe', 0x30DA: 'pe', // ぺ ペ
  0x307D: 'po', 0x30DD: 'po', // ぽ ポ
  // vokal kecil (dipakai sendiri = vokalnya; sesudah kana tertentu
  // membentuk bunyi asing, lihat _foreignStem)
  0x3041: 'a', 0x30A1: 'a', // ぁ ァ
  0x3043: 'i', 0x30A3: 'i', // ぃ ィ
  0x3045: 'u', 0x30A5: 'u', // ぅ ゥ
  0x3047: 'e', 0x30A7: 'e', // ぇ ェ
  0x3049: 'o', 0x30A9: 'o', // ぉ ォ
  // lain-lain
  0x308E: 'wa', 0x30EE: 'wa', // ゎ ヮ
  0x3090: 'wi', 0x30F0: 'wi', // ゐ ヰ
  0x3091: 'we', 0x30F1: 'we', // ゑ ヱ
  0x3095: 'ka', 0x30F5: 'ka', // ゕ ヵ
  0x3096: 'ka', 0x30F6: 'ka', // ゖ ヶ
  0x3094: 'vu', 0x30F4: 'vu', // ゔ ヴ
};

/// Batang yōon: kana dasar + ゃ/ゅ/ょ kecil.
/// Mis. き (ky) + ゃ (a) = "kya"; し (sh) + ょ (o) = "sho".
const Map<int, String> _yoonStem = {
  0x304D: 'ky', 0x30AD: 'ky', // き キ
  0x3057: 'sh', 0x30B7: 'sh', // し シ
  0x3061: 'ch', 0x30C1: 'ch', // ち チ
  0x306B: 'ny', 0x30CB: 'ny', // に ニ
  0x3072: 'hy', 0x30D2: 'hy', // ひ ヒ
  0x307F: 'my', 0x30DF: 'my', // み ミ
  0x308A: 'ry', 0x30EA: 'ry', // り リ
  0x304E: 'gy', 0x30AE: 'gy', // ぎ ギ
  0x3058: 'j', 0x30B8: 'j', // じ ジ
  0x3062: 'j', 0x30C2: 'j', // ぢ ヂ
  0x3073: 'by', 0x30D3: 'by', // び ビ
  0x3074: 'py', 0x30D4: 'py', // ぴ ピ
};

/// Vokal yōon kecil: ゃ/ゅ/ょ.
const Map<int, String> _yoonVowel = {
  0x3083: 'a', 0x30E3: 'a', // ゃ ャ
  0x3085: 'u', 0x30E5: 'u', // ゅ ュ
  0x3087: 'o', 0x30E7: 'o', // ょ ョ
};

/// Batang bunyi asing: kana dasar + vokal kecil.
/// Mis. ふ (f) + ぁ (a) = "fa"; し (sh) + ぇ (e) = "she".
const Map<int, String> _foreignStem = {
  0x3075: 'f', 0x30D5: 'f', // ふ フ
  0x3046: 'w', 0x30A6: 'w', // う ウ
  0x3094: 'v', 0x30F4: 'v', // ゔ ヴ
  0x3057: 'sh', 0x30B7: 'sh', // し シ
  0x3061: 'ch', 0x30C1: 'ch', // ち チ
  0x3058: 'j', 0x30B8: 'j', // じ ジ
  0x3066: 't', 0x30C6: 't', // て テ
  0x3067: 'd', 0x30C7: 'd', // で デ
  0x3068: 't', 0x30C8: 't', // と ト
  0x3069: 'd', 0x30C9: 'd', // ど ド
};

/// Vokal kecil untuk bunyi asing: ぁ/ぃ/ぅ/ぇ/ぉ.
const Map<int, String> _foreignVowel = {
  0x3041: 'a', 0x30A1: 'a', // ぁ ァ
  0x3043: 'i', 0x30A3: 'i', // ぃ ィ
  0x3045: 'u', 0x30A5: 'u', // ぅ ゥ
  0x3047: 'e', 0x30A7: 'e', // ぇ ェ
  0x3049: 'o', 0x30A9: 'o', // ぉ ォ
};

const Map<String, String> _macron = {
  'a': 'ā',
  'i': 'ī',
  'u': 'ū',
  'e': 'ē',
  'o': 'ō',
};

/// Satu unit kana mulai indeks [i] (1 atau 2 rune): romaji + panjangnya.
/// Null kalau rune di [i] bukan kana yang dikenal.
({String romaji, int length})? _unitAt(List<int> runes, int i) {
  if (i < 0 || i >= runes.length) return null;
  final r = runes[i];
  if (i + 1 < runes.length) {
    final next = runes[i + 1];
    final yoonStem = _yoonStem[r];
    if (yoonStem != null) {
      final v = _yoonVowel[next];
      if (v != null) return (romaji: '$yoonStem$v', length: 2);
    }
    final foreignStem = _foreignStem[r];
    if (foreignStem != null) {
      final v = _foreignVowel[next];
      if (v != null) return (romaji: '$foreignStem$v', length: 2);
    }
  }
  final single = _singleKana[r];
  if (single != null) return (romaji: single, length: 1);
  return null;
}

/// Awalan ganda untuk sokuon (っ/ッ) sebelum suku kata [nextRomaji]:
/// "kka" (っか), "sshi" (っし), "tchi" (っち), "ttsu" (っつ).
String _sokuonPrefix(String nextRomaji) {
  if (nextRomaji.startsWith('ch')) return 't';
  if (nextRomaji.startsWith('sh')) return 's';
  if (nextRomaji.isEmpty) return '';
  final first = nextRomaji[0];
  if ('aiueo'.contains(first)) return '';
  return first;
}

bool _isSeparator(int r) =>
    r == 0x20 || r == 0x3000 || r == 0x30FB || r == 0xFF71;
bool _isChoonpu(int r) => r == 0x30FC || r == 0xFF70;
bool _isSokuon(int r) => r == 0x3063 || r == 0x30C3;

/// Transliterasi kana -> romaji Hepburn huruf kecil.
///
/// Aturan: sokuon menggandakan konsonan berikut; ん sebelum vokal/y
/// ditulis "n'"; vokal panjang ditulis makron (おう/おお -> ō,
/// ゆう -> yū, えい tetap "ei" ala Hepburn); ー memanjangkan vokal
/// sebelumnya (コーヒー -> kōhī). Pemisah spasi / ・ / spasi penuh
/// dipertahankan sebagai spasi.
///
/// Mengembalikan null kalau ada SATU PUN karakter yang bukan kana /
/// pemisah / ー / っ — termasuk kanji, Latin, dan angka — supaya
/// pemanggil tidak pernah menampilkan romaji karangan untuk nama
/// yang tidak bisa ditransliterasi otomatis.
String? kanaToRomaji(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  final runes = trimmed.runes.toList();
  final parts = <String>[];
  String? prevVowel;
  var i = 0;

  // Ganti vokal terakhir di [parts] dengan makronnya.
  void lengthenPrev() {
    if (prevVowel == null || parts.isEmpty) return;
    final last = parts.removeLast();
    if (last.isEmpty || last[last.length - 1] != prevVowel) {
      parts.add(last);
      return;
    }
    parts.add(
      '${last.substring(0, last.length - 1)}${_macron[prevVowel]!}',
    );
    prevVowel = _macron[prevVowel]!;
  }

  while (i < runes.length) {
    final r = runes[i];
    if (_isSeparator(r)) {
      parts.add(' ');
      prevVowel = null;
      i++;
      continue;
    }
    if (_isChoonpu(r)) {
      lengthenPrev();
      i++;
      continue;
    }
    if (_isSokuon(r)) {
      final next = _unitAt(runes, i + 1);
      if (next != null) parts.add(_sokuonPrefix(next.romaji));
      i++;
      continue;
    }
    final unit = _unitAt(runes, i);
    if (unit == null) return null;
    var romaji = unit.romaji;
    // Vokal panjang dari dua kana: う sesudah o/u, atau vokal yang
    // sama dua kali (ああ, いい, うう, ええ, おお). えい sengaja TIDAK
    // digabung — Hepburn menulisnya "ei" (mis. せんせい -> sensei).
    if (romaji == 'u' && (prevVowel == 'o' || prevVowel == 'u')) {
      lengthenPrev();
      i += unit.length;
      continue;
    }
    if (romaji.length == 1 &&
        'aiueo'.contains(romaji) &&
        romaji == prevVowel) {
      lengthenPrev();
      i += unit.length;
      continue;
    }
    if (romaji == 'n') {
      final next = _unitAt(runes, i + unit.length);
      if (next != null && RegExp(r'^[aiueoy]').hasMatch(next.romaji)) {
        romaji = "n'";
      }
      prevVowel = null;
    } else {
      prevVowel = 'aiueo'.contains(romaji[romaji.length - 1])
          ? romaji[romaji.length - 1]
          : null;
    }
    parts.add(romaji);
    i += unit.length;
  }
  final out = parts.join();
  if (out.trim().isEmpty) return null;
  return out;
}

/// Romanisasi otomatis nama (kana saja) -> "Aino Mimori".
/// Null kalau nama mengandung kanji / Latin / angka / karakter lain.
String? autoRomaji(String name) {
  final romaji = kanaToRomaji(name);
  if (romaji == null) return null;
  final words = romaji
      .split(' ')
      .where((w) => w.isNotEmpty)
      .map(
        (w) => w.isEmpty
            ? w
            : '${w[0].toUpperCase()}${w.substring(1)}',
      );
  final out = words.join(' ');
  return out.isEmpty ? null : out;
}

/// Tampilkan "Kanji (Romaji)" kalau romaji tersedia (diberikan langsung
/// atau hasil transliterasi kana otomatis); kalau tidak, nama apa adanya.
String formatVaDisplayName(String name, {String? romaji}) {
  final trimmedRomaji = romaji?.trim();
  final r = (trimmedRomaji != null && trimmedRomaji.isNotEmpty)
      ? trimmedRomaji
      : autoRomaji(name);
  if (r == null || r.isEmpty || r == name) return name;
  return '$name ($r)';
}

/// Apakah [s] terlihat seperti romaji (huruf Latin + makron +
/// apostrof / strip / spasi / titik)? Dipakai untuk memvalidasi hasil
/// Gemini — hasil yang masih mengandung CJK DITOLAK, bukan ditampilkan.
bool looksLikeRomaji(String s) {
  final t = s.trim();
  if (t.isEmpty) return false;
  return RegExp(r"^[A-Za-zĀĪŪĒŌāīūēō'’\-. ]+$").hasMatch(t);
}

/// Romanisasi nama kanji lewat Gemini (jalur yang sama dengan
/// penerjemah subtitle: endpoint + model yang sama, kunci milik user).
/// Mengembalikan peta nama asli -> romaji; nama yang gagal / hasilnya
/// bukan romaji TIDAK masuk peta — pemanggil menampilkan kanji saja.
/// Tidak pernah throw.
class GeminiRomanizer {
  GeminiRomanizer({Dio? dio, this.model = 'gemini-2.0-flash-lite'})
      : _dio = dio ?? Dio();

  final Dio _dio;
  final String model;

  static const String _base =
      'https://generativelanguage.googleapis.com/v1beta/models';

  Future<Map<String, String>> romanize(
    List<String> names,
    String apiKey,
  ) async {
    final unique = names
        .map((n) => n.trim())
        .where((n) => n.isNotEmpty)
        .toSet()
        .toList();
    if (unique.isEmpty || apiKey.trim().isEmpty) return {};
    try {
      final numbered = [
        for (var i = 0; i < unique.length; i++) '[${i + 1}] ${unique[i]}',
      ].join('\n');
      final prompt = '''
Romanisasikan nama orang Jepang berikut ke huruf Latin (romaji Hepburn; tiap kata diawali huruf kapital, vokal panjang ditulis dengan makron, contoh: ō, ū). Jangan menerjemahkan artinya, hanya ubah aksaranya. Kalau nama sudah huruf Latin, tulis apa adanya.
Balas HANYA dengan daftar, satu baris per nomor, format persis "[n] Romaji", tanpa penjelasan tambahan:
$numbered''';
      final res = await _dio.post(
        '$_base/$model:generateContent?key=${Uri.encodeComponent(apiKey.trim())}',
        data: {
          'contents': [
            {
              'parts': [
                {'text': prompt},
              ],
            },
          ],
          'generationConfig': {'temperature': 0},
        },
        options: Options(
          headers: {'Content-Type': 'application/json'},
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 60),
        ),
      );
      final text = _extractText(res.data);
      if (text == null || text.trim().isEmpty) return {};
      final out = <String, String>{};
      final re = RegExp(r'^\[(\d+)\]\s*(.*)$');
      for (final line in text.split('\n')) {
        final m = re.firstMatch(line.trim());
        if (m == null) continue;
        final idx = int.tryParse(m.group(1)!);
        if (idx == null || idx < 1 || idx > unique.length) continue;
        final r = m.group(2)!.trim();
        if (r.isEmpty || !looksLikeRomaji(r)) continue;
        out[unique[idx - 1]] = r;
      }
      return out;
    } on DioException {
      return {};
    } catch (_) {
      return {};
    }
  }

  static String? _extractText(dynamic data) {
    try {
      final candidates = (data as Map)['candidates'] as List?;
      final content = (candidates?.first as Map)['content'] as Map?;
      final parts = content?['parts'] as List?;
      final text = (parts?.first as Map)['text'];
      return text is String ? text : null;
    } catch (_) {
      return null;
    }
  }
}
