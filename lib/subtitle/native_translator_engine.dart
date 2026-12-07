import 'package:flutter/services.dart';

import 'offline_translator.dart';

/// Engine penerjemah offline lewat plugin native MILIK APLIKASI
/// SENDIRI (channel `suara_asmr_translator`, lihat
/// android/.../SuaraAsmrTranslatorPlugin.kt) — v0.8.0.
///
/// Menggantikan `google_mlkit_translation` yang gagal terdaftar di
/// build release (MissingPluginException untuk method
/// `nlp#manageLanguageModelModels`): plugin lama membuat objek ML Kit
/// di konstruktor saat registrasi, dan kalau itu melempar, registrasi
/// ditelan diam-diam oleh GeneratedPluginRegistrant.
///
/// Engine ini TIDAK membuat apa pun saat konstruksi — channel hanya
/// dipakai saat method dipanggil. Kalau channel tidak punya handler
/// (plugin tidak terdaftar), `invokeMethod` melempar
/// [MissingPluginException] — pemanggil (ModelDownloadService)
/// membedakannya dari gagal jaringan dan menampilkan diagnosis yang
/// benar, bukan "periksa Play Services/koneksi".
class NativeTranslatorEngine implements OfflineTranslateEngine {
  NativeTranslatorEngine({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(_channelName);

  static const String _channelName = 'suara_asmr_translator';

  final MethodChannel _channel;

  /// Self-test registrasi: true kalau channel native merespons.
  /// TIDAK menyentuh ML Kit — jadi false berarti plugin tidak
  /// terdaftar di build ini, bukan Play Services bermasalah.
  /// MissingPluginException / PlatformException -> false.
  Future<bool> ping() async {
    try {
      final ok = await _channel
          .invokeMethod<String>('ping')
          .timeout(const Duration(seconds: 10));
      return ok == 'ok';
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> isModelDownloaded(String bcpCode) async {
    final ok = await _channel.invokeMethod<bool>(
      'isModelDownloaded',
      {'language': bcpCode},
    );
    return ok ?? false;
  }

  @override
  Future<bool> downloadModel(String bcpCode, {bool isWifiRequired = false}) async {
    final ok = await _channel.invokeMethod<bool>(
      'downloadModel',
      {'language': bcpCode, 'requireWifi': isWifiRequired},
    );
    return ok ?? false;
  }

  @override
  Future<String> translateText(String text) async {
    final out = await _channel.invokeMethod<String>(
      'translate',
      {'text': text},
    );
    return out ?? text;
  }

  /// Terjemahkan [text] dari bahasa sumber [sourceBcp] ('ja' atau
  /// 'zh', v0.9.0 — judul Cina). Diteruskan ke plugin native sebagai
  /// argumen `source`; plugin memakai translator yang sesuai
  /// (Jepang→Indonesia atau Cina→Indonesia).
  @override
  Future<String> translateTextFrom(String text, String sourceBcp) async {
    final out = await _channel.invokeMethod<String>(
      'translate',
      {'text': text, 'source': sourceBcp},
    );
    return out ?? text;
  }

  @override
  Future<void> close() async {
    try {
      await _channel.invokeMethod<void>('close');
    } catch (_) {
      // Menutup translator tidak boleh melempar.
    }
  }
}
