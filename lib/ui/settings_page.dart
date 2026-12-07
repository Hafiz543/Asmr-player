// Pengaturan ala web (5 seksi + seksi ke-6 "Pembaruan aplikasi" khas
// APK yang dipertahankan). Gelap saja — tidak ada pilihan tema terang.
// Max width 672px.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/asmr_api.dart';
import '../app_deps.dart';
import '../services/update_checker.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

/// Wrapper halaman (untuk kompatibilitas) — isinya SettingsTab.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.deps});
  final AppDeps deps;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WebColors.bg,
      body: SafeArea(child: SettingsTab(deps: deps)),
    );
  }
}

class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key, required this.deps});
  final AppDeps deps;

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  late final TextEditingController _keyController;
  late final TextEditingController _tokenController;
  late final TextEditingController _proxyController;
  bool _autoHost = true;
  String _host = '';
  String _proxyUrl = '';
  String? _proxyLatency;
  final Map<String, String> _hostLatency = {};
  bool _testingHosts = false;
  String _mode = 'auto';
  String _offlineStatus = 'Memeriksa model…';
  bool _downloadingModels = false;
  bool _dual = true;
  double _scale = 1.0;
  int _offsetMs = 0;
  bool _accountConnected = false;
  String _accountLabel = '';
  bool _checkingAccount = false;
  String? _backupInfo;
  final _updateChecker = UpdateChecker();
  UpdateCheckResult? _updateResult;
  bool _checkingUpdate = false;

  AppDeps get deps => widget.deps;

  @override
  void initState() {
    super.initState();
    _keyController = TextEditingController(text: deps.store.geminiKey);
    _tokenController = TextEditingController();
    _proxyController = TextEditingController(text: deps.store.proxyUrl);
    _proxyUrl = deps.store.proxyUrl;
    _autoHost = deps.store.apiHostAuto;
    _host = deps.store.apiHost;
    _mode = deps.store.translationMode;
    _dual = deps.store.subtitleDual;
    _scale = deps.store.subtitleScale;
    _offsetMs = deps.store.subtitleOffsetMs;
    _accountConnected = deps.store.accountToken.isNotEmpty;
    _accountLabel = deps.store.accountName;
    _refreshOfflineStatus();
  }

  @override
  void dispose() {
    _keyController.dispose();
    _tokenController.dispose();
    _proxyController.dispose();
    super.dispose();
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
    // v0.7.0: pakai downloadModelsDetailed — timeout 5 menit/model,
    // retry otomatis, dan pesan diagnosis yang sebenarnya (bukan
    // sekadar "gagal"). Model diunduh dari server Google lewat
    // Google Play Services; kalau itu yang bermasalah, pesannya
    // menjelaskannya + langkah perbaikannya.
    final result = await deps.offlineTranslator.downloadModelsDetailed(
      onStatus: (msg) {
        if (mounted) setState(() => _offlineStatus = msg);
      },
    );
    final ok = result.ok;
    if (!mounted) return;
    await deps.store.setOfflineModelsDownloaded(ok);
    if (!mounted) return;
    setState(() {
      _downloadingModels = false;
      _offlineStatus = ok
          ? 'Model siap — terjemahan offline bisa dipakai.'
          : (result.error ??
              'Gagal mengunduh model. Coba lagi dengan koneksi yang '
                  'lebih cepat.');
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Model offline berhasil diunduh'
              : 'Gagal mengunduh model offline — lihat alasannya di atas, '
                  'lalu tekan "Unduh model" lagi.',
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _testHosts() async {
    setState(() {
      _testingHosts = true;
      _hostLatency.clear();
      _proxyLatency = null;
    });
    // Kalau proxy aktif, yang diuji cuma proxy itu (host langsung
    // tidak dipakai sama sekali).
    final proxy = deps.store.proxyUrl;
    if (proxy.isNotEmpty) {
      final api = AsmrApi(proxyUrl: proxy);
      final sw = Stopwatch()..start();
      try {
        await api.getWorks(page: 1, pageSize: 1);
        sw.stop();
        if (mounted) {
          setState(() => _proxyLatency = '${sw.elapsedMilliseconds} ms');
        }
      } catch (_) {
        if (mounted) setState(() => _proxyLatency = 'gagal');
      }
      if (mounted) setState(() => _testingHosts = false);
      return;
    }
    for (final host in AsmrApi.defaultHosts) {
      final api = AsmrApi(baseUrl: host);
      final sw = Stopwatch()..start();
      try {
        await api.getWorks(page: 1, pageSize: 1);
        sw.stop();
        if (mounted) {
          setState(() => _hostLatency[host] = '${sw.elapsedMilliseconds} ms');
        }
      } catch (_) {
        if (mounted) setState(() => _hostLatency[host] = 'gagal');
      }
    }
    if (mounted) setState(() => _testingHosts = false);
  }

  String _hostLabel(String host) =>
      host.replaceFirst('https://api.', '').replaceFirst('https://', '');

  /// Simpan proxy sendiri. URL harus https tanpa path/query.
  /// Proxy meneruskan token login guest (JWT) — karena itu HANYA
  /// pakai Worker yang kamu deploy sendiri (lihat proxy/README.md),
  /// jangan tempel URL relay publik acak.
  Future<void> _saveProxy() async {
    final normalized = AsmrApi.validateProxyUrl(_proxyController.text);
    if (normalized == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'URL proxy tidak valid. Harus https://... tanpa path/query, '
            'contoh: https://suara-asmr-xxx.username.workers.dev',
          ),
        ),
      );
      return;
    }
    await deps.store.setProxyUrl(normalized);
    deps.api.setProxyUrl(normalized);
    if (!mounted) return;
    setState(() {
      _proxyUrl = normalized;
      _proxyController.text = normalized;
      _proxyLatency = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Proxy disimpan. Semua panggilan API kini lewat proxy itu — '
          'coba "Uji koneksi" lalu buka Katalog.',
        ),
      ),
    );
  }

  Future<void> _clearProxy() async {
    await deps.store.clearProxyUrl();
    deps.api.clearProxy();
    if (!mounted) return;
    setState(() {
      _proxyUrl = '';
      _proxyController.clear();
      _proxyLatency = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Proxy dihapus. Kembali ke host api.asmr-* otomatis.'),
      ),
    );
  }

  Future<void> _selectHost(String? host) async {
    // Pilih host langsung = proxy tidak lagi dipakai.
    if (_proxyUrl.isNotEmpty) {
      await deps.store.clearProxyUrl();
      deps.api.clearProxy();
      setState(() {
        _proxyUrl = '';
        _proxyController.clear();
        _proxyLatency = null;
      });
    }
    if (host == null) {
      setState(() => _autoHost = true);
      await deps.store.setApiHostAuto(true);
      deps.api.setBaseUrl(AsmrApi.defaultHosts.first);
      return;
    }
    setState(() {
      _autoHost = false;
      _host = host;
    });
    await deps.store.setApiHostAuto(false);
    await deps.store.setApiHost(host);
    deps.api.setBaseUrl(host);
  }

  Future<void> _connectAccount() async {
    final token = _tokenController.text.trim();
    if (token.isEmpty) return;
    setState(() => _checkingAccount = true);
    await deps.store.setAccountToken(token);
    deps.api.setToken(token);
    final name = await deps.api.fetchAccountName();
    if (!mounted) return;
    if (name == null) {
      await deps.store.clearAccount();
      deps.api.clearToken();
      setState(() {
        _checkingAccount = false;
        _accountConnected = false;
        _accountLabel = '';
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Token tidak aktif. Periksa token lalu coba lagi.'),
          ),
        );
      }
      return;
    }
    await deps.store.setAccountName(name);
    setState(() {
      _checkingAccount = false;
      _accountConnected = true;
      _accountLabel = name;
    });
  }

  Future<void> _disconnectAccount() async {
    await deps.store.clearAccount();
    deps.api.clearToken();
    setState(() {
      _accountConnected = false;
      _accountLabel = '';
    });
  }

  Future<void> _exportBackup() async {
    final json = jsonEncode(deps.store.exportBackup());
    final name = backupFileName(DateTime.now());
    var path = '';
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$name');
      await file.writeAsString(json);
      path = file.path;
    } catch (_) {}
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    setState(() {
      _backupInfo =
          '${deps.store.favorites.length} favorit · ${deps.store.playlists.length} playlist · ${deps.store.historyEntries.length} riwayat'
          '${path.isNotEmpty ? '\nFile: $path' : ''}\nJSON juga disalin ke clipboard.';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Backup diekspor')),
    );
  }

  Future<void> _importBackup() async {
    final controller = TextEditingController();
    final pasted = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: WebColors.surface,
        title: Text(
          'Impor backup',
          style: soraStyle(size: 16, weight: FontWeight.bold),
        ),
        content: TextField(
          controller: controller,
          maxLines: 8,
          style: bodyStyle(size: 13),
          decoration: const InputDecoration(
            hintText: 'Tempel isi file backup JSON di sini…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Batal', style: TextStyle(color: WebColors.dim)),
          ),
          FilledButton(
            style: pinkPillStyle(),
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Impor'),
          ),
        ],
      ),
    );
    if (pasted == null || pasted.trim().isEmpty) return;
    try {
      final counts = await deps.store.importBackup(pasted.trim());
      if (!mounted) return;
      setState(() {
        _backupInfo =
            'Dipulihkan: ${counts['favorites']} favorit · ${counts['playlists']} playlist · ${counts['history']} riwayat.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Backup berhasil diimpor')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal impor backup: $e')),
        );
      }
    }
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
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 672),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 160),
          children: [
            sectionTitle('Subtitle'),
            Text(
              'Ukuran font: ${(_scale * 100).round()}%',
              style: bodyStyle(size: 14),
            ),
            Slider(
              value: _scale,
              min: 0.8,
              max: 1.6,
              divisions: 8,
              onChanged: (v) async {
                setState(() => _scale = v);
                await deps.store.setSubtitleScale(v);
              },
            ),
            Text(
              'Contoh baris subtitle',
              style: TextStyle(fontSize: 16 * _scale),
            ),
            const SizedBox(height: 12),
            Text(
              'Geser waktu (offset): ${_offsetMs >= 0 ? '+' : ''}$_offsetMs ms',
              style: bodyStyle(size: 14),
            ),
            Slider(
              value: _offsetMs.toDouble(),
              min: -2000,
              max: 2000,
              divisions: 40,
              onChanged: (v) async {
                final ms = v.round();
                setState(() => _offsetMs = ms);
                await deps.store.setSubtitleOffsetMs(ms);
              },
            ),
            const Text(
              'Positif = subtitle muncul lebih lambat, negatif = lebih cepat.',
              style: TextStyle(color: WebColors.dim, fontSize: 12),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tampilkan dua bahasa',
                        style: bodyStyle(size: 14),
                      ),
                      Text(
                        'Baris Indonesia + Jepang asli ditampilkan bersamaan di pemutar.',
                        style: bodyStyle(size: 12, color: WebColors.dim),
                      ),
                    ],
                  ),
                ),
                Checkbox(
                  value: _dual,
                  onChanged: (v) async {
                    final next = v ?? false;
                    setState(() => _dual = next);
                    await deps.store.setSubtitleDual(next);
                  },
                ),
              ],
            ),
            const SizedBox(height: 32),
            sectionTitle('Terjemahan Gemini'),
            const Text(
              'Tanpa kunci, subtitle diterjemahkan model bawaan di HP '
              '(offline). Dengan kunci Gemini milikmu, terjemahan memakai '
              'kuota Gemini-mu dan biasanya lebih natural. Terjemahan '
              'di-cache di HP.',
              style: TextStyle(color: WebColors.dim, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _keyController,
              obscureText: true,
              style: bodyStyle(size: 14),
              decoration: const InputDecoration(
                hintText: 'Kunci API Gemini (AIza…)',
              ),
              onChanged: (v) => deps.store.setGeminiKey(v.trim()),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                pinkButton('Simpan', () {
                  deps.store.setGeminiKey(_keyController.text.trim());
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Kunci Gemini disimpan')),
                  );
                }),
                const SizedBox(width: 8),
                if (deps.store.geminiKey.isNotEmpty)
                  surfaceButton('Hapus', () async {
                    _keyController.clear();
                    await deps.store.setGeminiKey('');
                    setState(() {});
                  }),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Mode terjemahan: ${_mode == 'auto' ? 'Otomatis' : _mode == 'offline' ? 'Offline' : 'Gemini'}',
              style: bodyStyle(size: 14),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final m in const [
                  ('auto', 'Otomatis'),
                  ('offline', 'Offline'),
                  ('gemini', 'Gemini'),
                ])
                  GestureDetector(
                    onTap: () async {
                      setState(() => _mode = m.$1);
                      await deps.store.setTranslationMode(m.$1);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: _mode == m.$1
                            ? WebColors.accent
                            : WebColors.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _mode == m.$1
                              ? WebColors.accent
                              : WebColors.border,
                        ),
                      ),
                      child: Text(
                        m.$2,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _mode == m.$1
                              ? Colors.white
                              : WebColors.dim,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Otomatis: pakai Gemini kalau ada kunci, kalau tidak ada kunci '
              'pakai Offline. Offline: terjemahan jalan di HP tanpa internet '
              'dan tanpa kunci, setelah model diunduh sekali. Kualitas '
              'offline lebih literal dan kurang natural dibanding Gemini.',
              style: TextStyle(color: WebColors.dim, fontSize: 12),
            ),
            const SizedBox(height: 12),
            Text(_offlineStatus, style: bodyStyle(size: 13)),
            const SizedBox(height: 8),
            pinkButton(
              _downloadingModels
                  ? 'Mengunduh model…'
                  : 'Unduh model offline (Jepang + Indonesia)',
              _downloadingModels ? null : _downloadOfflineModels,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Terjemahkan judul track',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Judul track Jepang diterjemahkan ke Indonesia '
                        '(mesin yang sama dengan subtitle) dan di-cache. '
                        'Judul asli tetap tampil di bawahnya.',
                        style: TextStyle(color: WebColors.dim, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Checkbox(
                  value: deps.store.translateTrackTitles,
                  onChanged: (v) async {
                    await deps.store.setTranslateTrackTitles(v ?? true);
                    setState(() {});
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            surfaceButton('Hapus cache terjemahan', () async {
              await deps.store.clearTranslationCache();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Cache terjemahan dihapus')),
                );
              }
            }),
            const SizedBox(height: 32),
            sectionTitle('Koneksi & host API'),
            const Text(
              'Semua data diambil lewat API asmr.one. "Otomatis" mencoba '
              'ke-4 host berurutan (host saat ini dulu, lalu yang lain) '
              'kalau koneksi gagal / timeout / 403, dan mengingat host '
              'yang berhasil untuk dibuka berikutnya.',
              style: TextStyle(color: WebColors.dim, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Text(
              _proxyUrl.isNotEmpty
                  ? 'Jalur aktif: proxy $_proxyUrl'
                  : 'Jalur aktif: ${deps.api.usingProxy ? deps.api.baseUrl : _hostLabel(deps.api.baseUrl)}',
              style: bodyStyle(size: 13),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _hostPill(null, 'Otomatis', _autoHost),
                for (final h in AsmrApi.defaultHosts)
                  _hostPill(h, _hostLabel(h), !_autoHost && _host == h),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Proxy sendiri (tanpa VPN)',
              style: bodyStyle(size: 14, weight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            const Text(
              'Kalau semua host api.asmr-* diblokir dari jaringanmu, '
              'satu-satunya jalan katalog tanpa VPN adalah lewat server '
              'perantara di luar Indonesia. Deploy Cloudflare Worker di '
              'folder proxy/ repo ini (akun Cloudflare gratis, ±5 menit, '
              'lihat proxy/README.md), lalu tempel URL Worker-nya di '
              'bawah. Proxy itu meneruskan token login guest (JWT) — '
              'karena itu HANYA pakai Worker yang kamu deploy sendiri, '
              'jangan tempel URL relay publik acak.',
              style: TextStyle(color: WebColors.dim, fontSize: 13),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _proxyController,
              style: bodyStyle(size: 14),
              decoration: const InputDecoration(
                hintText:
                    'https://nama-worker.username.workers.dev',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                pinkButton('Simpan proxy', _saveProxy),
                const SizedBox(width: 8),
                if (_proxyUrl.isNotEmpty)
                  surfaceButton('Hapus proxy', _clearProxy),
              ],
            ),
            if (_proxyLatency != null) ...[
              const SizedBox(height: 8),
              Text(
                'Proxy · $_proxyLatency',
                style: bodyStyle(size: 13),
              ),
            ],
            if (_proxyUrl.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                'Proxy aktif — pilihan host di atas tidak dipakai '
                'selama proxy tersimpan. Pilih salah satu host untuk '
                'kembali ke jalur langsung.',
                style: TextStyle(color: WebColors.dim, fontSize: 12),
              ),
            ],
            const SizedBox(height: 12),
            surfaceButton(
              _testingHosts ? 'Menguji…' : 'Uji koneksi',
              _testingHosts ? null : _testHosts,
            ),
            const SizedBox(height: 32),
            sectionTitle('Akun asmr.one'),
            const Text(
              'Login di situs asmr.one TIDAK otomatis ikut ke aplikasi ini: '
              'browser memisahkan penyimpanan per situs, dan APK tidak bisa '
              'membaca login browser. Untuk memakai akunmu di sini, buka '
              'asmr.one di browser, salin token dari localStorage (kunci '
              '`token`), lalu tempel di bawah.',
              style: TextStyle(color: WebColors.dim, fontSize: 13),
            ),
            const SizedBox(height: 12),
            if (_accountConnected) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: WebColors.surface,
                  border: Border.all(color: WebColors.border),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _accountLabel.isNotEmpty
                      ? '✓ Terhubung sebagai $_accountLabel'
                      : '✓ Token tersimpan, tapi sesi tidak aktif lagi',
                  style: bodyStyle(size: 13),
                ),
              ),
              const SizedBox(height: 8),
              surfaceButton('Putuskan', _disconnectAccount),
            ] else ...[
              TextField(
                controller: _tokenController,
                obscureText: true,
                style: bodyStyle(size: 14),
                decoration: const InputDecoration(
                  hintText: 'Tempel token sesi asmr.one…',
                ),
              ),
              const SizedBox(height: 8),
              pinkButton(
                _checkingAccount ? 'Menghubungkan…' : 'Hubungkan',
                _checkingAccount ? null : _connectAccount,
              ),
            ],
            const SizedBox(height: 32),
            sectionTitle('Backup data'),
            const Text(
              'Favorit, playlist, riwayat, dan setelan (termasuk kunci '
              'Gemini) tersimpan di HP ini. Ekspor jadi satu file JSON; '
              'token akun TIDAK ikut diekspor.',
              style: TextStyle(color: WebColors.dim, fontSize: 13),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                pinkButton('Ekspor backup', _exportBackup),
                const SizedBox(width: 8),
                surfaceButton('Impor backup', _importBackup),
              ],
            ),
            if (_backupInfo != null) ...[
              const SizedBox(height: 8),
              Text(
                _backupInfo!,
                style: const TextStyle(
                  color: WebColors.dim,
                  fontSize: 12,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              '${deps.store.favorites.length} favorit · '
              '${deps.store.playlists.length} playlist · '
              '${deps.store.historyEntries.length} riwayat',
              style: const TextStyle(color: WebColors.dim, fontSize: 12),
            ),
            const SizedBox(height: 32),
            sectionTitle('Pembaruan aplikasi'),
            Text(
              'Versi saat ini: $kAppVersion+$kAppBuildNumber',
              style: bodyStyle(size: 14),
            ),
            const SizedBox(height: 4),
            const Text(
              'Aplikasi mengecek file version.json di repo GitHub, lalu '
              'fallback ke GitHub Releases. Repo sudah publik, jadi cek '
              'bisa jalan tanpa login.',
              style: TextStyle(color: WebColors.dim, fontSize: 13),
            ),
            const SizedBox(height: 12),
            pinkButton(
              _checkingUpdate ? 'Mengecek…' : 'Cek Pembaruan',
              _checkingUpdate ? null : _checkUpdate,
            ),
            if (_updateResult != null) ...[
              const SizedBox(height: 8),
              Text(_updateResult!.message, style: bodyStyle(size: 14)),
              if (_updateResult!.changelog != null &&
                  _updateResult!.changelog!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Yang baru:\n${_updateResult!.changelog!}',
                    style: bodyStyle(size: 13, color: WebColors.dim),
                  ),
                ),
              if (_updateResult!.hasUpdate &&
                  _updateResult!.downloadUrl != null) ...[
                const SizedBox(height: 8),
                pinkButton(
                  'Buka halaman unduhan',
                  () => _openDownload(_updateResult!.downloadUrl!),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => _openDownload(UpdateChecker.actionsPageUrl),
                  child: const Text(
                    'Buka tab Actions (artifact APK)',
                    style: TextStyle(color: WebColors.accentDim),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 32),
            const Text(
              'Tentang\n'
              'Suara ASMR v0.6.0 — proyek pribadi, bukan aplikasi resmi '
              'asmr.one. Jangan dipublikasikan ke Play Store '
              '(konten dewasa R18). Dukung kreator aslinya dengan membeli '
              'karya di DLsite kalau memungkinkan.',
              style: TextStyle(color: WebColors.dim, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hostPill(String? host, String label, bool active) {
    final latency = host == null ? null : _hostLatency[host];
    return GestureDetector(
      onTap: () => _selectHost(host),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active ? WebColors.accent : WebColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? WebColors.accent : WebColors.border,
          ),
        ),
        child: Text(
          latency != null ? '$label · $latency' : label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: active ? Colors.white : WebColors.dim,
          ),
        ),
      ),
    );
  }
}
