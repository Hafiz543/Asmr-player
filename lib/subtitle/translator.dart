import 'package:dio/dio.dart';

/// Penerjemah subtitle JP -> ID lewat Gemini API (gratis, kunci milik user).
///
/// - Kunci API disimpan lokal di Pengaturan, tidak pernah dikirim ke mana
///   pun selain generativelanguage.googleapis.com.
/// - Hanya teks yang diterjemahkan; timestamp tetap dari file asli.
/// - Batch ~20 baris sekali panggil, dengan 3 baris konteks sebelum/
///   sesudah supaya hasil natural (bukan literal per kata).
/// - Cache lokal per (teks + konteks) supaya tidak translate ulang.
/// - TIDAK memakai endpoint tidak resmi (mis. Bilibili index-translate).
class GeminiTranslator {
  GeminiTranslator({Dio? dio, this.model = 'gemini-2.0-flash-lite'})
      : _dio = dio ?? Dio();

  final Dio _dio;
  final String model;

  static const String _base =
      'https://generativelanguage.googleapis.com/v1beta/models';

  /// Terjemahkan [lines] (teks asli, sudah bersih dari tag) ke Bahasa
  /// Indonesia. [contextBefore]/[contextAfter] dipakai sebagai konteks.
  /// Mengembalikan daftar terjemahan sepanjang [lines]; kalau gagal,
  /// mengembalikan teks asli supaya player tetap jalan.
  Future<List<String>> translateBatch(
    List<String> lines,
    String apiKey, {
    List<String> contextBefore = const [],
    List<String> contextAfter = const [],
  }) async {
    if (lines.isEmpty) return const [];
    if (apiKey.trim().isEmpty) return lines;
    try {
      final numbered = [
        for (var i = 0; i < lines.length; i++) '[${i + 1}] ${lines[i]}',
      ].join('\n');
      final prompt = '''
Kamu menerjemahkan transkrip audio ASMR berbahasa Jepang, pembicara berbicara langsung ke pendengar.
Terjemahkan teks berikut ke Bahasa Indonesia yang natural seperti percakapan sehari-hari, jaga nada dan nuansa pembicaranya. Jangan terlalu literal.
Konteks sebelum: ${contextBefore.join(' / ')}
Konteks sesudah: ${contextAfter.join(' / ')}
Balas HANYA dengan daftar terjemahan, satu baris per nomor, format persis "[n] terjemahan", tanpa penjelasan tambahan:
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
      final data = res.data;
      final text = _extractText(data);
      if (text == null || text.trim().isEmpty) return lines;
      return _parseNumbered(text, lines);
    } on DioException {
      return lines;
    } catch (_) {
      return lines;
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

  /// Parse "[1] ..." per baris; baris yang hilang nomornya dibiarkan asli.
  static List<String> _parseNumbered(String text, List<String> original) {
    final out = List<String>.from(original);
    final re = RegExp(r'^\[(\d+)\]\s*(.*)$');
    for (final line in text.split('\n')) {
      final m = re.firstMatch(line.trim());
      if (m == null) continue;
      final idx = int.tryParse(m.group(1)!);
      if (idx == null || idx < 1 || idx > original.length) continue;
      final t = m.group(2)!.trim();
      if (t.isNotEmpty) out[idx - 1] = t;
    }
    return out;
  }
}

/// Cache terjemahan sederhana di memori + serialisasi JSON untuk disimpan
/// di SharedPreferences oleh pemanggil. Kunci = teks + hash konteks.
class TranslationCache {
  TranslationCache([Map<String, String>? initial])
      : _map = Map<String, String>.from(initial ?? {});

  final Map<String, String> _map;

  static String key(String text, String context) =>
      '${text.trim()}\u0000${context.trim()}';

  String? get(String text, String context) => _map[key(text, context)];

  void put(String text, String context, String translated) {
    _map[key(text, context)] = translated;
  }

  Map<String, String> toJson() => Map<String, String>.from(_map);

  factory TranslationCache.fromJson(Map<String, dynamic> json) {
    final map = <String, String>{};
    json.forEach((k, v) {
      if (v is String) map[k] = v;
    });
    return TranslationCache(map);
  }

  int get length => _map.length;
}
