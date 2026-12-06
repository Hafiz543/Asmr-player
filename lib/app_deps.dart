import 'package:flutter/foundation.dart';

import 'api/asmr_api.dart';
import 'player/player_service.dart';
import 'services/app_store.dart';
import 'services/download_service.dart';
import 'subtitle/offline_translator.dart';
import 'subtitle/translator.dart';

/// Dependensi aplikasi (satu instance selama app hidup).
/// Dibuat di main() setelah SharedPreferences siap.
class AppDeps {
  AppDeps({
    required this.api,
    required this.store,
    required this.player,
    required this.downloads,
    required this.translator,
    required this.offlineTranslator,
  });

  final AsmrApi api;
  final AppStore store;
  final PlayerService player;
  final DownloadService downloads;
  final GeminiTranslator translator;
  final OfflineTranslator offlineTranslator;

  /// Baris subtitle yang sedang aktif (untuk baris kedua mini player).
  /// Diperbarui PlayerPage lewat post-frame callback.
  final ValueNotifier<String?> activeSubtitleLine = ValueNotifier(null);

  /// Permintaan pencarian katalog dari luar tab Katalog (misalnya dari
  /// drawer Circles/Tags/VAs atau dari pill tag/VA di detail). CatalogTab
  /// mendengarkan notifier ini; nilai null = tidak ada permintaan.
  /// Di-set lalu dibaca sekali oleh CatalogTab (yang mengosongkannya).
  final ValueNotifier<String?> catalogSearchRequest = ValueNotifier(null);

  void requestCatalogSearch(String query) {
    catalogSearchRequest.value = query;
  }

  String streamUrlFor(String? mediaStreamUrl, String hash) {
    if (mediaStreamUrl != null && mediaStreamUrl.isNotEmpty) {
      return mediaStreamUrl;
    }
    return api.streamUrl(hash);
  }
}
