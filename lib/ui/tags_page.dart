// Halaman Tags (v0.9.3 item 7): daftar semua tag ala asmr.one/tags —
// nama Inggris di atas, nama asli di bawah, badge jumlah karya di
// kanan, kolom pencarian di atas. Ketuk tag -> katalog worksByTag(id).
//
// - GET /api/tags diambil sekali per sesi aplikasi lalu di-cache
//   (cache lokal); tombol refresh memaksa ambil ulang.
// - Urut abjad berdasarkan nama Inggris (displayName).
// - Tag ditampilkan dalam bahasa Inggris kalau ada (TagRef.displayName
//   = nameEn ?? name); tag yang en-us-nya null (mis. "AI") tampil
//   dengan nama aslinya — jangan dikarang terjemahannya.
// - Pemasangan ke drawer dikerjakan tahap integrasi; halaman ini
//   dibuka lewat [TagsPage.open].
import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/work.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

/// Saring daftar tag berdasarkan [query]: cocok dengan nama Inggris,
/// nama asli, atau nama Jepang/Cina (tidak case-sensitive).
List<TagRef> filterTags(List<TagRef> tags, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return tags;
  return tags.where((t) {
    return t.displayName.toLowerCase().contains(q) ||
        t.name.toLowerCase().contains(q) ||
        (t.nameJa?.toLowerCase().contains(q) ?? false) ||
        (t.nameZh?.toLowerCase().contains(q) ?? false);
  }).toList();
}

/// Urutkan tag berdasarkan nama Inggris (displayName), abjad,
/// tidak case-sensitive.
List<TagRef> sortTagsAlphabetically(List<TagRef> tags) {
  final list = List<TagRef>.of(tags);
  list.sort(
    (a, b) => a.displayName.toLowerCase().compareTo(
      b.displayName.toLowerCase(),
    ),
  );
  return list;
}

class TagsPage extends StatefulWidget {
  const TagsPage({super.key, required this.deps});
  final AppDeps deps;

  /// Buka halaman Tags. Dipasang ke drawer pada tahap integrasi
  /// (jangan sentuh home_page dari sini).
  static Future<void> open(BuildContext context, AppDeps deps) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => TagsPage(deps: deps)),
    );
  }

  /// Cache sesi: GET /api/tags hanya diambil sekali per sesi aplikasi.
  /// [clearCache] memaksa ambil ulang (mis. setelah ganti host API).
  static List<TagRef>? _cachedTags;
  static void clearCache() => _cachedTags = null;

  @override
  State<TagsPage> createState() => _TagsPageState();
}

class _TagsPageState extends State<TagsPage> {
  final _searchController = TextEditingController();
  List<TagRef>? _tags;
  String? _error;
  bool _loading = true;

  AppDeps get deps => widget.deps;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      if (mounted) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool refresh = false}) async {
    if (refresh) TagsPage.clearCache();
    final cached = TagsPage._cachedTags;
    if (cached != null) {
      setState(() {
        _tags = cached;
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tags = await deps.api.getTags();
      TagsPage._cachedTags = sortTagsAlphabetically(tags);
      if (!mounted) return;
      setState(() {
        _tags = TagsPage._cachedTags;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Gagal memuat daftar tag: $e';
      });
    }
  }

  void _openTag(TagRef tag) {
    // Jalur ID (worksByTag), bukan pencarian nama `$tag:xxx` yang
    // mengembalikan 0 hasil di API ini (item 6).
    final id = int.tryParse(tag.id);
    if (id == null || id <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tag ini tidak punya ID yang valid.')),
      );
      return;
    }
    deps.requestCatalogByTag(id, tag.displayName);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final all = _tags ?? const <TagRef>[];
    final shown = filterTags(all, _searchController.text);
    return Scaffold(
      backgroundColor: WebColors.bg,
      appBar: AppBar(
        title: const Text('Tags'),
        backgroundColor: WebColors.surface,
        foregroundColor: WebColors.text,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Muat ulang daftar tag',
            onPressed: () => _load(refresh: true),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Container(
              decoration: BoxDecoration(
                color: WebColors.surface,
                border: Border.all(color: WebColors.border),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  const Padding(
                    padding: EdgeInsets.only(left: 12),
                    child: Icon(Icons.search, size: 18, color: WebColors.dim),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      style: bodyStyle(size: 14),
                      decoration: const InputDecoration(
                        hintText: 'Cari tag…',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.symmetric(horizontal: 8),
                      ),
                    ),
                  ),
                  if (_searchController.text.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      color: WebColors.dim,
                      onPressed: _searchController.clear,
                    ),
                ],
              ),
            ),
          ),
          if (_loading)
            const Expanded(
              child: Center(
                child: CircularProgressIndicator(color: WebColors.accent),
              ),
            )
          else if (_error != null)
            Expanded(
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
                      Text(
                        _error ?? '',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: WebColors.dim,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 16),
                      pinkButton('Coba lagi', () => _load()),
                    ],
                  ),
                ),
              ),
            )
          else if (shown.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  all.isEmpty
                      ? 'Belum ada tag.'
                      : 'Tidak ada tag yang cocok dengan '
                          '"${_searchController.text.trim()}".',
                  textAlign: TextAlign.center,
                  style: bodyStyle(size: 14, color: WebColors.dim),
                ),
              ),
            )
          else
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                itemCount: shown.length,
                separatorBuilder: (context, index) =>
                    const Divider(height: 1, color: WebColors.border),
                itemBuilder: (context, i) {
                  final tag = shown[i];
                  final showOriginal = tag.displayName != tag.name;
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    title: Text(
                      tag.displayName,
                      style: bodyStyle(size: 15, weight: FontWeight.w600),
                    ),
                    subtitle: showOriginal
                        ? Text(
                            tag.name,
                            style: bodyStyle(size: 13, color: WebColors.dim),
                          )
                        : null,
                    trailing: tag.count != null
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: WebColors.tagBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              formatIdNumber(tag.count!),
                              style: bodyStyle(
                                size: 12,
                                color: WebColors.dim,
                              ),
                            ),
                          )
                        : null,
                    onTap: () => _openTag(tag),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
