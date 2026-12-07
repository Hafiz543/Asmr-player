// Jalur startup v0.5.0 (offline-first, anti-nyangkut).
//
// Pelajaran dari v0.1/v0.2/v0.4: DUA hal pernah memblokir frame pertama
// sehingga aplikasi nyangkut di splash (kotak ungu, layar hitam):
//  1. `await JustAudioBackground.init()` sebelum runApp (v0.1/v0.2).
//  2. `await loadSoraFonts()` sebelum runApp (v0.4) — FontLoader.load()
//     menggantung di HP Fiz, padahal font bukan kebutuhan mendesak.
//
// Aturan startup sekarang — apa yang di-await sebelum runApp, dengan
// timeout-nya:
//  - TIDAK ADA await jaringan, TIDAK ADA init plugin audio, TIDAK ADA
//    load font. Ketiganya jalan di latar belakang (unawaited) dan tidak
//    pernah bisa menahan frame pertama.
//  - HANYA `AppStore.load()` (baca SharedPreferences lokal, normalnya
//    milidetik) yang di-await, dengan timeout keras 3 detik + satu kali
//    retry 3 detik. Kalau dua-duanya gagal, aplikasi TETAP dibuka ke
//    layar error jujur + tombol "Coba lagi" (bukan splash nyangkut).
//  - Login guest tetap di latar belakang (maks 2 host x 8 dtk), tidak
//    pernah memblokir UI, tidak ada retry otomatis.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'api/asmr_api.dart';
import 'app_deps.dart';
import 'player/player_service.dart';
import 'services/app_store.dart';
import 'services/download_service.dart';
import 'subtitle/bergamot_translator.dart';
import 'subtitle/model_download_service.dart';
import 'subtitle/offline_translator.dart';
import 'subtitle/translator.dart';
import 'ui/home_page.dart';
import 'ui/sora_font.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Audio background v0.7.0 — PERBAIKAN AKAR MASALAH PEMUTARAN:
  // `JustAudioBackground.init()` MENUKAR `JustAudioPlatform.instance`
  // ke plugin background. Player (`AudioPlayer`) yang dibuat SEBELUM
  // penukaran itu selesai terikat ke platform yang salah — itulah
  // kenapa track terpilih tapi tidak pernah bunyi (0:00/0:00, tombol
  // play mati) di v0.3–v0.5, padahal URL stream-nya sehat. Dokumen
  // just_audio_background mewajibkan init SELESAI dulu baru membuat
  // player. Di v0.1/v0.2 init di-await tanpa batas dan splash nyangkut
  // kalau init menggantung — di sini di-await dengan TIMEOUT KERAS
  // 5 detik: kalau init selesai, player dibuat di platform background
  // (benar); kalau timeout/gagal, aplikasi tetap jalan dan player
  // dibuat biasa (bunyi tetap jalan, hanya notifikasi background
  // yang mungkin tidak muncul). Tidak ada lagi jalan buntu.
  try {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.fiz.asmrplayer.channel.audio',
      androidNotificationChannelName: 'Pemutar ASMR',
      androidNotificationOngoing: true,
    ).timeout(const Duration(seconds: 5));
  } catch (_) {
    // Init audio gagal/timeout: pemutaran tetap dicoba dengan player
    // biasa (tanpa background). Bukan alasan untuk nyangkut di splash.
  }
  // Font Sora: fire-and-forget + timeout keras 2 detik (juga di dalam
  // loadSoraFonts). Kalau gagal/lambat, aplikasi jalan dengan font
  // sistem dan font Sora dipakai begitu selesai dimuat.
  unawaited(
    loadSoraFonts()
        .timeout(const Duration(seconds: 2), onTimeout: () => false)
        .catchError((_) => false),
  );
  // Satu-satunya await sebelum runApp: SharedPreferences lokal.
  AppStore? store;
  try {
    store = await AppStore.load().timeout(const Duration(seconds: 3));
  } catch (_) {
    try {
      store = await AppStore.load().timeout(const Duration(seconds: 3));
    } catch (_) {
      store = null;
    }
  }
  if (store == null) {
    // Fallback terakhir: tetap gambar frame pertama — layar error +
    // tombol coba lagi — jangan pernah biarkan splash nyangkut.
    runApp(const StartupErrorApp());
    return;
  }
  // `store` terpromosi non-null setelah cek null di atas, tapi
  // promosi itu tidak berlaku di dalam closure — salin ke final
  // non-nullable supaya onWorkingHost bisa memakainya.
  final AppStore loadedStore = store;
  // Urutan base URL (v0.6.0): proxy sendiri dulu (kalau diisi di
  // Pengaturan) — lalu host manual (kalau mode bukan Otomatis) — lalu
  // host terakhir yang terbukti berhasil (workingHost, mode Otomatis)
  // — terakhir default api.asmr-200.com.
  final proxy = loadedStore.proxyUrl;
  final api = AsmrApi(
    baseUrl: proxy.isNotEmpty
        ? null
        : (loadedStore.apiHostAuto
            ? (loadedStore.workingHost.isNotEmpty
                ? loadedStore.workingHost
                : null)
            : loadedStore.apiHost),
    proxyUrl: proxy.isNotEmpty ? proxy : null,
    onWorkingHost: (host) {
      // Ingat host yang berhasil — hanya mode Otomatis tanpa proxy.
      if (proxy.isEmpty && loadedStore.apiHostAuto) {
        unawaited(loadedStore.setWorkingHost(host));
      }
    },
  );
  // Token akun yang pernah dihubungkan dipakai lagi (bukan login guest).
  if (store.accountToken.isNotEmpty) {
    api.setToken(store.accountToken);
  }
  final player = PlayerService();
  // v0.8.0: penerjemah offline ML Kit (plugin native sendiri) +
  // cadangan Bergamot (model manual) + service unduhan background.
  // Folder model Bergamot di penyimpanan aplikasi. getApplication-
  // DocumentsDirectory di-timeout 3 detik (jangan pernah menahan
  // startup); kalau gagal, pakai folder temp sebagai fallback.
  Directory docsDir;
  try {
    docsDir = await getApplicationDocumentsDirectory()
        .timeout(const Duration(seconds: 3));
  } catch (_) {
    docsDir = Directory.systemTemp;
  }
  final bergamot = BergamotTranslator(
    baseDir: Directory(p.join(docsDir.path, 'bergamot')),
  );
  final offlineTranslator = OfflineTranslator(bergamotFallback: bergamot);
  final modelDownloadService = ModelDownloadService(
    translator: offlineTranslator,
    store: loadedStore,
  );
  final deps = AppDeps(
    api: api,
    store: store,
    player: player,
    downloads: DownloadService(api),
    translator: GeminiTranslator(),
    offlineTranslator: offlineTranslator,
    modelDownloadService: modelDownloadService,
    bergamotTranslator: bergamot,
  );
  unawaited(api.loginGuestBackground());
  // v0.8.0: lanjutkan unduhan model yang tertunda dari sesi
  // sebelumnya (di background, tidak memblokir UI).
  unawaited(modelDownloadService.resumePending());
  runApp(AsmrApp(deps: deps));
}

/// Layar darurat kalau penyimpanan lokal pun tidak bisa dibaca
/// (SharedPreferences menggantung >6 detik). Bukan splash: ada teks
/// jujur + tombol "Coba lagi" yang mengulang seluruh startup.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Suara ASMR',
      debugShowCheckedModeBanner: false,
      theme: webTheme(),
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 40,
                    color: WebColors.accent,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Aplikasi gagal dibuka.',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Penyimpanan lokal HP tidak bisa dibaca '
                    '(timeout 6 detik). Ini bukan masalah internet '
                    'atau VPN — coba tutup aplikasi lalu buka lagi.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: WebColors.dim, fontSize: 14),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    style: pinkPillStyle(),
                    onPressed: () => unawaited(main()),
                    child: const Text('Coba lagi'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AsmrApp extends StatelessWidget {
  const AsmrApp({super.key, required this.deps});
  final AppDeps deps;

  @override
  Widget build(BuildContext context) {
    // Tema terang ala asmr.one (bukan gelap seperti web v0.4).
    return MaterialApp(
      title: 'Suara ASMR',
      debugShowCheckedModeBanner: false,
      theme: webTheme(),
      home: HomePage(deps: deps),
    );
  }
}
