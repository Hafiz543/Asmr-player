import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'api/asmr_api.dart';
import 'app_deps.dart';
import 'player/player_service.dart';
import 'services/app_store.dart';
import 'services/download_service.dart';
import 'subtitle/offline_translator.dart';
import 'subtitle/translator.dart';
import 'ui/home_page.dart';
import 'ui/sora_font.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Offline-first (v0.3.0): TIDAK ADA await jaringan / plugin berat
  // sebelum runApp. Di v0.2.0, JustAudioBackground.init() di-await di sini
  // dan Beranda menunggu login guest — hasilnya splash screen nyangkut
  // (kotak ungu) walau VPN + Wi-Fi menyala.
  //
  // Init audio jalan di latar belakang: pemutaran baru dipakai setelah
  // user mengetuk track, saat itu init sudah lama selesai. Kalau init
  // gagal, error-nya ditelan — pemutaran lokal tetap dicoba, dan
  // notifikasi background mungkin tidak muncul, tapi aplikasi tetap
  // terbuka.
  unawaited(
    JustAudioBackground.init(
      androidNotificationChannelId: 'com.fiz.asmrplayer.channel.audio',
      androidNotificationChannelName: 'Pemutar ASMR',
      androidNotificationOngoing: true,
    ).catchError((_) {}),
  );
  // Font Sora dibundel sebagai base64 di kode (lib/ui/sora_font.dart)
  // — dimuat lokal dari memori, tanpa jaringan. Gagal dimuat pun tidak
  // memblokir: aplikasi jalan dengan font sistem.
  await loadSoraFonts();
  // AppStore.load hanya membaca SharedPreferences lokal (milidetik).
  final store = await AppStore.load();
  final api = AsmrApi(
    baseUrl: store.apiHostAuto ? null : store.apiHost,
  );
  // Token akun yang pernah dihubungkan dipakai lagi (bukan login guest).
  if (store.accountToken.isNotEmpty) {
    api.setToken(store.accountToken);
  }
  final player = PlayerService();
  final deps = AppDeps(
    api: api,
    store: store,
    player: player,
    downloads: DownloadService(api),
    translator: GeminiTranslator(),
    offlineTranslator: OfflineTranslator(),
  );
  // Login guest di awal, di latar belakang, tidak pernah memblokir UI
  // dan tidak pernah throw: maks 2 host x 8 dtk. Kalau gagal (tanpa
  // internet / VPN mati / timeout), Beranda menampilkan katalog tersimpan
  // + kartu error jujur + tombol "Coba lagi". Tidak ada retry otomatis.
  unawaited(api.loginGuestBackground());
  runApp(AsmrApp(deps: deps));
}

class AsmrApp extends StatelessWidget {
  const AsmrApp({super.key, required this.deps});
  final AppDeps deps;

  @override
  Widget build(BuildContext context) {
    // Gelap saja, seperti web — tidak ada mode terang.
    return MaterialApp(
      title: 'Suara ASMR',
      debugShowCheckedModeBanner: false,
      theme: webTheme(),
      darkTheme: webTheme(),
      themeMode: ThemeMode.dark,
      home: HomePage(deps: deps),
    );
  }
}
