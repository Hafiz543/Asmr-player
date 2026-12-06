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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.fiz.asmrplayer.channel.audio',
    androidNotificationChannelName: 'Pemutar ASMR',
    androidNotificationOngoing: true,
  );
  final store = await AppStore.load();
  final api = AsmrApi(baseUrl: store.apiHost);
  final player = PlayerService();
  final deps = AppDeps(
    api: api,
    store: store,
    player: player,
    downloads: DownloadService(api),
    translator: GeminiTranslator(),
    offlineTranslator: OfflineTranslator(),
  );
  // Login guest di awal (di latar belakang, jangan blokir UI).
  // Kalau gagal (mis. blokir region / jaringan), halaman utama tetap
  // terbuka dan menampilkan pesan error yang jujur + tombol coba lagi.
  unawaited(api.loginGuest().catchError((_) => ''));
  runApp(AsmrApp(deps: deps));
}

class AsmrApp extends StatelessWidget {
  const AsmrApp({super.key, required this.deps});
  final AppDeps deps;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Suara ASMR',
      debugShowCheckedModeBanner: false,
      themeMode: switch (deps.store.themeMode) {
        'dark' => ThemeMode.dark,
        'light' => ThemeMode.light,
        _ => ThemeMode.system,
      },
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7C5CFF),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7C5CFF),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: HomePage(deps: deps),
    );
  }
}
