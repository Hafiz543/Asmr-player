import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/work.dart';

/// Client API asmr.one (Kikoeru).
///
/// - Base API bisa diganti di Pengaturan; default api.asmr-200.com,
///   fallback api.asmr.one / api.asmr-100.com / api.asmr-300.com.
/// - Login guest: POST /api/auth/me {name: guest, password: guest}
///   -> JWT. Token baru diambil tiap awal aplikasi, diperbarui saat 401,
///   TIDAK pernah di-hardcode.
/// - Header wajib: Accept-Language zh-CN (blokir region Juli 2026
///   mengecek header ini), Origin/Referer https://asmr.one.
/// - Guest dibatasi kecepatannya; itu normal, bukan bug aplikasi.
/// - Offline-first (v0.3.0): timeout API pendek (connect 8 dtk, receive
///   20 dtk), login guest maksimal 2 host saat startup, dan katalog
///   (/api/works, /api/search) TIDAK menunggu login — endpoint itu
///   mengembalikan JSON tanpa token (terverifikasi live). Login hanya
///   dipakai saat 401 atau untuk detail/track/media yang butuh token.
/// - Tanpa VPN (v0.6.0): `_withFallback` mencoba KE-4 host berurutan
///   kalau gagalnya connection error / timeout / 403 — sebelumnya
///   hanya host pertama yang dicoba lalu langsung menyerah. Host yang
///   berhasil diingat lewat [onWorkingHost] supaya startup berikutnya
///   langsung mulai dari situ. Kalau semua host diblokir dari IP
///   Indonesia, satu-satunya jalan adalah proxy sendiri: [proxyUrl]
///   (Cloudflare Worker di `proxy/` repo ini, dideploy user sendiri).
///   Proxy MENERUSKAN token Authorization (guest JWT) — karena itu
///   JANGAN pernah pakai relay publik acak; hanya Worker milik sendiri.
class AsmrApi {
  AsmrApi({String? baseUrl, String? proxyUrl, Dio? dio, this.onWorkingHost})
      : _isProxy = _normalizeProxyUrl(proxyUrl) != null,
        _baseUrl = _normalizeProxyUrl(proxyUrl) ??
            (baseUrl ?? defaultHosts.first).replaceAll(RegExp(r'/$'), ''),
        _dio = dio ??
            Dio(BaseOptions(
              // Pendek supaya startup tidak nyangkut: login/katalog yang
              // gagal harus gagal cepat (8 dtk), bukan 20-60 dtk per host.
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 20),
              headers: {
                'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
                'User-Agent':
                    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
                        '(KHTML, like Gecko) Chrome/126.0 Mobile Safari/537.36',
                'Origin': 'https://asmr.one',
                'Referer': 'https://asmr.one/',
                'Accept': 'application/json, text/plain, */*',
              },
            ));

  /// Dipanggil (sekali per request sukses) dengan host yang berhasil
  /// dipakai, supaya AppStore bisa mengingatnya untuk startup berikut.
  final void Function(String host)? onWorkingHost;

  static const List<String> defaultHosts = [
    'https://api.asmr-200.com',
    'https://api.asmr.one',
    'https://api.asmr-100.com',
    'https://api.asmr-300.com',
  ];

  static const String webBase = 'https://asmr.one';

  String _baseUrl;
  final Dio _dio;
  String? _token;

  /// true kalau semua panggilan lewat proxy sendiri (bukan api.asmr-*).
  /// Dalam mode proxy TIDAK ada fallback antar host — Worker-nya
  /// sendiri yang mencoba host upstream berurutan.
  bool _isProxy;

  String get baseUrl => _baseUrl;
  String? get token => _token;
  bool get hasToken => _token != null && _token!.isNotEmpty;

  /// true kalau semua panggilan API lewat proxy sendiri.
  bool get usingProxy => _isProxy;

  /// URL proxy yang dipakai, atau null kalau tidak pakai proxy.
  String? get proxyUrl => _isProxy ? _baseUrl : null;

  void setBaseUrl(String url) {
    _baseUrl = url.replaceAll(RegExp(r'/$'), '');
    _isProxy = false;
    _token = null;
  }

  /// Validasi + normalisasi URL proxy. Mengembalikan URL bersih
  /// (tanpa trailing slash) kalau valid, null kalau tidak.
  /// Aturan: harus https, punya host, tanpa userinfo, tanpa query /
  /// fragment, dan path-nya harus root ('/' saja) — Worker di
  /// `proxy/` repo ini melayani dari root, dan path lain akan membuat
  /// semua panggilan `/api/...` salah alamat.
  static String? validateProxyUrl(String input) =>
      _normalizeProxyUrl(input);

  static String? _normalizeProxyUrl(String? input) {
    if (input == null) return null;
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    if (uri.scheme != 'https') return null;
    if (uri.host.isEmpty) return null;
    if (uri.userInfo.isNotEmpty) return null;
    if (uri.hasQuery || uri.hasFragment) return null;
    if (uri.path.isNotEmpty && uri.path != '/') return null;
    return 'https://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
  }

  /// Aktifkan proxy sendiri. [url] harus lolos [validateProxyUrl];
  /// kalau tidak, lempar [ArgumentError]. Mengganti host membuat
  /// token lama tidak berlaku, jadi token dihapus.
  void setProxyUrl(String url) {
    final normalized = validateProxyUrl(url);
    if (normalized == null) {
      throw ArgumentError(
        'URL proxy tidak valid. Harus https://... tanpa path/query, '
        'contoh: https://suara-asmr-xxx.username.workers.dev',
      );
    }
    _baseUrl = normalized;
    _isProxy = true;
    _token = null;
  }

  /// Matikan proxy, kembali ke host api.asmr-* pertama.
  void clearProxy() {
    _baseUrl = defaultHosts.first;
    _isProxy = false;
    _token = null;
  }

  /// Urutan host yang dicoba per request: host saat ini dulu, lalu
  /// host default lain. Mode proxy: hanya proxy itu sendiri.
  List<String> get _candidateHosts => _isProxy
      ? [_baseUrl]
      : [_baseUrl, ...defaultHosts.where((h) => h != _baseUrl)];

  void _notifyWorkingHost(String host) => onWorkingHost?.call(host);

  /// Error yang layak dicoba ke host lain: tidak bisa konek, timeout,
  /// atau server menolak (403/429/5xx — bisa jadi blokir per-host).
  /// 404 / 400 / 401 bukan alasan pindah host (401 ditangani terpisah
  /// dengan login ulang).
  static bool _isRetryable(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return true;
      case DioExceptionType.badResponse:
        final code = e.response?.statusCode;
        return code == 403 || code == 429 || (code != null && code >= 500);
      default:
        return false;
    }
  }

  void setToken(String token) => _token = token;

  void clearToken() => _token = null;

  /// Cek token sesi akun (ditempel user dari localStorage asmr.one).
  /// Mengembalikan nama akun kalau server memberikannya, '' kalau token
  /// aktif tapi nama tidak diketahui, null kalau token tidak aktif.
  /// Tidak pernah throw.
  Future<String?> fetchAccountName() async {
    if (!hasToken) return null;
    try {
      final res = await _dio.get(
        '$_baseUrl/api/auth/me',
        options: Options(headers: _authHeaders),
      );
      final data = _asMap(res.data);
      for (final key in ['name', 'username', 'userName']) {
        final v = data[key];
        if (v is String && v.isNotEmpty) return v;
      }
      final user = data['user'];
      if (user is Map<String, dynamic>) {
        final v = user['name'];
        if (v is String && v.isNotEmpty) return v;
      }
      return '';
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        // Endpoint GET tidak ada; token tetap dites lewat /api/works.
        try {
          await _dio.get(
            '$_baseUrl/api/works',
            queryParameters: {'page': 1, 'pageSize': 1},
            options: Options(headers: _authHeaders),
          );
          return '';
        } catch (_) {
          return null;
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Map<String, String> get _authHeaders =>
      hasToken ? {'Authorization': 'Bearer $_token'} : {};

  /// Bangun URL lengkap tanpa memanggil jaringan (dipakai unit test).
  String url(String path) => '$_baseUrl$path';

  String streamUrl(String hash) =>
      '$_baseUrl/api/media/stream/$hash?token=${Uri.encodeComponent(_token ?? '')}';

  String downloadUrl(String hash) =>
      '$_baseUrl/api/media/download/$hash?token=${Uri.encodeComponent(_token ?? '')}';

  String coverUrl(String hashOrId) => '$_baseUrl/api/cover/$hashOrId';

  /// Jalankan [run], dengan fallback antar host (v0.6.0).
  ///
  /// - Coba host saat ini dulu, lalu host default lain berurutan kalau
  ///   gagalnya error yang layak dicoba ulang ([_isRetryable]:
  ///   connection error / timeout / 403 / 429 / 5xx). Batas waktu
  ///   per host: connect 8 dtk, receive 20 dtk — host yang tidak
  ///   terjangkau (tanpa VPN) biasanya gagal cepat di connect.
  /// - Host yang berhasil dipakai dipertahankan sebagai [_baseUrl] dan
  ///   dilaporkan lewat [onWorkingHost] supaya startup berikutnya
  ///   langsung mulai dari situ.
  /// - 401 -> login guest ulang sekali lalu coba lagi di host yang
  ///   sama (bukan pindah host: 401 soal token, bukan soal host).
  /// - Mode proxy: hanya ada satu kandidat (proxy itu sendiri);
  ///   fallback upstream ditangani Worker, bukan di sini.
  Future<T> _withFallback<T>(Future<T> Function() run) async {
    final hosts = _candidateHosts;
    DioException? lastError;
    for (var i = 0; i < hosts.length; i++) {
      final host = hosts[i];
      _baseUrl = host;
      try {
        final result = await run();
        _notifyWorkingHost(_baseUrl);
        return result;
      } on DioException catch (e) {
        lastError = e;
        if (e.response?.statusCode == 401) {
          // Satu kali login ulang, lalu coba lagi di host yang sama.
          _token = null;
          try {
            await loginGuest(maxHosts: 2);
          } catch (_) {}
          try {
            final result = await run();
            _notifyWorkingHost(_baseUrl);
            return result;
          } on DioException catch (e2) {
            lastError = e2;
          }
        }
        if (i == hosts.length - 1 || !_isRetryable(lastError)) {
          _baseUrl = hosts.first;
          throw lastError;
        }
        // Lanjut ke host berikutnya.
      }
    }
    _baseUrl = hosts.first;
    throw lastError ??
        DioException(requestOptions: RequestOptions(path: ''));
  }

  /// Login guest. Mengembalikan JWT.
  ///
  /// [maxHosts] dibatasi 2 secara default: startup yang nyangkut di v0.2.0
  /// adalah 4 host x 20 dtk. Setiap host timeout 8 dtk (lihat Dio di atas),
  /// jadi login startup paling lama ~16 dtk — dan itu pun tidak pernah
  /// memblokir UI (lihat [loginGuestBackground]).
  Future<String> loginGuest({int maxHosts = 2}) async {
    DioException? lastError;
    // Coba host yang sedang dipakai dulu, lalu fallback ke host lain.
    final hosts =
        [_baseUrl, ...defaultHosts.where((h) => h != _baseUrl)].take(maxHosts);
    for (final host in hosts) {
      try {
        final res = await _dio.post(
          '$host/api/auth/me',
          data: {'name': 'guest', 'password': 'guest'},
          options: Options(headers: _authHeaders),
        );
        final data = res.data;
        final token = _tokenFrom(data);
        if (token != null && token.isNotEmpty) {
          _baseUrl = host;
          _token = token;
          return token;
        }
      } on DioException catch (e) {
        lastError = e;
        continue;
      }
    }
    throw lastError ?? DioException(requestOptions: RequestOptions(path: '/api/auth/me'));
  }

  /// Login guest untuk startup: tidak pernah throw, tidak pernah memblokir
  /// UI. Gagal (tanpa internet / VPN mati / timeout) -> null, dan Beranda
  /// menampilkan kartu error + tombol "Coba lagi". Tidak ada retry otomatis.
  Future<String?> loginGuestBackground() async {
    try {
      return await loginGuest(maxHosts: 2);
    } catch (_) {
      return null;
    }
  }

  static String? _tokenFrom(dynamic data) {
    if (data is String) return data;
    if (data is Map<String, dynamic>) {
      for (final key in ['token', 'jwt', 'access_token']) {
        final v = data[key];
        if (v is String && v.isNotEmpty) return v;
      }
      final nested = data['data'];
      if (nested is Map<String, dynamic>) return _tokenFrom(nested);
    }
    return null;
  }

  Future<void> ensureLoggedIn() async {
    if (!hasToken) await loginGuest();
  }

  Future<WorksPage> getWorks({
    int page = 1,
    int pageSize = 20,
    String order = 'create_date',
    String sort = 'desc',
    bool onlySubtitle = false,
  }) async {
    // TIDAK menunggu login: /api/works mengembalikan JSON tanpa token
    // (terverifikasi live). Kalau server mengembalikan 401, _withFallback
    // akan login sekali lalu mengulang — tapi katalog tidak pernah
    // tertahan oleh login di awal.
    return _withFallback(() async {
      final res = await _dio.get(
        '$_baseUrl/api/works',
        queryParameters: {
          'order': order,
          'sort': sort,
          'page': page,
          'pageSize': pageSize,
          'subtitle': onlySubtitle ? 1 : 0,
        },
        options: Options(headers: _authHeaders),
      );
      return WorksPage.fromJson(_asMap(res.data));
    });
  }

  Future<WorksPage> search(
    String keyword, {
    int page = 1,
    int pageSize = 20,
    String order = 'dl_count',
    bool onlySubtitle = false,
    bool includeTranslationWorks = true,
  }) async {
    // Awalan $tag: / $va: / $circle: TIDAK boleh dikirim apa adanya ke
    // /api/search/<keyword>: TERVERIFIKASI LIVE 2026-12-07, pencarian
    // `$tag:被寝取` dan `$tag:被寝取/NTR` mengembalikan totalCount 0,
    // padahal karyanya ada (RJ01707990, tag id 48). Nama tag yang
    // ditampilkan ("被寝取/NTR") adalah nama lama (deprecated) — server
    // tidak mencocokkannya. Jalur yang benar ada di bawah.
    final q = keyword.trim();
    if (q.startsWith(r'$tag:')) {
      return searchByRefName(
        kind: 'tag',
        name: q.substring(5).trim(),
        page: page,
        pageSize: pageSize,
        onlySubtitle: onlySubtitle,
      );
    }
    if (q.startsWith(r'$va:')) {
      return searchByRefName(
        kind: 'va',
        name: q.substring(4).trim(),
        page: page,
        pageSize: pageSize,
        onlySubtitle: onlySubtitle,
      );
    }
    if (q.startsWith(r'$circle:')) {
      return searchByRefName(
        kind: 'circle',
        name: q.substring(8).trim(),
        page: page,
        pageSize: pageSize,
        onlySubtitle: onlySubtitle,
      );
    }
    // Sama seperti getWorks: pencarian tidak menunggu login.
    return _withFallback(() async {
      final res = await _dio.get(
        '$_baseUrl/api/search/${Uri.encodeComponent(q)}',
        queryParameters: {
          'order': order,
          'sort': 'desc',
          'page': page,
          'pageSize': pageSize,
          'subtitle': onlySubtitle ? 1 : 0,
          'includeTranslationWorks': includeTranslationWorks,
        },
        options: Options(headers: _authHeaders),
      );
      return WorksPage.fromJson(_asMap(res.data));
    });
  }

  /// Karya berdasarkan ID tag / VA / circle — endpoint RESMI Kikoeru,
  /// TERVERIFIKASI LIVE 2026-12-07: `/api/tags/48/works` mengembalikan
  /// RJ01707990 (total 2634 karya untuk tag itu), `/api/vas/<uuid>/works`
  /// dan `/api/circles/1006034/works` juga mengembalikan karya.
  /// Inilah yang dipakai saat pengguna mengetuk pill tag/VA/circle.
  Future<WorksPage> worksByTag(
    int tagId, {
    int page = 1,
    int pageSize = 20,
    String order = 'dl_count',
    bool onlySubtitle = false,
  }) =>
      _worksByRef('tags', '$tagId',
          page: page,
          pageSize: pageSize,
          order: order,
          onlySubtitle: onlySubtitle);

  Future<WorksPage> worksByVa(
    String vaId, {
    int page = 1,
    int pageSize = 20,
    String order = 'dl_count',
    bool onlySubtitle = false,
  }) =>
      _worksByRef('vas', vaId,
          page: page,
          pageSize: pageSize,
          order: order,
          onlySubtitle: onlySubtitle);

  Future<WorksPage> worksByCircle(
    int circleId, {
    int page = 1,
    int pageSize = 20,
    String order = 'dl_count',
    bool onlySubtitle = false,
  }) =>
      _worksByRef('circles', '$circleId',
          page: page,
          pageSize: pageSize,
          order: order,
          onlySubtitle: onlySubtitle);

  Future<WorksPage> _worksByRef(
    String segment,
    String id, {
    required int page,
    required int pageSize,
    required String order,
    required bool onlySubtitle,
  }) async {
    return _withFallback(() async {
      final res = await _dio.get(
        '$_baseUrl/api/$segment/${Uri.encodeComponent(id)}/works',
        queryParameters: {
          'order': order,
          'sort': 'desc',
          'page': page,
          'pageSize': pageSize,
          'subtitle': onlySubtitle ? 1 : 0,
        },
        options: Options(headers: _authHeaders),
      );
      return WorksPage.fromJson(_asMap(res.data));
    });
  }

  /// Cari karya berdasarkan NAMA tag / VA / circle (dari ketikan user,
  /// mis. dialog "Cari tag" atau `$tag:被寝取`).
  ///
  /// Strategi (terverifikasi live): pencarian kata kunci biasa
  /// `/api/search/<nama>` MEMANG mengembalikan karya yang relevan
  /// (mis. "被寝取" -> RJ01707990), hanya awalan `$tag:` yang gagal.
  /// Jadi: cari dengan nama polos, lalu saring di sisi klien ke karya
  /// yang tag/VA/circle-nya benar-benar cocok dengan nama itu
  /// (cocok sebagian, tidak case-sensitive). Kalau hasil saringan
  /// kosong, kembalikan hasil pencarian polos apa adanya supaya
  /// pengguna tetap melihat sesuatu, bukan "Tidak ada hasil".
  Future<WorksPage> searchByRefName({
    required String kind,
    required String name,
    int page = 1,
    int pageSize = 20,
    bool onlySubtitle = false,
  }) async {
    final needle = name.trim().toLowerCase();
    if (needle.isEmpty) return const WorksPage(works: [], totalCount: 0);
    final plain = await search(
      name.trim(),
      page: page,
      pageSize: pageSize,
      onlySubtitle: onlySubtitle,
    );
    bool matches(Work w) {
      switch (kind) {
        case 'tag':
          return w.tags.any((t) => t.name.toLowerCase().contains(needle));
        case 'va':
          return w.vas.any((v) => v.name.toLowerCase().contains(needle));
        case 'circle':
          return (w.circle?.name.toLowerCase().contains(needle)) ?? false;
        default:
          return true;
      }
    }

    final filtered = plain.works.where(matches).toList();
    if (filtered.isEmpty) return plain;
    return WorksPage(works: filtered, totalCount: filtered.length);
  }

  /// Daftar semua tag (GET /api/tags, butuh token guest).
  ///
  /// TERVERIFIKASI LIVE 2026-12-07 (DRAFT v0.9.3 item 7): mengembalikan
  /// `id`, `name`, `i18n {en-us, ja-jp, zh-cn}`, dan `count` per tag.
  /// Dipakai halaman Tags (item 7) dan penyelesaian nama tag -> ID
  /// (item 6: dialog "+" / drawer tidak boleh lagi memakai pencarian
  /// nama `$tag:xxx` yang mengembalikan 0 hasil).
  Future<List<TagRef>> getTags() async {
    await ensureLoggedIn();
    return _withFallback(() async {
      final res = await _dio.get(
        '$_baseUrl/api/tags',
        options: Options(headers: _authHeaders),
      );
      return _parseRefList(res.data, TagRef.fromJson);
    });
  }

  /// Daftar semua VA (GET /api/vas, butuh token guest).
  ///
  /// TERVERIFIKASI LIVE 2026-12-07 (DRAFT v0.9.3 item 8): tiap VA
  /// hanya punya `id`, `name`, `count`, dan `i18n` KOSONG — tidak ada
  /// romaji dari server. ID VA berupa UUID string.
  Future<List<NamedRef>> getVas() async {
    await ensureLoggedIn();
    return _withFallback(() async {
      final res = await _dio.get(
        '$_baseUrl/api/vas',
        options: Options(headers: _authHeaders),
      );
      return _parseRefList(res.data, NamedRef.fromJson);
    });
  }

  /// Daftar semua circle (GET /api/circles, butuh token guest).
  ///
  /// Endpoint terverifikasi ADA — tanpa token server menjawab
  /// "No authorization token was found" (cek 2026-12-07). Dipakai
  /// dialog Circles dan penyelesaian nama circle -> ID (item 6).
  Future<List<NamedRef>> getCircles() async {
    await ensureLoggedIn();
    return _withFallback(() async {
      final res = await _dio.get(
        '$_baseUrl/api/circles',
        options: Options(headers: _authHeaders),
      );
      return _parseRefList(res.data, NamedRef.fromJson);
    });
  }

  /// Parse respons daftar referensi: biasanya array JSON langsung,
  /// kadang dibungkus map (`tags` / `vas` / `circles` / `data`).
  /// Entri rusak dilewati, bukan crash.
  List<T> _parseRefList<T>(
    dynamic data,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    final list = data is List
        ? data
        : (data is Map<String, dynamic>
            ? (data['tags'] ??
                data['vas'] ??
                data['circles'] ??
                data['data'] ??
                [])
            : []);
    if (list is! List) return <T>[];
    return list
        .whereType<Map<String, dynamic>>()
        .map((e) {
          try {
            return fromJson(e);
          } catch (_) {
            return null;
          }
        })
        .whereType<T>()
        .toList();
  }

  /// Detail work. Coba /api/work/:id dulu, fallback /api/workinfo/:id.
  /// Seperti katalog (v0.3.0): TIDAK menunggu login dulu — request
  /// dicoba tanpa token, dan kalau server menjawab 401, _withFallback
  /// yang login guest lalu mengulang. Jadi detail ikut kena fallback
  /// ke-4 host, bukan tertahan login di host pertama.
  Future<Work> getWork(int id) async {
    return _withFallback(() async {
      try {
        final res = await _dio.get(
          '$_baseUrl/api/work/$id',
          options: Options(headers: _authHeaders),
        );
        return Work.fromJson(_asMap(res.data));
      } on DioException catch (e) {
        if (e.response?.statusCode == 404) {
          final res = await _dio.get(
            '$_baseUrl/api/workinfo/${id.toString().padLeft(8, '0')}',
            options: Options(headers: _authHeaders),
          );
          return Work.fromJson(_asMap(res.data));
        }
        rethrow;
      }
    });
  }

  /// Pohon file/track sebuah work.
  /// Sama seperti getWork: coba tanpa token dulu, 401 ditangani
  /// _withFallback dengan login guest + ulang.
  Future<List<TrackNode>> getTracks(int id) async {
    return _withFallback(() async {
      final res = await _dio.get(
        '$_baseUrl/api/tracks/$id',
        options: Options(headers: _authHeaders),
      );
      final data = res.data;
      final list = data is List
          ? data
          : (data is Map<String, dynamic>
              ? (data['tracks'] ?? data['children'] ?? [])
              : []);
      if (list is! List) return <TrackNode>[];
      return list
          .whereType<Map<String, dynamic>>()
          .map(TrackNode.fromJson)
          .toList();
    });
  }

  /// Cek apakah file audio punya LRC. Mengembalikan hash subtitle atau null.
  Future<String?> checkLrc(String fileHash) async {
    await ensureLoggedIn();
    try {
      final res = await _dio.get(
        '$_baseUrl/api/media/check-lrc/$fileHash',
        queryParameters: {'token': _token},
        options: Options(headers: _authHeaders),
      );
      final data = _asMap(res.data);
      if (data['result'] == true && data['hash'] is String) {
        return data['hash'] as String;
      }
    } on DioException {
      return null;
    }
    return null;
  }

  /// Ambil isi file teks (subtitle) lewat endpoint stream.
  /// [node] bisa pakai mediaStreamUrl kalau ada, kalau tidak bangun dari hash.
  Future<String> fetchText(TrackNode node) async {
    await ensureLoggedIn();
    final url = node.mediaStreamUrl ?? streamUrl(node.hash);
    final res = await _dio.get<String>(
      url,
      options: Options(
        headers: _authHeaders,
        responseType: ResponseType.plain,
      ),
    );
    return res.data ?? '';
  }

  static Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is String) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (_) {}
    }
    return <String, dynamic>{};
  }
}
