import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/asmr_api.dart';
import '../app_deps.dart';
import '../services/update_checker.dart';

/// Pengaturan: host API, kunci Gemini, translate, subtitle, tema, cache.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _keyController;
  String _host = '';
  String _theme = 'system';
  bool _translate = true;
  bool _onlySubtitle = false;
  double _subtitleSize = 18;
  int _offsetMs = 0;
  String? _testResult;
  String _mode = 'auto';
  String _offlineStatus = 'Memeriksa model…';
  bool _downloadingModels = false;
  final _updateChecker = UpdateChecker();
  UpdateCheckResult? _updateResult;
  bool _checkingUpdate = false;

  AppDeps get deps => widget.deps;

  @override
  void initState() {
    super.initState();
    _keyController = TextEditingController(text: deps.store.geminiKey);
    _host = deps.store.apiHost;
    _theme = deps.store.themeMode;
    _translate = deps.store.translateEnabled;
    _onlySubtitle = deps.store.onlySubtitle;
    _subtitleSize = deps.store.subtitleSize;
    _offsetMs = deps.store.subtitleOffsetMs;
    _mode = deps.store.translationMode;
    _refreshOfflineStatus();
  }

  Future<void> _refreshOfflineStatus() async {
    final ready = await deps.offlineTranslator.checkModels();
    if (!mounted) return;
    setState(() {
      _offlineStatus = ready
          ? 'Model siap — terjemahan offline bisa dipakai.'
          : 'Model belum diunduh.';
    });
  }

  Future<void> _downloadOfflineModels() async {
    setState(() {
      _downloadingModels = true;
      _offlineStatus = 'Mengunduh model…';
    });
    final ok = await deps.offlineTranslator.downloadModels(
      onStatus: (msg) {
        if (mounted) setState(() => _offlineStatus = msg);
      },
    );
    if (!mounted) return;
    await deps.store.setOfflineModelsDownloaded(ok);
    if (!mounted) return;
    setState(() {
      _downloadingModels = false;
      _offlineStatus = ok
          ? 'Model siap — terjemahan offline bisa dipakai.'
          : 'Gagal mengunduh model. Periksa internet (pakai VPN kalau '
              'perlu — model diunduh dari server Google) lalu coba lagi.';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Model offline berhasil diunduh'
              : 'Gagal mengunduh model offline',
        ),
      ),
    );
  }

  Future<void> _checkUpdate() async {
    setState(() {
      _checkingUpdate = true;
      _updateResult = null;
    });
    final result = await _updateChecker.check();
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      _updateResult = result;
    });
  }

  Future<void> _openDownload(String url) async {
    final uri = Uri.parse(url);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tidak bisa membuka browser: $url')),
      );
    }
  }

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _testHost() async {
    setState(() => _testResult = 'Menguji...');
    try {
      final api = AsmrApi(baseUrl: _host);
      final token = await api.loginGuest();
      final page = await api.getWorks(page: 1, pageSize: 1);
      if (!mounted) return;
      setState(() {
        _testResult = 'OK — login guest berhasil, '
            'token ${token.length} karakter, '
            'total karya: ${page.totalCount}.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testResult = 'Gagal: $e\n'
            'Coba host lain, periksa jaringan, atau pakai VPN '
            '(blokir region asmr.one mengecek Accept-Language).';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Server asmr.one',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: AsmrApi.defaultHosts.contains(_host)
                ? _host
                : AsmrApi.defaultHosts.first,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Host API',
            ),
            items: AsmrApi.defaultHosts
                .map((h) => DropdownMenuItem(value: h, child: Text(h)))
                .toList(),
            onChanged: (v) async {
              if (v == null) return;
              setState(() => _host = v);
              await deps.store.setApiHost(v);
              deps.api.setBaseUrl(v);
            },
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _testHost,
            child: const Text('Uji koneksi + login guest'),
          ),
          if (_testResult != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_testResult!),
            ),
          const Divider(height: 32),
          const Text(
            'Terjemahan subtitle',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _mode,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Mode terjemahan',
            ),
            items: const [
              DropdownMenuItem(
                value: 'auto',
                child: Text('Otomatis'),
              ),
              DropdownMenuItem(
                value: 'offline',
                child: Text('Offline — ML Kit di HP'),
              ),
              DropdownMenuItem(
                value: 'gemini',
                child: Text('Gemini (butuh kunci API)'),
              ),
            ],
            onChanged: (v) async {
              if (v == null) return;
              setState(() => _mode = v);
              await deps.store.setTranslationMode(v);
            },
          ),
          const SizedBox(height: 4),
          const Text(
            'Otomatis: pakai Gemini kalau ada kunci, kalau tidak ada kunci '
            'pakai Offline. Offline: terjemahan jalan di HP tanpa internet '
            'dan tanpa kunci, setelah model diunduh sekali.',
          ),
          const SizedBox(height: 16),
          const Text(
            'Terjemahan offline (ML Kit)',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          const Text(
            'Jujur: kualitasnya lebih literal dan kurang natural dibanding '
            'Gemini, karena ML Kit menerjemahkan per baris tanpa konteks '
            'dan modelnya jauh lebih kecil. Kelebihannya: gratis, tanpa '
            'kunci API, dan bisa dipakai offline setelah model diunduh.',
          ),
          const SizedBox(height: 8),
          Text(_offlineStatus),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _downloadingModels ? null : _downloadOfflineModels,
            child: _downloadingModels
                ? const Text('Mengunduh model…')
                : const Text('Unduh model offline (Jepang + Indonesia)'),
          ),
          const SizedBox(height: 4),
          const Text(
            'Model diunduh sekali dari server Google (puluhan MB per '
            'bahasa, memakai data seluler kalau tidak ada Wi-Fi). Butuh '
            'internet — pakai VPN kalau unduhan gagal.',
          ),
          const Divider(height: 32),
          const Text(
            'Terjemahan Gemini',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          const Text(
            'Masukkan kunci API Gemini gratis milikmu (Google AI Studio). '
            'Kunci hanya tersimpan di HP ini, tidak dikirim ke mana pun '
            'selain Google. Tanpa kunci, subtitle tampil apa adanya '
            '(Jepang saja) — kecuali mode Offline dipilih.',
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _keyController,
            obscureText: true,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Kunci API Gemini',
              hintText: 'AIza...',
            ),
            onChanged: (v) => deps.store.setGeminiKey(v.trim()),
          ),
          SwitchListTile(
            title: const Text('Terjemahan otomatis'),
            subtitle: const Text('Jepang -> Bahasa Indonesia, batch 20 baris'),
            value: _translate,
            onChanged: (v) async {
              setState(() => _translate = v);
              await deps.store.setTranslateEnabled(v);
            },
          ),
          const Divider(height: 32),
          const Text(
            'Subtitle',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          SwitchListTile(
            title: const Text('Hanya tampilkan karya ber-subtitle'),
            value: _onlySubtitle,
            onChanged: (v) async {
              setState(() => _onlySubtitle = v);
              await deps.store.setOnlySubtitle(v);
            },
          ),
          ListTile(
            title: const Text('Ukuran font subtitle'),
            subtitle: Slider(
              value: _subtitleSize,
              min: 14,
              max: 28,
              divisions: 7,
              label: '${_subtitleSize.toInt()}',
              onChanged: (v) async {
                setState(() => _subtitleSize = v);
                await deps.store.setSubtitleSize(v);
              },
            ),
          ),
          ListTile(
            title: const Text('Geser waktu subtitle (ms)'),
            subtitle: Text(
              '$_offsetMs ms (positif = subtitle lebih awal, '
              'negatif = lebih lambat)',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.remove),
                  onPressed: () async {
                    setState(() => _offsetMs -= 100);
                    await deps.store.setSubtitleOffsetMs(_offsetMs);
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: () async {
                    setState(() => _offsetMs += 100);
                    await deps.store.setSubtitleOffsetMs(_offsetMs);
                  },
                ),
              ],
            ),
          ),
          const Divider(height: 32),
          const Text(
            'Tampilan',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          DropdownButtonFormField<String>(
            initialValue: _theme,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Tema',
            ),
            items: const [
              DropdownMenuItem(value: 'system', child: Text('Ikuti sistem')),
              DropdownMenuItem(value: 'dark', child: Text('Gelap')),
              DropdownMenuItem(value: 'light', child: Text('Terang')),
            ],
            onChanged: (v) async {
              if (v == null) return;
              setState(() => _theme = v);
              await deps.store.setThemeMode(v);
            },
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () async {
              await deps.store.clearTranslationCache();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Cache terjemahan dihapus')),
                );
              }
            },
            child: const Text('Hapus cache terjemahan'),
          ),
          const Divider(height: 32),
          const Text(
            'Pembaruan aplikasi',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 8),
          const Text('Versi saat ini: $kAppVersion+$kAppBuildNumber'),
          const SizedBox(height: 4),
          const Text(
            'Aplikasi mengecek file version.json di repo GitHub, lalu '
            'fallback ke GitHub Releases. Repo ini private, jadi unduhan '
            'otomatis di dalam aplikasi tidak bisa — tombol di bawah '
            'membuka GitHub di browser (di sana kamu sudah login), lalu '
            'unduh artifact APK terbaru dari tab Actions.',
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _checkingUpdate ? null : _checkUpdate,
            child: _checkingUpdate
                ? const Text('Mengecek…')
                : const Text('Cek Pembaruan'),
          ),
          if (_updateResult != null) ...[
            const SizedBox(height: 8),
            Text(_updateResult!.message),
            if (_updateResult!.changelog != null &&
                _updateResult!.changelog!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Yang baru:\n${_updateResult!.changelog!}'),
              ),
            if (_updateResult!.hasUpdate &&
                _updateResult!.downloadUrl != null) ...[
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => _openDownload(_updateResult!.downloadUrl!),
                child: const Text('Buka halaman unduhan'),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: () =>
                    _openDownload(UpdateChecker.actionsPageUrl),
                child: const Text('Buka tab Actions (artifact APK)'),
              ),
            ],
          ],
          const SizedBox(height: 16),
          const Text(
            'Tentang\n'
            'Suara ASMR v0.3.0 — proyek pribadi, bukan aplikasi resmi '
            'asmr.one. Jangan dipublikasikan ke Play Store '
            '(konten dewasa R18). Dukung kreator aslinya dengan membeli '
            'karya di DLsite kalau memungkinkan.',
            style: TextStyle(color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
