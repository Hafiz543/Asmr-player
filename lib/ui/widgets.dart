// Widget bersama ala asmr.one asli ("ASMR Online", Kikoeru):
// kartu karya, tombol pill tab, cover, baris list/compact, kartu populer.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_deps.dart';
import '../models/library.dart';
import '../models/work.dart';
import '../subtitle/romaji.dart';
import 'format.dart';
import 'lang.dart';
import 'theme.dart';

/// Cover persegi dengan placeholder abu-abu + ikon saat gagal.
///
/// v0.7.0 (cover lambat/tidak muncul):
/// - `cacheKey` stabil dari ID cover (segmen terakhir URL), BUKAN URL
///   lengkap: host API bisa berpindah (fallback/proxy) dan URL yang
///   berubah membuat cache lama tidak terpakai lagi — dengan kunci
///   stabil, cover yang sudah diunduh sekali tetap dipakai.
/// - `memCacheWidth`: gambar di-decode seukuran tampilannya saja
///   (bukan full-size), jadi grid 20 cover tidak makan RAM dan
///   tampil lebih cepat.
/// - `progressIndicatorBuilder`: spinner kecil + shimmer abu-abu
///   selama memuat, supaya pengguna melihat prosesnya (bukan kotak
///   kosong) — penting di VPN lambat (14 KB/s di HP Fiz: cover ~200 KB
///   butuh belasan detik, dan itu normal, bukan rusak).
Widget coverImage(
  String url, {
  double size = 48,
  double radius = 8,
}) {
  final key = _coverCacheKey(url);
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: CachedNetworkImage(
      imageUrl: url,
      cacheKey: key,
      memCacheWidth: (size * 2).round().clamp(48, 1200),
      width: size,
      height: size,
      fit: BoxFit.cover,
      progressIndicatorBuilder: (context, _, progress) => Container(
        width: size,
        height: size,
        color: WebColors.surface2,
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: WebColors.accent,
              value: progress.progress,
            ),
          ),
        ),
      ),
      // v0.9.4: `placeholder` DIHAPUS — octo_image melarang
      // placeholder dan progressIndicatorBuilder dipakai bersamaan
      // (assert di debug/tes; di release assert mati sehingga tidak
      // kelihatan, tapi tetap cacat laten). progressIndicatorBuilder
      // di bawah sudah mencakup tampilan saat memuat (spinner +
      // shimmer abu-abu), jadi perilaku release tidak berubah.
      errorWidget: (context, _, _) => Container(
        width: size,
        height: size,
        color: WebColors.surface2,
        child: const Icon(Icons.image_not_supported, color: WebColors.dim),
      ),
    ),
  );
}

/// Kunci cache cover yang stabil: `cover/<id>` dari segmen terakhir
/// URL (`/api/cover/1707990` -> `cover/1707990`). Dipakai juga di test.
String coverCacheKeyForUrl(String url) => _coverCacheKey(url);

String _coverCacheKey(String url) {
  try {
    final uri = Uri.parse(url);
    final last = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : '';
    if (last.isNotEmpty) return 'cover/$last';
  } catch (_) {}
  return url;
}

/// Unduh cover di latar belakang supaya sudah ada di cache saat
/// kartunya tampil (dipanggil katalog setelah halaman dimuat).
Future<void> precacheCovers(
  BuildContext context,
  List<String> urls,
) async {
  for (final url in urls.take(12)) {
    if (!context.mounted) return;
    try {
      await precacheImage(
        CachedNetworkImageProvider(url, cacheKey: _coverCacheKey(url)),
        context,
      );
    } catch (_) {
      // Satu cover gagal di-preload: lanjut ke berikutnya.
    }
  }
}

/// URL halaman karya di DLsite (pola resmi: product_id=RJxxxxxxxx).
String dlsiteUrl(Work work) =>
    'https://www.dlsite.com/maniax/work/=/product_id/${work.rjCode}.html';

Future<void> openDlsite(BuildContext context, Work work) async {
  final uri = Uri.parse(dlsiteUrl(work));
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tidak bisa membuka DLsite.')),
      );
    }
  }
}

/// Label gelap transparan di atas cover (kode RJ / tanggal rilis).
Widget _coverLabel(String text, {IconData? icon}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: Colors.white),
            const SizedBox(width: 2),
          ],
          Text(
            text,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );

/// 5 bintang ala asmr.one: bintang terisi sesuai rating (dibulatkan),
/// sisanya outline. Tanpa rating: 5 outline + "(0)".
Widget ratingStars(Work work, {double size = 13}) {
  final rating = work.rateAverage;
  final filled = rating == null ? 0 : rating.round().clamp(0, 5);
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(5, (i) {
          return Icon(
            i < filled ? Icons.star : Icons.star_border,
            size: size,
            color: rating == null ? WebColors.dim : WebColors.star,
          );
        }),
      ),
      const SizedBox(width: 4),
      Text(
        rating == null
            ? '0 (0)'
            : '${rating.toStringAsFixed(2)} (${work.reviewCount ?? 0})',
        style: bodyStyle(size: 12, color: WebColors.dim),
      ),
    ],
  );
}

/// Pill tag abu-abu muda ala asmr.one. Ketuk = cari tag itu.
///
/// v0.7.0: memakai endpoint ID `/api/tags/:id/works` (terverifikasi
/// mengembalikan hasil), BUKAN pencarian nama `$tag:xxx` yang
/// mengembalikan 0 hasil di API ini. Kalau ID tidak bisa dibaca,
/// jatuh ke pencarian nama (yang kini disaring sisi klien).
///
/// v0.9.3 (item 8): menampilkan nama Inggris ([TagRef.displayName])
/// kalau ada, fallback ke nama asli kalau `en-us`-nya null (mis. tag
/// "AI"). Nama yang dikirim ke katalog adalah nama tampilannya.
Widget tagPill(BuildContext context, AppDeps deps, NamedRef tag) {
  final label = tag is TagRef ? tag.displayName : tag.name;
  return GestureDetector(
    onTap: () {
      final id = int.tryParse(tag.id);
      if (id != null && id > 0) {
        deps.requestCatalogByTag(id, label);
      } else {
        deps.requestCatalogSearch('\$tag:${tag.name}');
      }
      // v0.9.4 (Bug B): hasil pencarian dimuat CatalogTab — kalau
      // pill diketuk dari halaman detail (route di atas Katalog),
      // tutup detailnya supaya hasilnya terlihat. Di tab Katalog
      // sendiri canPop() false jadi tidak terjadi apa-apa.
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
    },
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: WebColors.tagBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: bodyStyle(size: 11, color: WebColors.text),
      ),
    ),
  );
}

/// Pill VA ala asmr.one: hijau untuk VA pertama, oranye untuk sisanya.
/// Ketuk = cari VA itu.
///
/// v0.7.0: memakai endpoint ID `/api/vas/:id/works` (terverifikasi),
/// bukan pencarian nama `$va:xxx` (0 hasil).
///
/// v0.9.3 (item 8): menampilkan "Kanji (Romaji)" kalau romaji tersedia
/// — nama kana diromanisasi otomatis di sini; nama kanji memakai
/// [romaji] yang diselesaikan halaman detail (Gemini + cache), dan
/// kalau tidak ada, tampil kanji saja (tidak dikarang).
Widget vaPill(
  BuildContext context,
  AppDeps deps,
  NamedRef va,
  int index, {
  String? romaji,
}) {
  return GestureDetector(
    onTap: () {
      if (va.id.isNotEmpty) {
        deps.requestCatalogByVa(va.id, va.name);
      } else {
        deps.requestCatalogSearch('\$va:${va.name}');
      }
      // v0.9.4 (Bug B): sama seperti tagPill — tutup halaman detail
      // supaya hasil pencarian di CatalogTab terlihat.
      if (Navigator.of(context).canPop()) Navigator.of(context).pop();
    },
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: index == 0 ? WebColors.vaGreen : WebColors.vaOrange,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        formatVaDisplayName(va.name, romaji: romaji),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    ),
  );
}

/// Badge "Multi Lang." outline biru ala asmr.one. Hanya tampil kalau
/// karya diketahui punya subtitle — jangan klaim kalau belum tahu.
Widget multiLangBadge() => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: WebColors.accent),
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Text(
        'Multi Lang.',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: WebColors.accent,
        ),
      ),
    );

/// Tombol "+" tambah-ke-playlist di atas cover (ikon list + plus),
/// seperti di asmr.one. Menambah SEMUA track audio karya itu ke
/// playlist yang dipilih (track diambil dulu dari API).
Future<void> showAddWorkToPlaylistSheet(
  BuildContext context,
  AppDeps deps,
  Work work,
) async {
  List<TrackNode> audios = const [];
  try {
    final roots = await deps.api.getTracks(work.id);
    audios = roots.expand((r) => r.allAudio).toList();
  } catch (_) {
    audios = const [];
  }
  if (!context.mounted) return;
  if (audios.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Tidak ada track audio yang bisa ditambahkan.'),
      ),
    );
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: WebColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      final nameController = TextEditingController();
      return StatefulBuilder(
        builder: (context, setSheetState) {
          final playlists = deps.store.playlists;
          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 20,
              bottom: MediaQuery.of(context).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(deps.store.uiLang, 'addToPlaylist'),
                        style: soraStyle(size: 16, weight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      color: WebColors.dim,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                Text(
                  '${work.title} · ${audios.length} track',
                  style: bodyStyle(size: 14, color: WebColors.dim),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 256),
                  child: ListView(
                    shrinkWrap: true,
                    children: playlists.isEmpty
                        ? const [
                            Text(
                              'Belum ada playlist. Buat di bawah.',
                              style: TextStyle(
                                color: WebColors.dim,
                                fontSize: 14,
                              ),
                            ),
                          ]
                        : playlists.map((pl) {
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.queue_music,
                                color: WebColors.accent,
                              ),
                              title: Text(pl.name),
                              subtitle: Text('${pl.tracks.length} track'),
                              trailing: const Icon(Icons.add),
                              onTap: () async {
                                var added = 0;
                                for (final t in audios) {
                                  final ok =
                                      await deps.store.addTrackToPlaylist(
                                    pl.id,
                                    PlaylistTrack(
                                      workId: work.id,
                                      workTitle: work.title,
                                      trackHash: t.hash,
                                      trackTitle: t.title,
                                      durationMs: t.durationSeconds != null
                                          ? t.durationSeconds! * 1000
                                          : null,
                                    ),
                                  );
                                  if (ok) added++;
                                }
                                if (sheetContext.mounted) {
                                  ScaffoldMessenger.of(sheetContext)
                                      .showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        added > 0
                                            ? '$added track ditambahkan ke "${pl.name}".'
                                            : 'Semua track sudah ada di "${pl.name}".',
                                      ),
                                    ),
                                  );
                                  Navigator.of(sheetContext).pop();
                                }
                              },
                            );
                          }).toList(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: nameController,
                        decoration: const InputDecoration(
                          hintText: 'Playlist baru…',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: pinkPillStyle(),
                      onPressed: () async {
                        final name = nameController.text.trim();
                        if (name.isEmpty) return;
                        final pl =
                            await deps.store.createPlaylist(name);
                        for (final t in audios) {
                          await deps.store.addTrackToPlaylist(
                            pl.id,
                            PlaylistTrack(
                              workId: work.id,
                              workTitle: work.title,
                              trackHash: t.hash,
                              trackTitle: t.title,
                              durationMs: t.durationSeconds != null
                                  ? t.durationSeconds! * 1000
                                  : null,
                            ),
                          );
                        }
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                      },
                      child: const Text('+ Buat & tambah'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

/// Kartu karya ala asmr.one (grid "All works"):
/// cover persegi + label RJ kiri atas + tombol + kanan atas + tanggal
/// rilis kanan bawah; di bawahnya judul 2 baris, circle abu-abu,
/// 5 bintang + rating, harga + penjualan, badge Multi Lang. + link
/// DLsite, pill tag, pill VA. Hanya field yang datanya ada yang
/// ditampilkan — durasi tidak ada di API list, jadi tidak ditampilkan.
/// Tinggi satu baris pill di kartu katalog (font 11 + padding
/// vertikal 3 ≈ 20px): dipakai SizedBox + ClipRect supaya baris pill
/// yang membungkus tidak terpotong setengah (v0.9.4, Bug C).
const double _cardPillRowHeight = 20;

/// Chip "+n" untuk tag/VA yang tidak muat di kartu (v0.9.4, Bug C).
Widget _overflowChip(String label) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: WebColors.tagBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: bodyStyle(size: 11, color: WebColors.dim),
      ),
    );

class WorkCard extends StatelessWidget {
  const WorkCard({
    super.key,
    required this.deps,
    required this.work,
    required this.onTap,
    this.onFavoriteChanged,
  });

  final AppDeps deps;
  final Work work;
  final VoidCallback onTap;
  final VoidCallback? onFavoriteChanged;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: deps.store,
      builder: (context, _) {
        final fav = deps.store.isFavorite(work.id);
        return _buildCard(context, fav);
      },
    );
  }

  Widget _buildCard(BuildContext context, bool fav) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: CachedNetworkImage(
                    imageUrl: deps.api.coverUrl(work.idPadded),
                    cacheKey: coverCacheKeyForUrl(
                      deps.api.coverUrl(work.idPadded),
                    ),
                    memCacheWidth: 480,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                    placeholder: (context, _) => Container(
                      color: WebColors.surface2,
                      child: const Center(
                        child: Icon(Icons.image, color: WebColors.dim),
                      ),
                    ),
                    errorWidget: (context, _, _) => Container(
                      color: WebColors.surface2,
                      child: const Center(
                        child: Icon(
                          Icons.image_not_supported,
                          color: WebColors.dim,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 6,
                  top: 6,
                  child: _coverLabel(work.rjCode),
                ),
                if (work.release != null)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: _coverLabel(work.release!),
                  ),
                Positioned(
                  right: 6,
                  top: 6,
                  child: GestureDetector(
                    onTap: () =>
                        showAddWorkToPlaylistSheet(context, deps, work),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.9),
                        shape: BoxShape.circle,
                        border: Border.all(color: WebColors.border),
                      ),
                      child: const Icon(
                        Icons.playlist_add,
                        size: 18,
                        color: WebColors.text,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  work.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: soraStyle(size: 14, weight: FontWeight.w600),
                ),
              ),
              GestureDetector(
                onTap: () async {
                  await deps.store.setFavorite(work, !fav);
                  onFavoriteChanged?.call();
                },
                child: Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Icon(
                    fav ? Icons.favorite : Icons.favorite_border,
                    size: 18,
                    color: fav ? WebColors.priceRed : WebColors.dim,
                  ),
                ),
              ),
            ],
          ),
          if (work.circle != null)
            Text(
              work.circle!.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: bodyStyle(size: 12, color: WebColors.dim),
            ),
          const SizedBox(height: 2),
          ratingStars(work),
          if (work.price != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '${formatIdNumber(work.price!)} JPY'
                '${work.dlCount != null ? '  Sales: ${formatIdNumber(work.dlCount!)}' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: bodyStyle(size: 12, weight: FontWeight.w600),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                if (work.hasSubtitle) multiLangBadge(),
                if (work.hasSubtitle) const SizedBox(width: 6),
                GestureDetector(
                  onTap: () => openDlsite(context, work),
                  child: const Text(
                    'DLsite',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: WebColors.accent,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // v0.9.4 (Bug C): tag Inggris jauh lebih panjang dari Cina
          // — 3 tag + 2 VA bisa membungkus 4-5 baris dan baris bawah
          // terpotong setengah oleh sel grid yang tingginya fix
          // (childAspectRatio 0.5). Batasi jadi maks 2 tag + chip
          // "+n" dan 1 VA + chip "+n"; tiap baris tingginya fix
          // (satu baris pill) + ClipRect supaya tidak ada setengah
          // baris yang terpotong.
          if (work.tags.isNotEmpty || work.vas.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (work.tags.isNotEmpty)
                    SizedBox(
                      height: _cardPillRowHeight,
                      child: ClipRect(
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            ...work.tags
                                .take(2)
                                .map((t) => tagPill(context, deps, t)),
                            if (work.tags.length > 2)
                              _overflowChip('+${work.tags.length - 2}'),
                          ],
                        ),
                      ),
                    ),
                  if (work.tags.isNotEmpty && work.vas.isNotEmpty)
                    const SizedBox(height: 4),
                  if (work.vas.isNotEmpty)
                    SizedBox(
                      height: _cardPillRowHeight,
                      child: ClipRect(
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            vaPill(context, deps, work.vas.first, 0),
                            if (work.vas.length > 1)
                              _overflowChip('+${work.vas.length - 1}'),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Baris tampilan list ala asmr.one: cover kiri + info kanan.
class WorkListRow extends StatelessWidget {
  const WorkListRow({
    super.key,
    required this.deps,
    required this.work,
    required this.onTap,
  });

  final AppDeps deps;
  final Work work;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                coverImage(
                  deps.api.coverUrl(work.idPadded),
                  size: 96,
                  radius: 8,
                ),
                Positioned(
                  left: 4,
                  top: 4,
                  child: _coverLabel(work.rjCode),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    work.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: soraStyle(size: 14, weight: FontWeight.w600),
                  ),
                  if (work.circle != null)
                    Text(
                      work.circle!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: bodyStyle(size: 12, color: WebColors.dim),
                    ),
                  const SizedBox(height: 2),
                  ratingStars(work),
                  if (work.price != null)
                    Text(
                      '${formatIdNumber(work.price!)} JPY'
                      '${work.dlCount != null ? '  Sales: ${formatIdNumber(work.dlCount!)}' : ''}',
                      style: bodyStyle(size: 12, weight: FontWeight.w600),
                    ),
                  if (work.tags.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: work.tags
                            .take(4)
                            .map((t) => tagPill(context, deps, t))
                            .toList(),
                      ),
                    ),
                  if (work.vas.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: work.vas
                            .take(2)
                            .toList()
                            .asMap()
                            .entries
                            .map((e) => vaPill(context, deps, e.value, e.key))
                            .toList(),
                      ),
                    ),
                ],
              ),
            ),
            Column(
              children: [
                IconButton(
                  icon: Icon(
                    deps.store.isFavorite(work.id)
                        ? Icons.favorite
                        : Icons.favorite_border,
                    color: deps.store.isFavorite(work.id)
                        ? WebColors.priceRed
                        : WebColors.dim,
                  ),
                  onPressed: () => deps.store.setFavorite(
                    work,
                    !deps.store.isFavorite(work.id),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.playlist_add),
                  color: WebColors.dim,
                  onPressed: () =>
                      showAddWorkToPlaylistSheet(context, deps, work),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Baris compact ala asmr.one: cover kecil + judul 1 baris + meta.
class WorkCompactRow extends StatelessWidget {
  const WorkCompactRow({
    super.key,
    required this.deps,
    required this.work,
    required this.onTap,
  });

  final AppDeps deps;
  final Work work;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            coverImage(deps.api.coverUrl(work.idPadded), size: 48, radius: 6),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    work.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: soraStyle(size: 13, weight: FontWeight.w600),
                  ),
                  Text(
                    [
                      work.rjCode,
                      if (work.circle != null) work.circle!.name,
                      if (work.rateAverage != null)
                        '★ ${work.rateAverage!.toStringAsFixed(2)}',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: bodyStyle(size: 12, color: WebColors.dim),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.play_arrow),
              color: WebColors.accent,
              onPressed: onTap,
            ),
          ],
        ),
      ),
    );
  }
}

/// Kartu "Popular works" ala asmr.one: cover, judul, tag, nama VA —
/// TANPA bintang/harga (seperti situs).
class PopularWorkCard extends StatelessWidget {
  const PopularWorkCard({
    super.key,
    required this.deps,
    required this.work,
    required this.onTap,
  });

  final AppDeps deps;
  final Work work;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 180,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: CachedNetworkImage(
                      imageUrl: deps.api.coverUrl(work.idPadded),
                      cacheKey: coverCacheKeyForUrl(
                        deps.api.coverUrl(work.idPadded),
                      ),
                      memCacheWidth: 480,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      placeholder: (context, _) => Container(
                        color: WebColors.surface2,
                        child: const Center(
                          child: Icon(Icons.image, color: WebColors.dim),
                        ),
                      ),
                      errorWidget: (context, _, _) => Container(
                        color: WebColors.surface2,
                        child: const Center(
                          child: Icon(
                            Icons.image_not_supported,
                            color: WebColors.dim,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 6,
                    top: 6,
                    child: _coverLabel(work.rjCode),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              work.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: soraStyle(size: 13, weight: FontWeight.w600),
            ),
            if (work.tags.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: work.tags
                      .take(2)
                      .map((t) => tagPill(context, deps, t))
                      .toList(),
                ),
              ),
            if (work.vas.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  // v0.9.3 (item 8): "Kanji (Romaji)" kalau romaji
                  // tersedia (nama kana otomatis; kanji tanpa romaji
                  // tampil kanji saja).
                  work.vas
                      .map((v) => formatVaDisplayName(v.name))
                      .join(', '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: bodyStyle(size: 12, color: WebColors.dim),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Satu tombol pill di bar navigasi tab (ikon 17px + label 14px).
/// Di tema terang: aktif = biru, tidak aktif = putih + border abu.
class PillTabButton extends StatelessWidget {
  const PillTabButton({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? WebColors.accent : WebColors.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? WebColors.accent : WebColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 17,
              color: active ? Colors.white : WebColors.dim,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: active ? Colors.white : WebColors.dim,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keadaan kosong (teks dim di tengah).
Widget emptyState(String text) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: bodyStyle(size: 14, color: WebColors.dim),
        ),
      ),
    );

/// Tombol pill biru / putih sebaris.
Widget pinkButton(String label, VoidCallback? onTap, {bool loading = false}) =>
    FilledButton(
      style: pinkPillStyle(),
      onPressed: loading ? null : onTap,
      child: loading
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Text(label),
    );

Widget surfaceButton(String label, VoidCallback? onTap) => FilledButton(
      style: surfacePillStyle(),
      onPressed: onTap,
      child: Text(label),
    );
