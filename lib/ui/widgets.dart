// Widget bersama ala web: kartu karya, tombol pill tab, cover.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../app_deps.dart';
import '../models/work.dart';
import 'format.dart';
import 'theme.dart';

/// Cover persegi dengan placeholder surface-2 + ikon saat gagal.
Widget coverImage(
  String url, {
  double size = 48,
  double radius = 8,
}) {
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: CachedNetworkImage(
      imageUrl: url,
      width: size,
      height: size,
      fit: BoxFit.cover,
      placeholder: (context, _) => Container(
        width: size,
        height: size,
        color: WebColors.surface2,
        child: const Icon(Icons.image, color: WebColors.dim),
      ),
      errorWidget: (context, _, _) => Container(
        width: size,
        height: size,
        color: WebColors.surface2,
        child: const Icon(Icons.image_not_supported, color: WebColors.dim),
      ),
    ),
  );
}

/// Kartu karya persis web: cover persegi + badge SUB kiri atas, badge
/// RJ kanan bawah, tombol hati kanan atas, judul 2 baris, circle 1
/// baris, meta `"<n> unduhan · ★ rating"`.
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

  /// Apakah karya ini punya subtitle? API tidak selalu mengirim flag —
  /// heuristik lama: tidak ada field subtitle di list, jadi SUB hanya
  /// muncul kalau karya ada di hasil filter subtitle / diketahui dari
  /// detail. Kartu menerima [hasSubtitle] lewat work yang sudah
  /// diperkaya; default false (jujur: jangan klaim SUB kalau belum tahu).
  @override
  Widget build(BuildContext context) {
    // Dengarkan AppStore supaya ikon hati langsung berubah saat di-toggle
    // dari kartu mana pun (tanpa menunggu rebuild halaman).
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
      borderRadius: BorderRadius.circular(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: CachedNetworkImage(
                    imageUrl: deps.api.coverUrl(work.idPadded),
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
                // Badge SUB (hanya kalau karya diketahui ber-subtitle).
                if (work.hasSubtitle)
                  Positioned(
                    left: 6,
                    top: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.closed_caption,
                            size: 11,
                            color: Colors.white,
                          ),
                          SizedBox(width: 2),
                          Text(
                            'SUB',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                // Badge RJ kanan bawah.
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      work.rjCode,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                // Tombol hati kanan atas.
                Positioned(
                  right: 6,
                  top: 6,
                  child: GestureDetector(
                    onTap: () async {
                      await deps.store.setFavorite(work, !fav);
                      onFavoriteChanged?.call();
                    },
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: fav
                            ? WebColors.accent
                            : Colors.black.withValues(alpha: 0.6),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        fav ? Icons.favorite : Icons.favorite_border,
                        size: 17,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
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
          Text(
            [
              if (work.dlCount != null)
                '${formatIdNumber(work.dlCount!)} unduhan',
              if (work.rateAverage != null)
                '★ ${work.rateAverage!.toStringAsFixed(2)}',
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: bodyStyle(size: 12, color: WebColors.dim),
          ),
        ],
      ),
    );
  }
}

/// Satu tombol pill di bar navigasi tab (ikon 17px + label 14px).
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
            Icon(icon, size: 17, color: active ? Colors.white : WebColors.dim),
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

/// Tombol pill pink / surface sebaris.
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
