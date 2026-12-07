// Token desain asmr.one asli ("ASMR Online", Kikoeru) — dipakai di APK
// supaya tampilannya mirip situs aslinya, BUKAN web Suara ASMR Server
// (v0.4 salah target: gelap #131016 + aksen pink).
//
// asmr.one: TEMA TERANG. Latar halaman abu-abu sangat muda, kartu putih
// dengan bayangan tipis, header biru terang, teks judul hitam tebal,
// teks sekunder abu-abu, tombol biru/cyan/hijau/abu-abu gelap, pill tag
// abu-abu muda, pill VA hijau dan oranye. Font sans-serif bersih.
// Nilai hex persis tidak bisa diverifikasi (situs tidak mengekspos
// token), jadi dipakai perkiraan dekat: abu #f5f5f7, biru #2196f3.
import 'package:flutter/material.dart';

class WebColors {
  // Nama field dipertahankan dari v0.4 supaya semua file UI yang
  // memakai WebColors.* tidak perlu ditulis ulang — nilainya saja yang
  // berubah dari gelap ke terang ala asmr.one.
  static const Color bg = Color(0xFFF5F5F7);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surface2 = Color(0xFFECEEF1);
  static const Color text = Color(0xFF1A1A1A);
  static const Color dim = Color(0xFF757575);
  static const Color border = Color(0xFFE0E0E0);
  static const Color accent = Color(0xFF2196F3);
  static const Color accentDim = Color(0xFF1565C0);

  // Warna khas asmr.one lainnya.
  static const Color star = Color(0xFFFFB300);
  static const Color vaGreen = Color(0xFF43A047);
  static const Color vaOrange = Color(0xFFFB8C00);
  static const Color priceRed = Color(0xFFD32F2F);
  static const Color cyanBtn = Color(0xFF00ACC1);
  static const Color greenBtn = Color(0xFF43A047);
  static const Color darkGreyBtn = Color(0xFF616161);
  static const Color tagBg = Color(0xFFEEEEEE);
}

/// Alias: nama yang lebih jujur untuk token di atas.
typedef KikoeruColors = WebColors;

/// Token gelap v0.9.3 (item 11): varian gelap dari tema terang biru
/// asmr.one di atas. Latar + aksen pink diambil dari token gelap v0.4
/// (bg #131016 / accent #ff5d73) — field dipertahankan sejajar dengan
/// [WebColors] supaya varian gelap bisa dipakai tanpa menulis ulang
/// call-site. BELUM disambungkan ke MaterialApp (tahap integrasi).
class DarkColors {
  static const Color bg = Color(0xFF131016);
  static const Color surface = Color(0xFF1E1A20);
  static const Color surface2 = Color(0xFF2A2530);
  static const Color text = Color(0xFFF5F0F2);
  static const Color dim = Color(0xFFA89FA8);
  static const Color border = Color(0xFF3A3340);
  static const Color accent = Color(0xFFFF5D73);
  static const Color accentDim = Color(0xFFE0445C);

  // Warna khas lainnya — sama dengan tema terang (tetap terbaca di gelap).
  static const Color star = Color(0xFFFFB300);
  static const Color vaGreen = Color(0xFF43A047);
  static const Color vaOrange = Color(0xFFFB8C00);
  static const Color priceRed = Color(0xFFEF5350);
  static const Color cyanBtn = Color(0xFF00ACC1);
  static const Color greenBtn = Color(0xFF43A047);
  static const Color darkGreyBtn = Color(0xFF616161);
  static const Color tagBg = Color(0xFF2A2530);
}

/// Tema gelap — cerminan [webTheme] dengan token [DarkColors].
/// Dipakai integrasi lewat `themeModeFromString(store.themeMode)`.
ThemeData webThemeDark() {
  const sora = 'Sora';
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: DarkColors.bg,
    colorScheme: const ColorScheme.dark(
      primary: DarkColors.accent,
      secondary: DarkColors.accentDim,
      surface: DarkColors.surface,
      surfaceContainerHighest: DarkColors.surface2,
      onSurface: DarkColors.text,
      onSurfaceVariant: DarkColors.dim,
      outline: DarkColors.border,
      error: DarkColors.priceRed,
    ),
    textTheme: base.textTheme.apply(
      fontFamily: sora,
      bodyColor: DarkColors.text,
      displayColor: DarkColors.text,
    ),
    // Header aksen pink ala v0.4: latar aksen, teks/ikon putih.
    appBarTheme: const AppBarTheme(
      backgroundColor: DarkColors.accent,
      foregroundColor: Colors.white,
      elevation: 2,
      scrolledUnderElevation: 2,
      iconTheme: IconThemeData(color: Colors.white),
    ),
    dividerColor: DarkColors.border,
    sliderTheme: const SliderThemeData(
      activeTrackColor: DarkColors.accent,
      inactiveTrackColor: DarkColors.surface2,
      thumbColor: Colors.white,
      overlayColor: Color(0x33FF5D73),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? DarkColors.accent
            : Colors.transparent,
      ),
      checkColor: WidgetStateProperty.all(Colors.white),
      side: const BorderSide(color: DarkColors.border, width: 1.5),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Color(0xFF323232),
      contentTextStyle: TextStyle(color: Colors.white),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: DarkColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: DarkColors.surface,
      hintStyle: const TextStyle(color: DarkColors.dim),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: const BorderSide(color: DarkColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: const BorderSide(color: DarkColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(999),
        borderSide: const BorderSide(color: DarkColors.accent),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? DarkColors.accent
            : Colors.white,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? DarkColors.accentDim
            : DarkColors.border,
      ),
    ),
  );
}

/// Nilai tersimpan `store.themeMode` ('system' | 'light' | 'dark')
/// menjadi [ThemeMode] untuk `MaterialApp.themeMode` (integrasi).
ThemeMode themeModeFromString(String v) => switch (v) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

ThemeData webTheme() {
  const sora = 'Sora';
  final base = ThemeData.light(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: WebColors.bg,
    colorScheme: const ColorScheme.light(
      primary: WebColors.accent,
      secondary: WebColors.accentDim,
      surface: WebColors.surface,
      surfaceContainerHighest: WebColors.surface2,
      onSurface: WebColors.text,
      onSurfaceVariant: WebColors.dim,
      outline: WebColors.border,
      error: WebColors.priceRed,
    ),
    textTheme: base.textTheme.apply(
      fontFamily: sora,
      bodyColor: WebColors.text,
      displayColor: WebColors.text,
    ),
    // Header biru ala asmr.one: latar biru, teks/ikon putih.
    appBarTheme: const AppBarTheme(
      backgroundColor: WebColors.accent,
      foregroundColor: Colors.white,
      elevation: 2,
      scrolledUnderElevation: 2,
      iconTheme: IconThemeData(color: Colors.white),
    ),
    dividerColor: WebColors.border,
    sliderTheme: const SliderThemeData(
      activeTrackColor: WebColors.accent,
      inactiveTrackColor: WebColors.surface2,
      thumbColor: Colors.white,
      overlayColor: Color(0x332196F3),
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
      backgroundColor: Color(0xFF323232),
      contentTextStyle: TextStyle(color: Colors.white),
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
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? WebColors.accent
            : Colors.white,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? WebColors.accentDim
            : WebColors.border,
      ),
    ),
  );
}

/// Judul Sora (dipakai untuk judul / heading).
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

/// Tombol pill biru ala asmr.one (aksi utama). Nama lama dipertahankan
/// supaya call-site v0.4 tidak berubah; warnanya kini biru, bukan pink.
ButtonStyle pinkPillStyle() => FilledButton.styleFrom(
      backgroundColor: WebColors.accent,
      foregroundColor: Colors.white,
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
    );

/// Alias nama jujur untuk tombol biru utama.
ButtonStyle bluePillStyle() => pinkPillStyle();

/// Tombol pill putih/abu (tidak aktif / sekunder).
ButtonStyle surfacePillStyle() => FilledButton.styleFrom(
      backgroundColor: WebColors.surface,
      foregroundColor: WebColors.text,
      shape: const StadiumBorder(),
      side: const BorderSide(color: WebColors.border),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
    );

/// Chip kecil putih + border ring (metadata detail).
Widget metaChip(String label) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: WebColors.surface,
        border: Border.all(color: WebColors.border),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: bodyStyle(size: 12, color: WebColors.dim)),
    );

/// Judul seksi Pengaturan: Sora 16px bold.
Widget sectionTitle(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(text, style: soraStyle(size: 16, weight: FontWeight.bold)),
    );
