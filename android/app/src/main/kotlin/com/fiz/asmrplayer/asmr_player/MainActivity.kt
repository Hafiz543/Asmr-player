package com.fiz.asmrplayer.asmr_player

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // v0.8.0: daftarkan plugin penerjemah offline MILIK APLIKASI
        // SENDIRI. Plugin ini sengaja TIDAK menyentuh ML Kit saat
        // registrasi (hanya membuat MethodChannel), jadi registrasi
        // tidak bisa gagal diam-diam seperti plugin pihak ketiga
        // google_mlkit_translation (MissingPluginException di v0.7.0).
        flutterEngine.plugins.add(SuaraAsmrTranslatorPlugin())
    }
}
