// Pengaturan ala web (5 seksi + seksi ke-6 "Pembaruan aplikasi" khas
// APK yang dipertahankan). Gelap saja — tidak ada pilihan tema terang.
// Max width 672px.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:file_picker/file_picker.dart';

import '../api/asmr_api.dart';
import '../app_deps.dart';
import '../services/audio_cache.dart';
import '../services/file_access.dart';
import '../services/update_checker.dart';
import '../subtitle/bergamot_translator.dart';
import '../subtitle/model_download_service.dart';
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
  // v0.8.0: status unduhan TIDAK LAGI disimpan di State widget
  // (itu yang membuat tombol stuck di v0.7.0 kalau Future
  // menggantung) — melainkan di ModelDownloadService (hidup selama
  // aplikasi hidup, di AppDeps). Widget ini hanya me-render-nya.
  // Self-test registrasi plugin native: null = sedang diperiksa,
  // false = plugin tidak terdaftar di build ini (bug build, bukan
  // jaringan) — ditampilkan apa adanya.
  bool? _pluginAlive;
  Map<String, String>? _bergamotStatus;
  bool _importingModels = false;
  String? _bergamotTestResult;
  bool _dual = true;
  double _scale = 1.0;
  int _offsetMs = 0;
  // v0.9.3: mode subtitle (item 4) + tema (item 11) + blacklist (item 21)
  // + kualitas streaming (item 20).
  String _subtitleMode = 'asli';
  String _themeMode = 'system';
  String _streamingQuality = 'smooth';
  late final TextEditingController _tagController;
  // v0.9.3: folder unduhan + cache audio (item 18 + 23).
  String? _downloadFolderPath;
  // v0.9.4 (Bug E): status izin file. null = belum diperiksa.
  bool? _filePermissionGranted;
  int? _audioCacheSize;
  bool _clearingAudioCache = false;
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
    _subtitleMode = deps.store.subtitleMode;
    _themeMode = deps.store.themeMode;
    _streamingQuality = deps.store.streamingQuality;
    _tagController = TextEditingController();
    _accountConnected = deps.store.accountToken.isNotEmpty;
    _accountLabel = deps.store.accountName;
    _refreshOfflineStatus();
    _refreshDownloadFolder();
    _refreshFilePermission();
    _refreshAudioCacheSize();
  }

  @override
  void dispose() {
    _keyController.dispose();
    _tokenController.dispose();
    _proxyController.dispose();
    _tagController.dispose();
    super.dispose();
  }

  /// Path folder unduhan (item 23) — dimuat sekali saat halaman dibuka.
  Future<void> _refreshDownloadFolder() async {
    try {
      final path = await deps.downloads.downloadFolderPath;
      if (!mounted) return;
      setState(() => _downloadFolderPath = path);
    } catch (_) {}
  }

  /// Status izin file (v0.9.4, Bug E) — dimuat saat halaman dibuka
  /// dan sesudah izin diminta.
  Future<void> _refreshFilePermission() async {
    final granted = await FileAccess.isFilePermissionGranted();
    if (!mounted) return;
    setState(() => _filePermissionGranted = granted);
  }

  /// Minta izin file, lalu perbarui statusnya.
  Future<void> _requestFilePermission() async {
    await FileAccess.requestFilePermission();
    // Dialog izin sistem muncul async — status baru bisa dibaca
    // setelah pengguna menjawab; cek ulang sesudah jeda singkat
    // supaya baris status ikut berubah kalau sudah diizinkan.
    await Future<void>.delayed(const Duration(seconds: 1));
    await _refreshFilePermission();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Ketuk "Izinkan" pada dialog izin yang muncul. Kalau tidak '
          'ada dialog, aktifkan manual lewat "Buka pengaturan '
          'aplikasi".',
        ),
      ),
    );
  }

  /// Ukuran cache audio (item 18) — dimuat saat halaman dibuka dan
  /// sesudah cache dibersihkan.
  Future<void> _refreshAudioCacheSize() async {
    try {
      final size = await AudioCache(deps.api).cacheSizeBytes();
      if (!mounted) return;
      setState(() => _audioCacheSize = size);
    } catch (_) {}
  }

  /// Tag yang dikenal aplikasi (id → nama), dari karya favorit +
  /// katalog tersimpan — dipakai untuk memilih tag blacklist tanpa
  /// endpoint daftar tag (item 21). Nama dicari di sini; kalau tidak
  /// ketemu, pengguna memasukkan ID tag (angka).
  Map<int, String> get _knownTags {
    final out = <int, String>{};
    for (final w in [
      ...deps.store.favoriteWorks,
      ...deps.store.cachedWorks,
    ]) {
      for (final t in w.tags) {
        // NamedRef.id berupa String — hanya tag dengan ID angka yang
        // bisa masuk blacklist (filter memakai tag.id int).
        final id = int.tryParse(t.id);
        if (id != null) out.putIfAbsent(id, () => t.name);
      }
    }
    return out;
  }

  Future<void> _addBlockedTag(int id) async {
    await deps.store.addBlockedTagId(id);
    _tagController.clear();
    if (mounted) setState(() {});
  }

  /// Tambah tag blacklist dari ketikan: angka = ID tag langsung,
  /// nama = dicocokkan ke tag yang dikenal (favorit/katalog
  /// tersimpan). Kalau nama cocok ke beberapa tag, pengguna memilih
  /// dari dialog; kalau tidak ada yang cocok, beri tahu jujur.
  Future<void> _addBlockedTagFromInput() async {
    final input = _tagController.text.trim();
    if (input.isEmpty) return;
    final asId = int.tryParse(input);
    if (asId != null) {
      await _addBlockedTag(asId);
      return;
    }
    final needle = input.toLowerCase();
    final matches = _knownTags.entries
        .where((e) => e.value.toLowerCase().contains(needle))
        .toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    if (matches.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Tag "$input" tidak ditemukan di karya favorit / katalog '
            'tersimpan. Masukkan ID tag (angka) — mis. BL = 37.',
          ),
        ),
      );
      return;
    }
    if (matches.length == 1) {
      await _addBlockedTag(matches.first.key);
      return;
    }
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: WebColors.surface,
        title: Text(
          'Pilih tag',
          style: soraStyle(size: 16, weight: FontWeight.bold),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final m in matches)
                ListTile(
                  title: Text(m.value, style: bodyStyle(size: 14)),
                  subtitle: Text(
                    'ID ${m.key}',
                    style: bodyStyle(size: 12, color: WebColors.dim),
                  ),
                  onTap: () => Navigator.of(context).pop(m.key),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Batal', style: TextStyle(color: WebColors.dim)),
          ),
        ],
      ),
    );
    if (picked != null) await _addBlockedTag(picked);
  }

  /// Buka folder unduhan di file manager (item 23, diperbaiki
  /// v0.9.4 Bug E). Urutan: minta izin file dulu kalau belum ada
  /// (fitur file lokal), lalu intent tree native; kalau gagal, coba
  /// URI dokumen lama lalu file://; kalau semuanya gagal, tampilkan
  /// path + tombol salin (bukan snackbar singkat yang mudah terlewat).
  Future<void> _openDownloadFolder() async {
    final path = _downloadFolderPath ??
        await deps.downloads.downloadFolderPath;
    // Izin file diminta saat fitur file lokal dipakai (v0.9.4).
    if (!await FileAccess.isFilePermissionGranted()) {
      await FileAccess.requestFilePermission();
      await _refreshFilePermission();
    }
    var opened = await FileAccess.openDownloadFolder(path);
    if (!opened) {
      final docUri = _documentUriFor(path);
      try {
        if (docUri != null) {
          opened = await launchUrl(
            Uri.parse(docUri),
            mode: LaunchMode.externalApplication,
          );
        }
      } catch (_) {}
    }
    if (!opened) {
      try {
        opened = await launchUrl(
          Uri.directory(path),
          mode: LaunchMode.externalApplication,
        );
      } catch (_) {}
    }
    if (!mounted) return;
    if (opened) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'File manager tidak bisa dibuka otomatis. Folder unduhan: $path',
        ),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: 'Salin path',
          onPressed: () {
            Clipboard.setData(ClipboardData(text: path));
          },
        ),
      ),
    );
  }

  /// URI dokumen `content://.../document/primary:...` untuk satu path
  /// di bawah `/Android/data/` — null kalau path bukan di sana.
  String? _documentUriFor(String path) {
    const marker = '/Android/data/';
    final i = path.indexOf(marker);
    if (i < 0) return null;
    final rel = path.substring(i + marker.length);
    final encoded = Uri.encodeComponent(rel);
    return 'content://com.android.externalstorage.documents'
        '/document/primary%3A$encoded';
  }

  /// Hapus cache audio (item 18) setelah konfirmasi: file milik karya
  /// favorit dan yang sudah di-download dipertahankan.
  Future<void> _clearAudioCache() async {
    final size = _audioCacheSize;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: WebColors.surface,
        title: Text(
          'Hapus cache audio?',
          style: soraStyle(size: 16, weight: FontWeight.bold),
        ),
        content: Text(
          'Menghapus ${size == null ? 'isi' : formatSize(size)} cache audio.'
          '\nLagu dari karya favorit dan yang sudah di-download TIDAK '
          'dihapus.',
          style: bodyStyle(size: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal', style: TextStyle(color: WebColors.dim)),
          ),
          FilledButton(
            style: pinkPillStyle(),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _clearingAudioCache = true);
    try {
      final deleted = await AudioCache(deps.api).clearAudioCache(
        favoriteWorkIds: deps.store.favorites,
        downloadedFileNames:
            deps.store.downloadRecords.map((r) => r.fileName).toSet(),
      );
      await _refreshAudioCacheSize();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cache audio dihapus: $deleted file')),
      );
    } finally {
      if (mounted) setState(() => _clearingAudioCache = false);
    }
  }

  Future<void> _refreshOfflineStatus() async {
    final ready = await deps.offlineTranslator.checkModels();
    final alive = await deps.offlineTranslator.channelAlive();
    final bergamotStatus = await deps.bergamotTranslator.status();
    if (!mounted) return;
    setState(() {
      _offlineStatus = ready
          ? 'Model siap — terjemahan offline bisa dipakai.'
          : 'Model belum diunduh.';
      _pluginAlive = alive;
      _bergamotStatus = bergamotStatus;
    });
  }

  /// Mulai unduhan model ML Kit di background (v0.8.0): service-nya
  /// hidup selama aplikasi hidup — keluar dari Pengaturan TIDAK
  /// membatalkan unduhan, dan tombol tidak pernah stuck. Tanpa
  /// timeout 5 menit (model ~30 MB/bahasa bisa berjam-jam di VPN
  /// 2–15 KB/s); progres = langkah + waktu berlalu.
  void _startModelDownload() {
    deps.modelDownloadService.startDownload();
  }

  void _cancelModelDownload() {
    deps.modelDownloadService.cancelDownload();
  }

  /// Import file model manual Bergamot yang dipilih pengguna.
  Future<void> _importBergamotModels() async {
    setState(() => _importingModels = true);
    try {
      // v0.9.0: `pickFiles` (jamak) di file_picker 13.5.0 SUDAH
      // mengizinkan pilih banyak file sekaligus di Android
      // (android_file_picker memanggil picker dengan
      // EXTRA_ALLOW_MULTIPLE=true) — tidak ada parameter
      // `allowMultiple` di API Dart-nya. Yang kurang hanya
      // penjelasannya di UI (lihat label tombol + teks bantuan di
      // bawah): Fiz mengira harus import satu per satu.
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['gz', 'bin', 'spm'],
      );
      final paths = picked.map((f) => f.path).whereType<String>().toList();
      if (paths.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Tidak ada file yang bisa dibaca.'),
            ),
          );
        }
        return;
      }
      final result = await deps.bergamotTranslator.importFiles(paths);
      final status = await deps.bergamotTranslator.status();
      if (!mounted) return;
      setState(() => _bergamotStatus = status);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.imported.isEmpty
                ? 'Tidak ada file model yang dikenali.'
                    '${result.skipped.isNotEmpty ? ' Dilewati: ${result.skipped.join(', ')}.' : ''}'
                : 'Diimport: ${result.imported.join(', ')}.'
                    '${result.skipped.isNotEmpty ? ' Dilewati: ${result.skipped.join(', ')}.' : ''}',
          ),
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal import model: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _importingModels = false);
    }
  }

  /// Uji terjemahan Bergamot dengan satu kalimat contoh.
  Future<void> _testBergamot() async {
    setState(() => _bergamotTestResult = 'Menerjemahkan…');
    final out = await deps.bergamotTranslator.translateOne(
      'こんにちは、元気ですか？',
    );
    if (!mounted) return;
    setState(() {
      _bergamotTestResult = out == null
          ? 'Model Bergamot belum lengkap — import dulu ke-9 file.'
          : 'こんにちは、元気ですか？\n→ $out';
    });
  }

  Future<void> _deleteBergamotModels() async {
    try {
      final dir = deps.bergamotTranslator.baseDir;
      if (await dir.exists()) await dir.delete(recursive: true);
      final status = await deps.bergamotTranslator.status();
      if (!mounted) return;
      setState(() {
        _bergamotStatus = status;
        _bergamotTestResult = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Model manual Bergamot dihapus')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal menghapus model: $e')),
        );
      }
    }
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
            const SizedBox(height: 16),
            // v0.9.3 (item 4): pemilih mode subtitle — sebelumnya mode
            // 'mati' tidak bisa dikembalikan dari mana pun, karena
            // kontrol subtitle di pemutar hilang saat mode 'mati' dan
            // Pengaturan tidak punya pemilihnya.
            Text(
              'Mode subtitle: ${_subtitleMode == 'mati' ? 'Mati' : _subtitleMode == 'indonesia' ? 'Indonesia' : 'Asli'}',
              style: bodyStyle(size: 14),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final m in const [
                  ('mati', 'Mati'),
                  ('asli', 'Asli'),
                  ('indonesia', 'Indonesia'),
                ])
                  GestureDetector(
                    onTap: () async {
                      setState(() => _subtitleMode = m.$1);
                      await deps.store.setSubtitleMode(m.$1);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: _subtitleMode == m.$1
                            ? WebColors.accent
                            : WebColors.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _subtitleMode == m.$1
                              ? WebColors.accent
                              : WebColors.border,
                        ),
                      ),
                      child: Text(
                        m.$2,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _subtitleMode == m.$1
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
              'Mati = tidak ada subtitle di pemutar. Asli = bahasa asli '
              'file subtitle. Indonesia = hasil terjemahan.',
              style: TextStyle(color: WebColors.dim, fontSize: 12),
            ),
            const SizedBox(height: 32),
            // v0.9.3 (item 11): pilihan tema — tersimpan di store dan
            // disambungkan ke MaterialApp (themeMode) tahap integrasi,
            // jadi berlaku langsung tanpa restart.
            sectionTitle('Tema'),
            Text(
              'Tema tampilan: ${_themeMode == 'dark' ? 'Gelap' : _themeMode == 'light' ? 'Terang' : 'Sistem'}',
              style: bodyStyle(size: 14),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final m in const [
                  ('system', 'Sistem'),
                  ('light', 'Terang'),
                  ('dark', 'Gelap'),
                ])
                  GestureDetector(
                    onTap: () async {
                      setState(() => _themeMode = m.$1);
                      await deps.store.setThemeMode(m.$1);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: _themeMode == m.$1
                            ? WebColors.accent
                            : WebColors.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _themeMode == m.$1
                              ? WebColors.accent
                              : WebColors.border,
                        ),
                      ),
                      child: Text(
                        m.$2,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _themeMode == m.$1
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
              'Sistem = mengikuti tema HP. Pilihan tersimpan dan '
              'langsung berlaku.',
              style: TextStyle(color: WebColors.dim, fontSize: 12),
            ),
            const SizedBox(height: 32),
            // v0.9.3 (item 20): Streaming quality — saklar PERILAKU
            // pemutar (buffering/pengambilan), BUKAN kualitas file:
            // URL stream sama di kedua pilihan (terverifikasi web).
            sectionTitle('Pemutar'),
            Text(
              'Streaming quality: ${_streamingQuality == 'quality' ? 'Quality first' : 'Smooth first'}',
              style: bodyStyle(size: 14),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final m in const [
                  ('quality', 'Quality first'),
                  ('smooth', 'Smooth first'),
                ])
                  GestureDetector(
                    onTap: () async {
                      setState(() => _streamingQuality = m.$1);
                      await deps.store.setStreamingQuality(m.$1);
                      // v0.9.3 (item 20 — tahap integrasi): salurkan
                      // ke service — kalau lagu sedang jalan, sumber
                      // di-reload dengan posisi dipertahankan (lihat
                      // PlayerService.setStreamingQuality).
                      unawaited(deps.player.setStreamingQuality(m.$1));
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: _streamingQuality == m.$1
                            ? WebColors.accent
                            : WebColors.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _streamingQuality == m.$1
                              ? WebColors.accent
                              : WebColors.border,
                        ),
                      ),
                      child: Text(
                        m.$2,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _streamingQuality == m.$1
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
              'Bukan kualitas file — stream yang diputar tetap file '
              'asli yang sama di kedua pilihan. Yang berubah adalah '
              'perilaku buffering pemutar. Sama seperti web asmr.one '
              '(bawaan: Smooth first).',
              style: TextStyle(color: WebColors.dim, fontSize: 12),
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
            // --- Terjemahan offline (ML Kit, plugin native sendiri) ---
            // v0.8.0: status unduhan berasal dari ModelDownloadService
            // (ChangeNotifier, hidup selama aplikasi hidup) — keluar
            // dari Pengaturan tidak membatalkan unduhan dan tombol
            // tidak pernah stuck.
            ListenableBuilder(
              listenable: deps.modelDownloadService,
              builder: (context, _) {
                final svc = deps.modelDownloadService;
                final running = svc.isRunning;
                final elapsed = formatDuration(svc.elapsed);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_offlineStatus, style: bodyStyle(size: 13)),
                    const SizedBox(height: 4),
                    Text(
                      _pluginAlive == null
                          ? 'Memeriksa plugin penerjemah…'
                          : _pluginAlive!
                              ? 'Plugin penerjemah: aktif.'
                              : 'Plugin penerjemah: TIDAK TERDAFTAR di build '
                                  'ini — unduhan tidak bisa jalan. Ini bug '
                                  'build, bukan jaringan/VPN. Perbarui '
                                  'aplikasi.',
                      style: TextStyle(
                        fontSize: 12,
                        color: _pluginAlive == false
                            ? Colors.red
                            : WebColors.dim,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      svc.step,
                      style: bodyStyle(size: 13),
                    ),
                    if (running && svc.startedAt != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Waktu berlalu: $elapsed — biarkan berjalan, '
                        'boleh keluar dari Pengaturan.',
                        style: const TextStyle(
                          color: WebColors.dim,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (svc.lastRawError != null &&
                        svc.phase == ModelDownloadPhase.error) ...[
                      const SizedBox(height: 4),
                      SelectableText(
                        'Detail error: ${svc.lastRawError}',
                        style: const TextStyle(
                          color: WebColors.dim,
                          fontSize: 11,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        pinkButton(
                          running
                              ? 'Mengunduh…'
                              : 'Unduh model di latar belakang',
                          running ? null : _startModelDownload,
                        ),
                        if (running) ...[
                          const SizedBox(width: 8),
                          surfaceButton('Batalkan', _cancelModelDownload),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Model Jepang + Cina + Indonesia (~30 MB per bahasa) '
                      'diunduh sekali dari Google lewat Play Services. '
                      'Di koneksi lambat (VPN 2–15 KB/s) bisa '
                      'berjam-jam — unduhan ini tanpa batas waktu, '
                      'jalan di background, dan dilanjutkan otomatis '
                      'kalau aplikasi ditutup lalu dibuka lagi. Model '
                      'Cina bersifat tambahan: kalau gagal, model '
                      'Jepang + Indonesia tetap dipakai dan hanya '
                      'judul Cina yang tidak diterjemahkan offline. '
                      'ML Kit tidak memberi progres persen/MB, jadi '
                      'yang tampil adalah langkah + waktu berlalu.',
                      style: TextStyle(color: WebColors.dim, fontSize: 12),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            // --- Model manual (Bergamot / Firefox Translations) ---
            const Text(
              'Model manual (Bergamot)',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            const Text(
              'Model ML Kit TIDAK bisa diunduh manual (Google tidak '
              'mempublikasikan file-nya). Alternatifnya: model Mozilla '
              'Firefox Translations (Jepang/Cina→Inggris→Indonesia) yang '
              'file-nya bebas diunduh, lalu diimport ke aplikasi. '
              'Unduh ke-9 file .gz di bawah (total ~90 MB), boleh '
              'diunduh di laptop lalu dipindah ke HP lewat kabel, '
              'kemudian pilih file-nya di sini (boleh pilih semua '
              'sekaligus).',
              style: TextStyle(color: WebColors.dim, fontSize: 12),
            ),
            const SizedBox(height: 8),
            for (final entry in BergamotTranslator.downloadUrls.entries) ...[
              Text(
                switch (entry.key) {
                  BergamotTranslator.jaEnKey => 'Jepang → Inggris:',
                  BergamotTranslator.zhEnKey => 'Cina → Inggris:',
                  _ => 'Inggris → Indonesia:',
                },
                style: bodyStyle(size: 13),
              ),
              for (final url in entry.value.values)
                SelectableText(
                  url,
                  style: const TextStyle(
                    color: WebColors.accent,
                    fontSize: 11,
                  ),
                ),
              const SizedBox(height: 4),
            ],
            const SizedBox(height: 4),
            Text(
              _bergamotStatus == null
                  ? 'Memeriksa model manual…'
                  : 'Model manual — Jepang→Inggris: '
                      '${_bergamotStatus![BergamotTranslator.jaEnKey]}; '
                      'Cina→Inggris: '
                      '${_bergamotStatus![BergamotTranslator.zhEnKey]}; '
                      'Inggris→Indonesia: '
                      '${_bergamotStatus![BergamotTranslator.enIdKey]}.',
              style: bodyStyle(size: 13),
            ),
            if (_bergamotTestResult != null) ...[
              const SizedBox(height: 4),
              Text(
                _bergamotTestResult!,
                style: bodyStyle(size: 13),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                pinkButton(
                  _importingModels
                      ? 'Mengimport…'
                      : 'Pilih 9 file model (.gz) sekaligus',
                  _importingModels ? null : _importBergamotModels,
                ),
                const SizedBox(width: 8),
                surfaceButton('Uji terjemahan', _testBergamot),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Di pemilih file Android, tekan lama satu file lalu '
              'centang file lainnya — semua 9 file bisa dipilih dalam '
              'sekali buka.',
              style: TextStyle(color: WebColors.dim, fontSize: 12),
            ),
            const SizedBox(height: 8),
            surfaceButton(
              'Hapus model manual',
              _deleteBergamotModels,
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
                        'Judul track Jepang/Cina diterjemahkan ke '
                        'Indonesia (mesin yang sama dengan subtitle) '
                        'dan di-cache. Judul asli tetap tampil di '
                        'bawahnya.',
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
            // v0.9.3 (item 21): tag blacklist — disimpan sebagai ID tag
            // (deps.store.blockedTagIds); filter katalognya diterapkan
            // di sisi klien oleh tahap lain.
            sectionTitle('Tag blacklist'),
            const Text(
              'Karya dengan tag yang diblokir disaring dari katalog. '
              'Ketik nama tag atau ID-nya (angka, mis. BL = 37), atau '
              'ketuk tag dari karya favorit / katalog tersimpan di bawah.',
              style: TextStyle(color: WebColors.dim, fontSize: 13),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _tagController,
                    style: bodyStyle(size: 14),
                    decoration: const InputDecoration(
                      hintText: 'Nama tag atau ID (mis. 37)…',
                    ),
                    onSubmitted: (_) => _addBlockedTagFromInput(),
                  ),
                ),
                const SizedBox(width: 8),
                pinkButton('Tambah', _addBlockedTagFromInput),
              ],
            ),
            if (_knownTags.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Tag dari karya favorit / tersimpan:',
                style: bodyStyle(size: 13, color: WebColors.dim),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in _knownTags.entries.toList()
                    ..sort((a, b) => a.value.compareTo(b.value)))
                    GestureDetector(
                      onTap: () async {
                        if (deps.store.isTagBlocked(e.key)) {
                          await deps.store.removeBlockedTagId(e.key);
                        } else {
                          await deps.store.addBlockedTagId(e.key);
                        }
                        if (mounted) setState(() {});
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: deps.store.isTagBlocked(e.key)
                              ? WebColors.accent
                              : WebColors.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: deps.store.isTagBlocked(e.key)
                                ? WebColors.accent
                                : WebColors.border,
                          ),
                        ),
                        child: Text(
                          e.value,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: deps.store.isTagBlocked(e.key)
                                ? Colors.white
                                : WebColors.dim,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (deps.store.blockedTagIds.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Diblokir (${deps.store.blockedTagIds.length}):',
                style: bodyStyle(size: 13, color: WebColors.dim),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final id in deps.store.blockedTagIds.toList()
                    ..sort())
                    Chip(
                      label: Text(
                        _knownTags[id] ?? 'ID $id',
                        style: bodyStyle(size: 13),
                      ),
                      deleteIcon: const Icon(Icons.close, size: 16),
                      onDeleted: () async {
                        await deps.store.removeBlockedTagId(id);
                        if (mounted) setState(() {});
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 32),
            // v0.9.3 (item 18 + 23): folder unduhan + cache audio.
            sectionTitle('Unduhan & cache audio'),
            Text(
              'Folder unduhan:',
              style: bodyStyle(size: 14, weight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            SelectableText(
              _downloadFolderPath ?? 'Memuat…',
              style: bodyStyle(size: 13, color: WebColors.dim),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                pinkButton('Buka folder unduhan', _openDownloadFolder),
                const SizedBox(width: 8),
                surfaceButton(
                  'Salin path',
                  _downloadFolderPath == null
                      ? null
                      : () => Clipboard.setData(
                            ClipboardData(text: _downloadFolderPath!),
                          ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Folder milik aplikasi — terlihat dari file manager, '
              'tapi bukan folder Download publik. File .nomedia sudah '
              'ditulis di dalamnya supaya music player lain melewatinya.',
              style: TextStyle(color: WebColors.dim, fontSize: 12),
            ),
            const SizedBox(height: 16),
            // v0.9.4 (Bug E): status + tombol izin file.
            Text(
              'Izin file: ${_filePermissionGranted == null
                  ? 'memeriksa…'
                  : _filePermissionGranted == true
                      ? 'diberikan'
                      : 'belum diberikan'}',
              style: bodyStyle(size: 14),
            ),
            const SizedBox(height: 4),
            const Text(
              'Izin baca file dipakai fitur file lokal (buka folder '
              'unduhan, import model). Kalau belum diberikan, file '
              'manager bisa gagal membuka folder.',
              style: TextStyle(color: WebColors.dim, fontSize: 12),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                pinkButton('Minta izin file', _requestFilePermission),
                const SizedBox(width: 8),
                surfaceButton(
                  'Buka pengaturan aplikasi',
                  () => FileAccess.openAppSettings(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Cache audio: ${_audioCacheSize == null ? 'memuat…' : formatSize(_audioCacheSize!)}',
              style: bodyStyle(size: 14),
            ),
            const SizedBox(height: 4),
            const Text(
              'Lagu yang sudah diputar tersimpan di cache supaya tidak '
              'load ulang; unduhan mengambil dari cache tanpa unduh '
              'ulang. Menghapus cache TIDAK menghapus lagu dari karya '
              'favorit dan yang sudah di-download.',
              style: TextStyle(color: WebColors.dim, fontSize: 12),
            ),
            const SizedBox(height: 8),
            surfaceButton(
              _clearingAudioCache ? 'Menghapus…' : 'Hapus cache audio',
              _clearingAudioCache ? null : _clearAudioCache,
            ),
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
