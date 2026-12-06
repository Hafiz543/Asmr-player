# Suara ASMR

Pemutar ASMR online pribadi (Flutter) untuk asmr.one (Kikoeru), dengan
subtitle terjemahan Jepang → Indonesia.

> **Proyek pribadi saja.** Bukan aplikasi resmi asmr.one — UI/UX-nya
> hanya terinspirasi gaya pemutar musik modern (mini player, full
> player, lirik live sinkron). Dibangun dari nol, bukan fork.
> Jangan dipublikasikan ke Google Play Store (konten dewasa R18).
> Simpan repo ini sebagai **private** dan bagikan APK hanya via sideload.
> Dukung kreator aslinya dengan membeli karya di DLsite kalau memungkinkan.

## Fitur v0.1.0

- **Beranda**: grid cover, infinite scroll, urutan Terbaru / Rilis /
  Terpopuler / Rating, filter "Ada subtitle", cari kata kunci / kode RJ /
  circle / VA (mendukung sintaks `$tag:`, `$circle:`, `$va:`).
- **Detail karya**: cover besar, metadata (circle, VA, tag, rilis, rating,
  jumlah unduh), pohon track per folder, ketuk track untuk memutar,
  favorit, unduh per track / semua track.
- **Player**: `just_audio` + background playback, mini player bawah
  (ketuk untuk buka full player), full player cover besar, slider,
  prev/next, antrean, kecepatan 0.5x–2x, sleep timer 15/30/60 menit.
- **Subtitle**: tampil live sinkron dengan audio, ketuk baris untuk loncat,
  parser `.lrc` / `.srt` / `.vtt` / `.ass` (hanya teks + timestamp),
  ukuran font dan geser waktu bisa diatur.
- **Terjemahan**: Jepang → Bahasa Indonesia lewat Gemini API
  (kunci milik user, gratis). Batch 20 baris + 3 baris konteks,
  prefetch, cache lokal per teks+konteks supaya tidak translate ulang.
  Tanpa kunci, subtitle tampil apa adanya.
- **Unduhan / cache**: unduh track/karya lewat URL media asmr.one
  (pakai token guest yang sama dengan streaming — tidak perlu buka
  halaman download web), putar offline dari tab Unduhan.
- **Perpustakaan**: Favorit, Riwayat (lokal), Unduhan.
- **Pengaturan**: pilih host API, uji koneksi + login guest, kunci Gemini,
  on/off terjemahan, ukuran font subtitle, tema gelap/terang, hapus cache.

## Cara kerja login (asmr.one / Kikoeru)

- API base bisa diganti di Pengaturan, default `https://api.asmr-200.com`,
  fallback `https://api.asmr.one`, `https://api.asmr-100.com`,
  `https://api.asmr-300.com`. Frontend web: `https://asmr.one`.
- Aplikasi login guest otomatis saat dibuka:
  `POST {api}/api/auth/me` body `{"name":"guest","password":"guest"}`
  → JWT. Token dipakai sebagai `Authorization: Bearer <token>` untuk
  `/api/*` dan `?token=<jwt>` untuk media. Token baru diambil tiap awal
  aplikasi dan diperbarui saat 401 — **token tidak pernah di-hardcode**.
- Header API: `Accept-Language: zh-CN,zh;q=0.9` (asmr.one memblokir
  sebagian region sejak Juli 2026 kalau header ini tidak ada),
  `Origin`/`Referer: https://asmr.one`.
- Guest dibatasi kecepatannya — streaming lambat itu normal, bukan bug.
- Endpoint utama: `GET /api/works`, `GET /api/search/:keyword`,
  `GET /api/work/:id` (fallback `/api/workinfo/:id`),
  `GET /api/tracks/:id`, `GET /api/cover/:hash`,
  `GET /api/media/stream/:hash?token=`,
  `GET /api/media/download/:hash?token=`,
  `GET /api/media/check-lrc/:fileHash?token=`.

## Kunci Gemini (untuk terjemahan)

1. Buka Google AI Studio, buat kunci API gratis.
2. Di aplikasi: Pengaturan → "Kunci API Gemini" → tempel kunci.
3. Kunci hanya tersimpan di HP (SharedPreferences), tidak dikirim ke
   mana pun selain `generativelanguage.googleapis.com`.

## Build

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64
```

APK hasil build: `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`

Versi Flutter yang dipakai: **3.47.9** (sudah terverifikasi lokal;
lihat `.github/workflows/build-apk.yml`). Build lokal di VM ini sering
gagal di Gradle daemon (loopback), jadi build utama lewat GitHub Actions.

## GitHub Actions (repo private)

1. Buat repo **private** baru di GitHub (mis. `asmr-player`).
2. Push kode ini ke repo itu **lewat web / git** (jangan lewat API untuk
   file workflow — GitHub menolak file `.github/workflows/` lewat API).
3. Workflow `build-apk.yml` jalan otomatis tiap push ke `main`:
   setup Java 17 → Flutter 3.47.9 → `flutter pub get` → `flutter analyze`
   → `flutter test` → `flutter build apk --release` → upload artifact.
4. Unduh APK dari tab Actions → artifact `asmr-player-release-apk`,
   lalu install di HP (sideload, izinkan "install dari sumber tak dikenal").

## Yang belum terverifikasi (perlu tes di HP)

- Streaming dari jaringan Indonesia (blokir region / kecepatan guest).
- Sinkron subtitle di HP fisik, terjemahan dengan kunci Gemini asli.
- Background playback + notifikasi, unduh offline, sleep timer.
- Perilaku saat host API mati / Cloudflare 403 (fallback host).

## Struktur kode

```
lib/
  main.dart                 # init background audio + login guest
  app_deps.dart             # dependensi tunggal (api/store/player/...)
  api/asmr_api.dart         # client asmr.one (guest JWT, fallback host)
  models/work.dart          # Work, WorksPage, TrackNode
  player/player_service.dart# just_audio + antrean + sleep timer
  subtitle/subtitle.dart    # parser LRC/SRT/VTT/ASS
  subtitle/translator.dart  # Gemini JP->ID + cache terjemahan
  services/app_store.dart   # pengaturan/favorit/riwayat (lokal)
  services/download_service.dart # unduh via mediaDownloadUrl
  ui/home_page.dart         # beranda + grid + cari + mini player
  ui/detail_page.dart       # detail karya + daftar track + unduh
  ui/player_page.dart       # mini player + full player + subtitle
  ui/library_page.dart      # favorit / riwayat / unduhan
  ui/settings_page.dart     # host API, Gemini, tema, cache
test/
  subtitle_parser_test.dart # LRC/SRT/VTT/ASS
  api_test.dart             # URL + parsing JSON mock (tanpa jaringan)
  translator_cache_test.dart
```
