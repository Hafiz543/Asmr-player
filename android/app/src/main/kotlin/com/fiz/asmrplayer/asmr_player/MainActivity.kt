package com.fiz.asmrplayer.asmr_player

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // v0.8.0: daftarkan plugin penerjemah offline MILIK APLIKASI
        // SENDIRI. Plugin ini sengaja TIDAK menyentuh ML Kit saat
        // registrasi (hanya membuat MethodChannel), jadi registrasi
        // tidak bisa gagal diam-diam seperti plugin pihak ketiga
        // google_mlkit_translation (MissingPluginException di v0.7.0).
        flutterEngine.plugins.add(SuaraAsmrTranslatorPlugin())
        // v0.9.3 (item 15 — tahap integrasi): sisi native untuk
        // MethodChannel `com.fiz.asmrplayer/notification_permission`
        // yang dipakai AsmrAudioHandler.requestNotificationPermission().
        // Meminta izin runtime POST_NOTIFICATIONS (Android 13+):
        // tanpa izin ini notifikasi media (FGS) tetap jalan tapi
        // TIDAK TAMPIL di drawer notifikasi. Dipakai API framework
        // Activity.requestPermissions langsung (tanpa dependensi
        // androidx.core tambahan — fungsinya identik dengan
        // ActivityCompat.requestPermissions untuk Activity).
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.fiz.asmrplayer/notification_permission",
        ).setMethodCallHandler { call, result ->
            if (call.method == "requestPostNotifications") {
                requestPostNotifications()
                result.success(true)
            } else {
                result.notImplemented()
            }
        }
    }

    private fun requestPostNotifications() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) return
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            1001,
        )
    }
}
