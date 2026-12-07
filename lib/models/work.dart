// Model data dari API Kikoeru / asmr.one.
// Nama field mengikuti respons API yang terverifikasi di investigasi
// (DeepWiki kikoeru-express / kikoeru-quasar + contoh api.http publik).
// Tidak ada data palsu: field yang tidak ada di respons dibiarkan null.

class NamedRef {
  const NamedRef({required this.id, required this.name});
  final String id;
  final String name;

  factory NamedRef.fromJson(Map<String, dynamic> json) => NamedRef(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? ''}',
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
}

/// Satu tag dari API (v0.9.3, item 8).
///
/// `GET /api/tags` mengembalikan per tag: `id`, `name` (nama asli,
/// biasanya Cina), `i18n {en-us, ja-jp, zh-cn}`, dan `count` (jumlah
/// karya). Model lama ([NamedRef]) membuang `i18n`-nya, sehingga UI
/// hanya bisa menampilkan nama Cina — [TagRef] menyimpannya.
///
/// extends [NamedRef] supaya semua pemakaian lama (`tag.id`,
/// `tag.name`, `tagPill`, pencocokan nama) tetap jalan; [displayName]
/// adalah API bersih untuk halaman Tags (item 7) dan semua tempat
/// tag ditampilkan: nama Inggris kalau ada, kalau tidak nama asli
/// (beberapa tag `en-us`-nya null, mis. "AI").
class TagRef extends NamedRef {
  const TagRef({
    required super.id,
    required super.name,
    this.nameEn,
    this.nameJa,
    this.nameZh,
    this.count,
  });

  /// Nama Inggris (`i18n.en-us`), null kalau API tidak memberikannya.
  final String? nameEn;

  /// Nama Jepang (`i18n.ja-jp`), null kalau tidak ada.
  final String? nameJa;

  /// Nama Cina (`i18n.zh-cn`), null kalau tidak ada.
  final String? nameZh;

  /// Jumlah karya ber-tag ini (dari `GET /api/tags`), null kalau
  /// API tidak memberikannya (mis. tag di dalam detail work).
  final int? count;

  /// Nama untuk ditampilkan: Inggris kalau ada, kalau tidak nama asli.
  String get displayName {
    final en = nameEn?.trim();
    if (en != null && en.isNotEmpty) return en;
    return name;
  }

  factory TagRef.fromJson(Map<String, dynamic> json) {
    String? localized(dynamic v) {
      if (v is String) {
        final t = v.trim();
        return t.isEmpty ? null : t;
      }
      // Bentuk lain: {en-us: {name: "..."}}.
      if (v is Map<String, dynamic>) {
        final n = v['name'];
        if (n is String) {
          final t = n.trim();
          return t.isEmpty ? null : t;
        }
      }
      return null;
    }

    int? asInt(dynamic v) {
      if (v is int) return v;
      if (v is double) return v.toInt();
      return int.tryParse('$v');
    }

    final i18n = json['i18n'];
    final i18nMap = i18n is Map<String, dynamic> ? i18n : null;
    return TagRef(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      nameEn: localized(i18nMap?['en-us']),
      nameJa: localized(i18nMap?['ja-jp']),
      nameZh: localized(i18nMap?['zh-cn']),
      count: asInt(json['count']),
    );
  }

  @override
  Map<String, dynamic> toJson() {
    final i18n = <String, String>{};
    final en = nameEn;
    if (en != null) i18n['en-us'] = en;
    final ja = nameJa;
    if (ja != null) i18n['ja-jp'] = ja;
    final zh = nameZh;
    if (zh != null) i18n['zh-cn'] = zh;
    return {
      'id': id,
      'name': name,
      if (i18n.isNotEmpty) 'i18n': i18n,
      if (count != null) 'count': count,
    };
  }
}

class Work {
  const Work({
    required this.id,
    required this.title,
    this.circle,
    this.tags = const [],
    this.vas = const [],
    this.release,
    this.price,
    this.dlCount,
    this.rateAverage,
    this.reviewCount,
    this.nsfw = false,
    this.progress,
    this.hasSubtitle = false,
    this.userRating,
  });

  final int id;
  final String title;
  final NamedRef? circle;

  /// Tag karya. Dinyatakan sebagai [NamedRef] supaya konstruksi lama
  /// (`tags: [NamedRef(...)]`) tetap jalan — tapi [Work.fromJson]
  /// mengisinya dengan [TagRef] (subclass [NamedRef]) supaya
  /// [TagRef.displayName] (nama Inggris) tersedia di UI; [tagPill]
  /// memakai `is TagRef` untuk itu.
  final List<NamedRef> tags;
  final List<NamedRef> vas;
  final String? release;
  final int? price;
  final int? dlCount;
  final double? rateAverage;
  final int? reviewCount;
  final bool nsfw;
  final String? progress;

  /// Rating yang diberikan user yang sedang login (dipakai urutan
  /// "My rating descending" ala asmr.one). Null kalau tidak ada.
  final double? userRating;

  /// Karya diketahui punya subtitle (dari filter "Bersubtitle saja" /
  /// field API). Default false — jangan klaim SUB kalau belum tahu.
  final bool hasSubtitle;

  /// ID 8 digit dengan nol di depan, dipakai endpoint workinfo.
  String get idPadded => id.toString().padLeft(8, '0');
  String get rjCode => 'RJ$idPadded';

  /// Serialisasi untuk cache katalog offline (AppStore). Field memakai
  /// nama yang sama dengan fromJson supaya round-trip-nya utuh.
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'circle': circle?.toJson(),
        'tags': tags.map((t) => t.toJson()).toList(),
        'vas': vas.map((v) => v.toJson()).toList(),
        'release': release,
        'price': price,
        'dl_count': dlCount,
        'rate_average_2dp': rateAverage,
        'review_count': reviewCount,
        'nsfw': nsfw,
        'progress': progress,
        'has_subtitle': hasSubtitle,
        'userRating': userRating,
      };

  factory Work.fromJson(Map<String, dynamic> json) {
    List<NamedRef> refs(dynamic v) {
      if (v is! List) return const [];
      return v
          .whereType<Map<String, dynamic>>()
          .map(NamedRef.fromJson)
          .toList();
    }

    List<TagRef> tagRefs(dynamic v) {
      if (v is! List) return const [];
      return v
          .whereType<Map<String, dynamic>>()
          .map(TagRef.fromJson)
          .toList();
    }

    int? asInt(dynamic v) {
      if (v is int) return v;
      if (v is double) return v.toInt();
      return int.tryParse('$v');
    }

    double? asDouble(dynamic v) {
      if (v is num) return v.toDouble();
      return double.tryParse('$v');
    }

    final rawId = json['id'];
    final id = rawId is int
        ? rawId
        : int.tryParse('$rawId'.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    return Work(
      id: id,
      title: '${json['title'] ?? json['name'] ?? ''}',
      circle: json['circle'] is Map<String, dynamic>
          ? NamedRef.fromJson(json['circle'] as Map<String, dynamic>)
          : null,
      tags: tagRefs(json['tags']),
      vas: refs(json['vas'] ?? json['va']),
      release: json['release']?.toString(),
      price: asInt(json['price']),
      dlCount: asInt(json['dl_count']),
      rateAverage: asDouble(json['rate_average_2dp'] ?? json['rate']),
      reviewCount: asInt(json['review_count']),
      nsfw: json['nsfw'] == true,
      progress: json['progress']?.toString(),
      hasSubtitle: json['has_subtitle'] == true ||
          json['subtitle'] == 1 ||
          json['subtitle'] == true,
      userRating: asDouble(json['userRating']),
    );
  }
}

class WorksPage {
  const WorksPage({required this.works, required this.totalCount});
  final List<Work> works;
  final int totalCount;

  factory WorksPage.fromJson(Map<String, dynamic> json) {
    final raw = json['works'];
    final works = raw is List
        ? raw
            .whereType<Map<String, dynamic>>()
            .map(Work.fromJson)
            .toList()
        : <Work>[];
    int total = works.length;
    final pagination = json['pagination'];
    if (pagination is Map<String, dynamic>) {
      final t = pagination['totalCount'];
      if (t is int) total = t;
      if (t is String) total = int.tryParse(t) ?? total;
    }
    return WorksPage(works: works, totalCount: total);
  }
}

/// Satu node di pohon file /api/tracks/:id.
/// hash berbentuk "1426915/0" (id/index).
class TrackNode {
  const TrackNode({
    required this.type,
    required this.title,
    required this.hash,
    this.mediaStreamUrl,
    this.mediaDownloadUrl,
    this.children = const [],
    this.durationSeconds,
  });

  final String type; // folder | audio | text | image | other
  final String title;
  final String hash;
  final String? mediaStreamUrl;
  final String? mediaDownloadUrl;
  final List<TrackNode> children;

  /// Durasi dalam detik (dari field `duration` API kalau ada — bisa
  /// angka detik atau string "mm:ss" / "h:mm:ss"). Null kalau API
  /// tidak memberikannya: durasi JANGAN ditebak/diisi asal.
  final int? durationSeconds;

  /// Total durasi semua audio di bawah node ini (detik), null kalau
  /// tidak ada satu pun durasi yang diketahui.
  int? get totalDurationSeconds {
    final ds = allAudio
        .map((a) => a.durationSeconds)
        .whereType<int>()
        .toList();
    if (ds.isEmpty) return null;
    return ds.fold<int>(0, (a, b) => a + b);
  }

  bool get isFolder => type == 'folder';
  bool get isAudio => type == 'audio';
  bool get isText => type == 'text';
  bool get isImage => type == 'image';
  bool get isSubtitle {
    if (!isText) return false;
    final lower = title.toLowerCase();
    return lower.endsWith('.lrc') ||
        lower.endsWith('.srt') ||
        lower.endsWith('.vtt') ||
        lower.endsWith('.ass');
  }

  String get extension {
    final i = title.lastIndexOf('.');
    return i >= 0 ? title.substring(i).toLowerCase() : '';
  }

  /// Semua node audio di bawah node ini (rekursif, urut).
  List<TrackNode> get allAudio {
    if (isAudio) return [this];
    return children.expand((c) => c.allAudio).toList();
  }

  /// Semua node gambar di bawah node ini (rekursif, urut) — dipakai
  /// galeri (v0.9.3, item 19). Termasuk frame Live2D (mis. karya yang
  /// punya ribuan node image): pemanggil HARUS mengelompokkan per
  /// folder (lihat `groupGalleryImages`), jangan tampilkan ribuan
  /// baris mentah.
  List<TrackNode> get allImages {
    if (isImage) return [this];
    return children.expand((c) => c.allImages).toList();
  }

  /// Semua file subtitle di bawah node ini.
  List<TrackNode> get allSubtitles {
    final out = <TrackNode>[];
    if (isSubtitle) out.add(this);
    for (final c in children) {
      out.addAll(c.allSubtitles);
    }
    return out;
  }

  /// Cari file subtitle yang namanya sama dengan [audio] (beda ekstensi).
  TrackNode? subtitleFor(TrackNode audio) {
    final base = audio.title.replaceAll(RegExp(r'\.[^.]+$'), '');
    for (final s in allSubtitles) {
      final sBase = s.title.replaceAll(RegExp(r'\.[^.]+$'), '');
      if (sBase == base) return s;
    }
    return null;
  }

  factory TrackNode.fromJson(Map<String, dynamic> json) {
    final rawChildren = json['children'];
    return TrackNode(
      type: '${json['type'] ?? 'other'}',
      title: '${json['title'] ?? json['name'] ?? ''}',
      hash: '${json['hash'] ?? ''}',
      mediaStreamUrl: json['mediaStreamUrl']?.toString(),
      mediaDownloadUrl: json['mediaDownloadUrl']?.toString(),
      children: rawChildren is List
          ? rawChildren
              .whereType<Map<String, dynamic>>()
              .map(TrackNode.fromJson)
              .toList()
          : const [],
      durationSeconds: _parseDuration(
        json['duration'] ?? json['totalDuration'],
      ),
    );
  }

  /// Parse durasi API: angka (detik) atau string "mm:ss" / "h:mm:ss".
  static int? _parseDuration(dynamic v) {
    if (v is num) return v.toInt();
    if (v is String) {
      final parts =
          v.split(':').map((e) => int.tryParse(e.trim())).toList();
      if (parts.any((e) => e == null)) return null;
      final nums = parts.whereType<int>().toList();
      if (nums.length == 2) return nums[0] * 60 + nums[1];
      if (nums.length == 3) {
        return nums[0] * 3600 + nums[1] * 60 + nums[2];
      }
    }
    return null;
  }
}
