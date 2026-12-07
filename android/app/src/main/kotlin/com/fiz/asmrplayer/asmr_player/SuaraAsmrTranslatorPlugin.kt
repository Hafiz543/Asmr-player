package com.fiz.asmrplayer.asmr_player

import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.TranslateRemoteModel
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.Translator
import com.google.mlkit.nl.translate.TranslatorOptions
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// Plugin penerjemah offline MILIK APLIKASI SENDIRI (v0.8.0).
///
/// Menggantikan plugin pihak ketiga `google_mlkit_translation` yang
/// GAGAL TERDAFTAR di build release (MissingPluginException:
/// "No implementation found for method nlp#manageLanguageModelModels
/// on channel google_mlkit_on_device_translator").
///
/// Akar masalah di plugin lama (terbukti dari source-nya):
/// - `GoogleMlKitTranslationPlugin.onAttachedToEngine` membuat
///   `TextTranslator()` — konstruktornya langsung menginisialisasi
///   `GenericModelManager()`, yang propertinya langsung memanggil
///   `RemoteModelManager.getInstance()`.
/// - Kalau pemanggilan itu melempar saat registrasi (ML Kit / Play
///   Services belum siap di HP itu), `GeneratedPluginRegistrant`
///   MENELAN exception-nya (try/catch + Log.e saja) — plugin tidak
///   terdaftar, channel tidak punya handler, dan SEMUA panggilan
///   model (cek/unduh) jadi MissingPluginException. Unduhan tidak
///   pernah mulai sama sekali — bukan soal jaringan/VPN/kecepatan.
///
/// Perbaikan di plugin ini:
/// - `onAttachedToEngine` HANYA membuat MethodChannel + handler.
///   TIDAK ADA objek ML Kit yang dibuat saat registrasi, jadi
///   registrasi tidak bisa gagal karena ML Kit.
/// - Semua objek ML Kit (`RemoteModelManager`, `Translator`) dibuat
///   MALAS (lazy) di dalam tiap panggilan method, masing-masing
///   dibungkus try/catch — kalau gagal, Dart menerima
///   PlatformException dengan alasan yang jelas, bukan
///   MissingPluginException.
/// - Method `ping` membuktikan channel hidup tanpa menyentuh ML Kit
///   sama sekali (dipakai self-test di Pengaturan).
///
/// Method channel: `suara_asmr_translator`
/// - `ping` -> "ok"
/// - `isModelDownloaded` {language: "ja"|"id"} -> bool
/// - `downloadModel` {language, requireWifi: bool} -> bool
///   (menunggu Task ML Kit sampai selesai; di koneksi lambat bisa
///   berjam-jam — sisi Dart menjalankan ini di background tanpa
///   timeout, lihat ModelDownloadService)
/// - `deleteModel` {language} -> bool
/// - `translate` {text} -> String (model harus sudah terunduh)
/// - `close` -> null (menutup Translator)
class SuaraAsmrTranslatorPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var translator: Translator? = null

    companion object {
        const val CHANNEL_NAME = "suara_asmr_translator"
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        // Sengaja TIDAK menyentuh ML Kit di sini (lihat dok di atas).
        channel = MethodChannel(binding.binaryMessenger, CHANNEL_NAME)
        channel?.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        try {
            translator?.close()
        } catch (_: Exception) {
        }
        translator = null
    }

    // v0.8.3: implementasi eksplisit MethodCallHandler. Sebelumnya
    // handler dipasang sebagai lambda SAM; kompilasi release
    // (compileReleaseKotlin, run #12) menolaknya dengan "class ...
    // does not implement abstract member onMethodCall".
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        handle(call, result)
    }

    private fun modelFor(language: String): TranslateRemoteModel {
        val code = if (language == "id") {
            TranslateLanguage.INDONESIAN
        } else {
            TranslateLanguage.JAPANESE
        }
        return TranslateRemoteModel.Builder(code).build()
    }

    private fun getTranslator(): Translator {
        return translator ?: Translation.getClient(
            TranslatorOptions.Builder()
                .setSourceLanguage(TranslateLanguage.JAPANESE)
                .setTargetLanguage(TranslateLanguage.INDONESIAN)
                .build(),
        ).also { translator = it }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "ping" -> result.success("ok")
            "isModelDownloaded" -> {
                val language = call.argument<String>("language") ?: "ja"
                try {
                    RemoteModelManager.getInstance()
                        .getDownloadedModels(TranslateRemoteModel::class.java)
                        .addOnSuccessListener { models ->
                            result.success(models.any { it.language == language })
                        }
                        .addOnFailureListener { e ->
                            result.error(
                                "check_failed",
                                "Gagal memeriksa model: ${e.message}",
                                null,
                            )
                        }
                } catch (e: Exception) {
                    result.error(
                        "check_failed",
                        "Gagal memeriksa model: ${e.message}",
                        null,
                    )
                }
            }
            "downloadModel" -> {
                val language = call.argument<String>("language") ?: "ja"
                val requireWifi = call.argument<Boolean>("requireWifi") ?: false
                try {
                    val conditions = if (requireWifi) {
                        DownloadConditions.Builder().requireWifi().build()
                    } else {
                        DownloadConditions.Builder().build()
                    }
                    RemoteModelManager.getInstance()
                        .download(modelFor(language), conditions)
                        .addOnSuccessListener { result.success(true) }
                        .addOnFailureListener { e ->
                            result.error(
                                "download_failed",
                                "Gagal mengunduh model $language: ${e.message}",
                                null,
                            )
                        }
                } catch (e: Exception) {
                    result.error(
                        "download_failed",
                        "Gagal mengunduh model $language: ${e.message}",
                        null,
                    )
                }
            }
            "deleteModel" -> {
                val language = call.argument<String>("language") ?: "ja"
                try {
                    RemoteModelManager.getInstance()
                        .deleteDownloadedModel(modelFor(language))
                        .addOnSuccessListener { result.success(true) }
                        .addOnFailureListener { e ->
                            result.error(
                                "delete_failed",
                                "Gagal menghapus model $language: ${e.message}",
                                null,
                            )
                        }
                } catch (e: Exception) {
                    result.error(
                        "delete_failed",
                        "Gagal menghapus model $language: ${e.message}",
                        null,
                    )
                }
            }
            "translate" -> {
                val text = call.argument<String>("text") ?: ""
                try {
                    getTranslator()
                        .translate(text)
                        .addOnSuccessListener { translated ->
                            result.success(translated)
                        }
                        .addOnFailureListener { e ->
                            result.error(
                                "translate_failed",
                                "Gagal menerjemahkan: ${e.message}",
                                null,
                            )
                        }
                } catch (e: Exception) {
                    result.error(
                        "translate_failed",
                        "Gagal menerjemahkan: ${e.message}",
                        null,
                    )
                }
            }
            "close" -> {
                try {
                    translator?.close()
                } catch (_: Exception) {
                }
                translator = null
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}
