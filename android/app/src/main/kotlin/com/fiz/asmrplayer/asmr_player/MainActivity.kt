package com.fiz.asmrplayer.asmr_player

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.Settings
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
        // v0.9.4 (Bug E): sisi native untuk MethodChannel
        // `com.fiz.asmrplayer/file_access` (lihat
        // lib/services/file_access.dart). Aplikasi TIDAK PERNAH
        // meminta izin storage saat runtime sebelum ini — manifest
        // hanya mendeklarasikan, jadi izin tidak pernah aktif.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.fiz.asmrplayer/file_access",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isFilePermissionGranted" ->
                    result.success(isFilePermissionGranted())
                "requestFilePermission" -> {
                    requestFilePermission()
                    result.success(true)
                }
                "openDownloadFolder" -> {
                    val path = call.argument<String>("path")
                    result.success(path != null && openDownloadFolder(path))
                }
                "openAppSettings" -> {
                    openAppSettings()
                    result.success(true)
                }
                else -> result.notImplemented()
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

    private fun filePermission(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }

    private fun isFilePermissionGranted(): Boolean =
        checkSelfPermission(filePermission()) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestFilePermission() {
        if (isFilePermissionGranted()) return
        requestPermissions(arrayOf(filePermission()), 1002)
    }

    /// Buka folder unduhan di Files lewat ACTION_OPEN_DOCUMENT_TREE
    /// dengan tree URI dari DocumentsContract — jauh lebih andal
    /// daripada URI `content://.../document/...` rakitan (v0.9.3)
    /// yang sering ditolak file manager. Path harus di bawah
    /// /storage/emulated/0/ (folder eksternal milik aplikasi).
    private fun openDownloadFolder(path: String): Boolean {
        val rel = path.substringAfter("/storage/emulated/0/", "")
        if (rel.isEmpty()) return false
        return try {
            val treeUri = DocumentsContract.buildTreeDocumentUri(
                "com.android.externalstorage.documents",
                "primary:$rel",
            )
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                putExtra(DocumentsContract.EXTRA_INITIAL_URI, treeUri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openAppSettings() {
        try {
            val intent =
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.parse("package:$packageName")
                }
            startActivity(intent)
        } catch (_: Exception) {
        }
    }
}
