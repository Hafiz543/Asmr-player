// Galeri gambar per karya (v0.9.3, item 19).
//
// Gambar karya (CG/ilustrasi) dikenali dari node `image` di pohon
// track (`TrackNode.isImage`) — sebelumnya hanya tampil sebagai baris
// ikon + nama file di detail dan tidak bisa diketuk. Sekarang baris
// gambar dikelompokkan per folder dan diketuk untuk membuka galeri
// ini: geser kiri-kanan antar gambar, pinch zoom, kualitas asli tanpa
// dikompresi (Image.network tanpa cacheWidth/cacheHeight — gambar
// di-decode pada resolusi penuh).
//
// Contoh terverifikasi (DRAFT item 19): RJ276179 punya 2 node image
// dengan mediaStreamUrl/mediaDownloadUrl (HTTP 200); RJ285384 (2),
// RJ285882 (2), RJ241335 (3), RJ254160 (1), RJ243515 (1).
//
// PERINGATAN — frame Live2D: RJ250820 punya 3.046 node image.
// [groupGalleryImages] mengelompokkan per folder induk, jadi ribuan
// frame itu hanya tampil sebagai SATU baris galeri per folder di
// detail (bukan ribuan baris mentah), dan PageView.builder di sini
// membangun halaman secara malas (hanya halaman terlihat yang
// di-decode).
//
// Kalau karya tidak punya gambar yang layak tampil, detail tidak
// menampilkan tombol/baris galeri sama sekali (jangan tampilkan
// galeri kosong).
import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/work.dart';

/// Ekstensi gambar yang ditampilkan di galeri.
const Set<String> galleryImageExtensions = {
  '.jpg',
  '.jpeg',
  '.png',
  '.gif',
  '.webp',
  '.bmp',
};

/// True kalau [node] layak tampil di galeri: node image, ekstensi
/// umum, dan punya URL media (stream/download). Node tanpa URL
/// dilewati — jangan tampilkan gambar yang tidak bisa dibuka.
bool isGalleryImage(TrackNode node) {
  if (!node.isImage) return false;
  if (!galleryImageExtensions.contains(node.extension)) return false;
  final url = node.mediaStreamUrl ?? node.mediaDownloadUrl;
  return url != null && url.isNotEmpty;
}

/// Kumpulkan semua gambar dari pohon track, dikelompokkan per folder
/// induk terdekat (judul folder; gambar di root -> 'Gambar').
/// Urutan grup = urutan kemunculan pertama di pohon; urutan gambar di
/// dalam grup = urutan di pohon. Pengelompokan inilah yang membuat
/// karya ber-frame Live2D hanya tampil sebagai satu baris galeri per
/// folder di detail.
Map<String, List<TrackNode>> groupGalleryImages(List<TrackNode> roots) {
  final groups = <String, List<TrackNode>>{};
  void walk(List<TrackNode> nodes, String folder) {
    for (final node in nodes) {
      if (node.isFolder) {
        walk(node.children, node.title);
      } else if (isGalleryImage(node)) {
        final key = folder.isEmpty ? 'Gambar' : folder;
        (groups[key] ??= <TrackNode>[]).add(node);
      }
    }
  }

  walk(roots, '');
  return groups;
}

/// Galeri fullscreen satu grup gambar (satu folder).
class GalleryPage extends StatefulWidget {
  const GalleryPage({
    super.key,
    required this.deps,
    required this.workTitle,
    required this.groupName,
    required this.images,
    this.initialIndex = 0,
  });

  final AppDeps deps;

  /// Judul karya (hanya untuk konteks — tidak diterjemahkan di sini).
  final String workTitle;

  /// Nama grup (nama folder, atau 'Gambar' untuk gambar di root).
  final String groupName;

  /// Gambar dalam grup ini (sudah disaring [isGalleryImage]).
  final List<TrackNode> images;

  final int initialIndex;

  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

class _GalleryPageState extends State<GalleryPage> {
  late final PageController _pageController;
  late final TransformationController _zoomController;
  late int _index;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _index = widget.images.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.images.length - 1);
    _pageController = PageController(initialPage: _index);
    _zoomController = TransformationController();
    _zoomController.addListener(_onZoomChanged);
  }

  /// Selama gambar di-zoom, swipe antar halaman dimatikan (gestur
  /// dipakai untuk menggeser gambar yang diperbesar); begitu kembali
  /// ke skala 1, swipe jalan lagi.
  void _onZoomChanged() {
    final scale = _zoomController.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  @override
  void dispose() {
    _pageController.dispose();
    _zoomController.removeListener(_onZoomChanged);
    _zoomController.dispose();
    super.dispose();
  }

  /// Header auth: URL API (/api/media/...) butuh token guest; URL CDN
  /// langsung (mediaStreamUrl) tidak.
  Map<String, String>? _headersFor(String url) {
    if (url.contains('/api/media/') && widget.deps.api.hasToken) {
      return {'Authorization': 'Bearer ${widget.deps.api.token}'};
    }
    return null;
  }

  void _onPageChanged(int i) {
    // Ganti halaman: reset zoom supaya halaman baru mulai dari skala 1.
    _zoomController.value = Matrix4.identity();
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.images;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          '${widget.groupName} · ${_index + 1}/${images.length}',
          style: const TextStyle(fontSize: 16),
        ),
      ),
      body: PageView.builder(
        controller: _pageController,
        physics: _zoomed
            ? const NeverScrollableScrollPhysics()
            : const PageScrollPhysics(),
        onPageChanged: _onPageChanged,
        itemCount: images.length,
        itemBuilder: (context, i) {
          final node = images[i];
          final url = node.mediaStreamUrl ?? node.mediaDownloadUrl;
          if (url == null || url.isEmpty) {
            return const Center(
              child: Text(
                'Gambar tidak punya URL media.',
                style: TextStyle(color: Colors.white),
              ),
            );
          }
          return InteractiveViewer(
            transformationController: _zoomController,
            minScale: 1.0,
            maxScale: 8.0,
            child: Center(
              child: Image.network(
                url,
                headers: _headersFor(url),
                fit: BoxFit.contain,
                // Kualitas asli: tanpa cacheWidth/cacheHeight, gambar
                // di-decode pada resolusi penuh, tidak dikompresi.
                filterQuality: FilterQuality.high,
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  );
                },
                errorBuilder: (context, _, _) => const Center(
                  child: Text(
                    'Gambar gagal dimuat.',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ),
            ),
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          color: Colors.black,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Text(
            images[_index].title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ),
      ),
    );
  }
}
