// Jalur startup v0.5.0 (offline-first, anti-nyangkut).
//
// Pelajaran dari v0.1/v0.2/v0.4: DUA hal pernah memblokir frame pertama
// sehingga aplikasi nyangkut di splash (kotak ungu, layar hitam):
//  1. `await JustAudioBackground.init()` sebelum runApp (v0.1/v0.2).
//  2. `await loadSoraFonts()` sebelum runApp (v0.4) — FontLoader.load()
//     menggantung di HP Fiz, padahal font bukan kebutuhan mendesak.
//
// v0.9.2: `just_audio_background` DIHAPUS TOTAL dari proyek — plugin
// itu melempar "supports only a single player instance" di HP Fiz
// (v0.8.4, v0.9.0, v0.9.1) dan tiga perbaikan struktural tidak
// mempan. Player kini `just_audio` polos: tidak ada lagi init audio
// background di sini, tidak ada lagi putar di background / kontrol
// notifikasi (audio berhenti kalau aplikasi diminimize). Itu diterima
// untuk v0.9.2; background play akan dikembalikan belakangan lewat
// `audio_service` langsung kalau streaming terbukti jalan.
//
// v0.9.3 (item 15): streaming TERBUKTI jalan di HP Fiz (v0.9.2,
// 2026-12-07 21:21), jadi background play dikembalikan — lewat
// `audio_service` langsung, BUKAN just_audio_background (lihat
// lib/player/audio_handler.dart). Init-nya fire-and-forget +
// timeout 5 detik di bawah, supaya frame pertama tidak pernah
// tertahan seperti v0.1/v0.2.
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
//  - v0.9.2: TIDAK ADA init audio background sama sekali —
//    `just_audio_background` sudah dihapus (lihat header file).
//    PlayerService membuat AudioPlayer malas saat first play.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'api/asmr_api.dart';
import 'app_deps.dart';
import 'player/audio_handler.dart';
import 'player/player_service.dart';
import 'services/app_store.dart';
import 'services/audio_cache.dart';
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
  // v0.9.2: PlayerService tanpa init background — player dibuat malas
  // saat first play (lihat PlayerService).
  final player = PlayerService();
  // v0.9.3 (item 20 — tahap integrasi): salurkan kualitas streaming
  // tersimpan ke service. Default service sudah 'smooth', jadi
  // pemanggilan ini no-op kalau tersimpan 'smooth'; kalau tersimpan
  // 'quality', service langsung memakai urutan itu.
  unawaited(player.setStreamingQuality(loadedStore.streamingQuality));
  // v0.9.3 (item 18): SATU instance AudioCache dipakai bersama oleh
  // AppDeps (localPathFor + maybeCacheTrack) dan DownloadService
  // (unduh eksplisit mengecek cache dulu) — supaya tidak ada dua
  // cache yang saling tidak tahu.
  final audioCache = AudioCache(api);
  // v0.9.3 (item 15): notifikasi media + putar di background lewat
  // audio_service LANGSUNG (bukan just_audio_background — plugin itu
  // dihapus v0.9.2 dan JANGAN PERNAH dikembalikan). Fire-and-forget
  // + timeout keras 5 detik, tidak pernah menahan frame pertama
  // (pelajaran v0.1/v0.2); kalau init gagal, aplikasi tetap jalan
  // tanpa notifikasi. Handler membungkus SATU AudioPlayer milik
  // PlayerService — tidak ada player kedua.
  unawaited(
    initAsmrAudioService(
      player,
      artUriFor: (item) => Uri.parse(api.coverUrl(item.work.idPadded)),
    )
        .timeout(
          const Duration(seconds: 5),
          onTimeout: () => null,
        )
        .catchError((_) => null),
  );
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
    downloads: DownloadService(api, audioCache: audioCache),
    translator: GeminiTranslator(),
    offlineTranslator: offlineTranslator,
    modelDownloadService: modelDownloadService,
    bergamotTranslator: bergamot,
    audioCache: audioCache,
  );
  // v0.9.3 (item 18): cache otomatis — begitu track BERHASIL mulai
  // diputar (hook PlayerService.onTrackStarted), unduh di background
  // ke cache supaya pemutaran berikutnya tidak load ulang. Track yang
  // sudah diunduh eksplisit tidak diduplikasi ke cache (file lokalnya
  // sudah ada). Gagal cache tidak pernah mengganggu pemutaran.
  player.onTrackStarted = (item) {
    unawaited(
      deps.downloads.isDownloaded(item.work, item.track).then((downloaded) {
        if (downloaded) return null;
        return audioCache.maybeCacheTrack(item.work, item.track);
      }).catchError((_) => null),
    );
  };
  // v0.9.3 (item 23 — tahap integrasi): pindahkan unduhan lama dari
  // folder internal (lokasi sebelum v0.9.3) ke folder eksternal baru,
  // sekali saat startup. Fire-and-forget: gagal/tidak ada file lama
  // tidak mengganggu startup; file yang namanya sudah ada di folder
  // baru dilewati.
  unawaited(deps.downloads.migrateLegacyDownloads().catchError((_) => 0));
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
    // v0.9.3 (item 11 — tahap integrasi): themeMode tersimpan
    // (AppStore.themeMode: 'system' | 'light' | 'dark') disambungkan
    // ke MaterialApp — tema terang webTheme(), gelap webThemeDark().
    // AnimatedBuilder supaya ganti tema dari Pengaturan / drawer
    // langsung berlaku tanpa restart. Catatan jujur: banyak layar
    // masih memakai warna WebColors.* hardcode (bukan Theme.of),
    // jadi tema gelap baru terasa penuh setelah warna-warna itu
    // dimigrasikan — di luar lingkup v0.9.3.
    return AnimatedBuilder(
      animation: deps.store,
      builder: (context, _) {
        return MaterialApp(
          title: 'Suara ASMR',
          debugShowCheckedModeBanner: false,
          theme: webTheme(),
          darkTheme: webThemeDark(),
          themeMode: themeModeFromString(deps.store.themeMode),
          home: HomePage(deps: deps),
        );
      },
    );
  }
}
