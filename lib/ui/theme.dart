// Token desain web Suara ASMR Server — dipakai 1:1 di APK supaya
// tampilannya "beneran mirip 100%". Gelap saja, tanpa mode terang.
import 'package:flutter/material.dart';

class WebColors {
  static const Color bg = Color(0xFF131016);
  static const Color surface = Color(0xFF1E1822);
  static const Color surface2 = Color(0xFF282030);
  static const Color text = Color(0xFFF5EEF2);
  static const Color dim = Color(0xFFA293A5);
  static const Color border = Color(0xFF2E2533);
  static const Color accent = Color(0xFFFF5D73);
  static const Color accentDim = Color(0xFFFF8FA0);
}

ThemeData webTheme() {
  const sora = 'Sora';
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: WebColors.bg,
    colorScheme: const ColorScheme.dark(
      primary: WebColors.accent,
      secondary: WebColors.accentDim,
      surface: WebColors.surface,
      surfaceContainerHighest: WebColors.surface2,
      onSurface: WebColors.text,
      onSurfaceVariant: WebColors.dim,
      outline: WebColors.border,
      error: WebColors.accentDim,
    ),
    textTheme: base.textTheme.apply(
      fontFamily: sora,
      bodyColor: WebColors.text,
      displayColor: WebColors.text,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: WebColors.bg,
      foregroundColor: WebColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    dividerColor: WebColors.border,
    sliderTheme: const SliderThemeData(
      activeTrackColor: WebColors.accent,
      inactiveTrackColor: WebColors.surface2,
      thumbColor: Colors.white,
      overlayColor: Color(0x33FF5D73),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? WebColors.accent
            : Colors.transparent,
      ),
      checkColor: WidgetStateProperty.all(Colors.white),
      side: const BorderSide(color: WebColors.border, width: 1.5),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: WebColors.surface2,
      contentTextStyle: TextStyle(color: WebColors.text),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: WebColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: WebColors.surface,
      hintStyle: const TextStyle(color: WebColors.dim),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: const BorderSide(color: WebColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: const BorderSide(color: WebColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: const BorderSide(color: WebColors.accent),
      ),
    ),
  );
}

/// Judul Sora (dipakai untuk judul / heading, seperti web).
TextStyle soraStyle({
  double size = 14,
  FontWeight weight = FontWeight.w600,
  Color color = WebColors.text,
}) =>
    TextStyle(
      fontFamily: 'Sora',
      fontSize: size,
      fontWeight: weight,
      color: color,
    );

TextStyle bodyStyle({
  double size = 14,
  FontWeight weight = FontWeight.normal,
  Color color = WebColors.text,
}) =>
    TextStyle(fontSize: size, fontWeight: weight, color: color);

/// Tombol pill pink ala web (aktif).
ButtonStyle pinkPillStyle() => FilledButton.styleFrom(
      backgroundColor: WebColors.accent,
      foregroundColor: Colors.white,
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
    );

/// Tombol pill surface ala web (tidak aktif / sekunder).
ButtonStyle surfacePillStyle() => FilledButton.styleFrom(
      backgroundColor: WebColors.surface,
      foregroundColor: WebColors.text,
      shape: const StadiumBorder(),
      side: const BorderSide(color: WebColors.border),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
    );

/// Chip kecil surface + border ring (metadata detail).
Widget metaChip(String label) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: WebColors.surface,
        border: Border.all(color: WebColors.border),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: bodyStyle(size: 12, color: WebColors.dim)),
    );

/// Judul seksi Pengaturan: Sora 16px bold, seperti web.
Widget sectionTitle(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(text, style: soraStyle(size: 16, weight: FontWeight.bold)),
    );
