# Suara ASMR

Pemutar ASMR online pribadi (Flutter) untuk asmr.one (Kikoeru), dengan
subtitle terjemahan Jepang → Indonesia.

## Fitur v0.7.0 (baru di v0.7.0, dari v0.6.0) — perbaikan 6 laporan HP

Fiz mengetes v0.5 di Infinix GT 30 Pro (VPN nyala) dan melaporkan 6
masalah. Semuanya diperbaiki di v0.7.0; akar masalahnya ditemukan lewat
uji live API + baca kode, bukan ditebak.

- **(1) Cover lambat / tidak muncul** — `coverImage` dan kartu grid /
  populer kini memakai `CachedNetworkImage` dengan `cacheKey` stabil
  `cover/<id>` (bukan URL lengkap, supaya cache tetap terpakai walau
  host API berpindah karena fallback/proxy), `memCacheWidth` sesuai
  ukuran tampil, indikator progres saat memuat, dan preload 8 cover
  pertama setelah halaman katalog dimuat. Catatan jujur: di VPN 14
  KB/s, cover ~200 KB tetap butuh belasan detik — itu kecepatan
  jaringan, bukan bug; spinner kini menunjukkan prosesnya.
- **(2) Ketuk tag/VA/circle + pencarian `$tag:`/`$va:`** — AKAR
  MASALAH: API `/api/search/$tag:被寝取/NTR` mengembalikan
  `{"works":[],"totalCount":0}` (terverifikasi live 2026-12-07),
  sedangkan endpoint ID `/api/tags/48/works` mengembalikan 2634 karya
  (termasuk RJ01707990). Sekarang ketuk pill tag/VA/circle memakai
  endpoint ID (`worksByTag` / `worksByVa` / `worksByCircle` di
  `AsmrApi`, diminta lewat `catalogRefRequest` di `AppDeps`).
  Pencarian yang diketik `$tag:xxx` / `$va:xxx` / `$circle:xxx` tidak
  lagi dikirim apa adanya — `search()` memecahnya jadi pencarian nama
  biasa + filter sisi klien (cocokkan nama tag/VA/circle), dengan
  fallback ke hasil pencarian tanpa filter kalau filternya kosong.
  Filter "Bersubtitle saja" terbukti BUKAN penyebabnya (diuji dengan
  subtitle=0 dan 1).
- **(3) Unduhan model offline (ML Kit)** — AKAR MASALAH lama:
  `downloadModels()` tanpa timeout, tanpa retry, dan menelan
  exception (`catch (_)`) — unduhan yang macet tampak "tidak bisa"
  tanpa alasan. Sekarang: cek dulu model yang sudah ada (jangan unduh
  ulang), timeout 5 menit per model, retry otomatis 1×, dan
  `lastDownloadError` berisi diagnosis yang bisa dibaca (timeout →
  saran VPN mati + koneksi cepat; server Google tak terjangkau → coba
  tanpa VPN; Play Services bermasalah → perbarui Play Services;
  penyimpanan penuh). Ditampilkan di Pengaturan + SnackBar.
  Catatan jujur: model diunduh dari server Google lewat Play Services;
  kalau Play Services rusak / Google diblokir total di jaringan itu,
  tidak ada kode yang bisa memaksanya — Gemini tetap jadi jalan lain.
- **(4) Judul track diterjemahkan** — opsi baru "Terjemahkan judul
  track" di Pengaturan (default NYALA, ikut backup JSON). Judul
  diterjemahkan lewat mesin yang sama dengan subtitle (Gemini kalau ada
  kunci, kalau tidak ML Kit offline kalau modelnya siap), di-cache per
  teks di `translationCache` (sekali saja), tampil sebagai judul utama
  di halaman detail + full player, dengan judul asli Jepang sebagai
  sub-baris kecil di bawahnya. Kode RJ / ekstensi file tidak
  diterjemahkan.
- **(5) Menu utama ala ArchiveTune** — bar pill atas diganti Material
  3 `NavigationBar` bawah (Katalog, Favorit, Playlist, Riwayat,
  Unduhan); Setelan dari drawer / ikon ⚙. Mini player tetap mengambang
  DI ATAS bottom nav. Header biru Kikoeru + drawer tidak berubah.
- **(6) Pemutaran tidak bunyi + geser ke bawah** — AKAR MASALAH:
  `main()` v0.3–v0.5 menjalankan `JustAudioBackground.init()`
  fire-and-forget lalu langsung membuat `AudioPlayer()`; padahal init
  menukar platform ke plugin background, jadi player yang dibuat
  sebelum penukaran selesai terikat ke platform yang salah. Ditambah
  `_playCurrent` lama mencoba SATU URL tanpa try/catch — gagal = diam
  di 0:00. URL stream sendiri SEHAT (terverifikasi live: `mediaStreamUrl`
  CDN HTTP 200 audio/mpeg + Range 206; URL API 302 ke CDN dengan
  `?verify=...`). Perbaikan: `main()` menunggu init dengan timeout
  keras 5 detik sebelum membuat player; `PlayerService` kini mencoba
  berurutan: file lokal → kandidat stream (CDN langsung, lalu URL API)
  → login guest ulang + ulangi kandidat → unduh-dulu-lalu-putar;
  kalau semua gagal, `playbackError` tampil dengan alasan + tombol
  "Coba lagi" (tombol play saat error = retry). Semua pemanggil
  memakai `AppDeps.playItems` / `playNext` / `playPrevious` supaya
  tidak ada jalur lama yang tertinggal. Full player bisa ditutup
  dengan menggeser ke bawah (>120px dari posisi paling atas, ala
  ArchiveTune) selain tombol chevron; tidak mengganggu slider seek
  maupun scroll daftar cue.

## Fitur v0.6.0 (baru di v0.6.0, dari v0.5.0) — katalog tanpa VPN

> Fiz menyetujui ("Boleh", 2026-12-07): APK harus bisa memuat katalog
> dari nol **tanpa VPN**, bukan cuma dari cache. Sebelum v0.6.0,
> tanpa VPN katalog selalu gagal ("Gagal memuat katalog") karena
> semua host api.asmr-* diblokir dari IP Indonesia — dan `_withFallback`
> lama hanya mencoba host pertama lalu langsung menyerah.

- **(a) Fallback host otomatis** — `getWorks` / `search` / detail /
  track kini mencoba **ke-4 host** berurutan (host saat ini dulu, lalu
  `api.asmr.one`, `api.asmr-100.com`, `api.asmr-300.com`) kalau gagalnya
  connection error / timeout / 403 / 429 / 5xx. 404 tidak memicu pindah
  host. Host yang berhasil diingat (`working_host` di AppStore) dan
  dipakai sebagai kandidat pertama di startup berikutnya. Batas waktu
  per host tetap connect 8 dtk / receive 20 dtk, jadi worst case
  katalog ≈ 4 × 8 dtk untuk host yang tidak terjangkau. 401 tetap
  ditangani dengan login guest ulang sekali di host yang sama.
- **(b) Proxy Cloudflare Worker sendiri** — folder `proxy/` di repo ini
  berisi `worker.js` (+ `wrangler.toml` + `proxy/README.md`): Worker
  minimal yang meneruskan hanya path `/api/*` yang dipakai aplikasi ke
  `api.asmr-200.com` (fallback ke host lain kalau 403/429/5xx/error),
  meneruskan header `Authorization` (token guest JWT), `Accept-Language`
  zh-CN, `Origin`/`Referer` asmr.one, dan `Range` (streaming 206
  diteruskan apa adanya supaya seek jalan), plus CORS. Worker **tidak
  mencatat token atau isi request apa pun** dan tidak menyimpan secret.
  Deploy: satu klik lewat
  https://deploy.workers.cloudflare.com/?url=https://github.com/Hafiz543/asmr-player/tree/main/proxy
  (akun Cloudflare gratis, ±5 menit) atau `wrangler deploy` manual.
  Lalu di APK: Setelan → Koneksi & host API → **Proxy sendiri (tanpa
  VPN)** → tempel URL Worker → Simpan proxy. Semua panggilan API
  (katalog, search, detail, track, cover, subtitle, stream, download,
  login guest) lalu lewat Worker itu. **Hanya pakai Worker yang kamu
  deploy sendiri — jangan tempel URL relay publik acak** (tokenmu akan
  lewat server orang tak dikenal; audit keamanan sebelumnya menghapus
  corsproxy.link karena alasan yang sama). Tombol **Hapus proxy**
  (atau pilih salah satu host) mengembalikan jalur langsung.
  **Uji koneksi** ikut menguji proxy kalau proxy sedang aktif
  (menampilkan latensi atau "gagal").
- **(c) Jujur soal batasnya** — sampai Worker di-deploy, katalog dari
  nol tanpa VPN **tetap akan gagal** kalau ke-4 host diblokir dari IP
  Indonesia: APK tidak bisa memaksa server yang memblokir IP Indonesia
  untuk menerima koneksi langsung dari IP Indonesia. Worker di atas
  adalah jalan keluarnya, karena request-nya datang dari server
  Cloudflare, bukan dari IP Indonesia. Yang tampil tanpa Worker tetap
  katalog yang pernah ke-cache + kartu error jujur + tombol "Coba lagi".
- **(d) Cache offline tetap jalan seperti sebelumnya** — katalog
  terakhir tersimpan tetap tampil tanpa internet/VPN, Favorit /
  Riwayat / Unduhan / Pengaturan tetap bisa dibuka, file unduhan tetap
  bisa diputar offline. Startup offline-first v0.5 tidak diubah.
- Detail/tracks tidak lagi menunggu login guest dulu (seperti katalog
  sejak v0.3.0): request dicoba tanpa token, 401 baru memicu login +
  ulang — jadi detail ikut kena fallback ke-4 host.
- URL proxy ikut diekspor/dipulihkan di backup JSON `suara-asmr` v1
  (bukan rahasia — itu URL Worker milik user sendiri); token akun
  tetap TIDAK ikut diekspor.

## Fitur v0.5.0 (baru di v0.5.0, dari v0.4.0)

> **Proyek pribadi saja.** Bukan aplikasi resmi asmr.one — UI/UX-nya
> hanya terinspirasi gaya pemutar musik modern (mini player, full
> player, lirik live sinkron). Dibangun dari nol, bukan fork.
> Jangan dipublikasikan ke Google Play Store (konten dewasa R18).
> Bagikan APK hanya via sideload. Dukung kreator aslinya dengan membeli
> karya di DLsite kalau memungkinkan.
>
> Repo ini dibuat **publik** oleh Fiz pada 2026-12-06 supaya Cek
> Pembaruan bisa jalan tanpa login (sebelumnya private).

## Fitur v0.5.0 (baru di v0.5.0, dari v0.4.0)

> **Koreksi target:** v0.4.0 meniru *web Suara ASMR Server* (buatan
> sendiri, gelap + pink) — itu target yang SALAH. v0.5.0 meniru **situs
> asli asmr.one ("ASMR Online", Kikoeru)** yang diverifikasi langsung
> 2026-12-07: tema TERANG, header biru, drawer kiri.

- **Tema terang ala asmr.one** — latar abu sangat muda (`#f5f5f7`),
  kartu putih, header biru terang (`#2196f3`), teks hitam, teks
  sekunder abu-abu, tombol biru/cyan/hijau/abu-abu gelap, pill tag
  abu-abu muda, pill VA hijau & oranye. Font Sora tetap dibundel
  base64 di kode (file `.ttf` tidak bisa di-push lewat API).
- **Header biru "Kikoeru"** — tombol hamburger "Menu" di kiri, ikon
  search + pemilih "Lang" di kanan. Ketuk search membuka field teks
  putih + link "Advanced search" (`$tag:` / `$circle:` / `$va:`).
- **Drawer kiri** — Library, My Favourites, Playlists, Circles, Tags,
  VAs, Random Play, Sleep Mode, Dark Mode (DISABLED, seperti di situs),
  About, Settings, Sign up / Login. Circles/Tags/VAs membuka dialog
  telusur (ketik nama atau ketuk chip dari katalog tersimpan).
  Bar 6 tab pill tetap ada di bawah header supaya Riwayat & Unduhan
  tetap bisa dibuka.
- **Popular works >** — baris horizontal (kartu: cover, judul, tag,
  nama VA — tanpa bintang/harga, seperti situs) dari karya paling
  laris. **All works(62978)** — 20 / halaman.
- **Sort dropdown 13 opsi situs** — Release date descending, Newest,
  My rating descending, Release date ascending, Sales count descending,
  Price ascending/descending, Rating descending, Review count
  descending, RJ code descending/ascending, SFW only, Random. 5 opsi
  didukung parameter API; sisanya diurutkan/disaring client-side dari
  halaman yang diambil (tidak mengarang nilai). **Paginasi bernomor**
  "1 2 … 3149" + Next Page. **Tampilan grid / list / compact**.
- **Pemilih bahasa (Lang)** — Indonesia (default), English, 中文,
  日本語 untuk label utama (katalog, tab, tombol); kunci yang belum
  diterjemahkan jatuh kembali ke English. Setelan/Player tetap
  Indonesia untuk sementara.
- **Kartu karya ala asmr.one** — label RJ kiri atas cover, tombol "+"
  tambah-ke-playlist kanan atas, tanggal rilis kanan bawah; di bawah
  cover: judul 2 baris, circle abu-abu, 5 bintang + rating
  ("4.92 (24)"), harga + penjualan ("1320 JPY Sales: 362"), badge
  "Multi Lang." + link DLsite, pill tag abu-abu, pill VA hijau/oranye.
  Ketuk tag/VA = cari tag/VA itu. Durasi TIDAK ditampilkan di kartu
  karena API list tidak memberikannya (jangan mengarang).
- **Detail karya ala asmr.one** — cover kiri + info kanan, baris meta
  (5 bintang, "0 (0)", ikon komentar "(0)", total durasi kalau API
  memberikannya, link DLsite), harga MERAH + "Sales: N", badge
  "Multi Lang." + link "日本語 / 繁體中文", pill tag + tombol "+" biru,
  pill VA. Baris aksi: ADD TO PLAYLIST (biru), PROGRESS (biru,
  dropdown: lanjutkan dari posisi tersimpan / mulai dari awal),
  WRITE A REVIEW (cyan, buka halaman work), DOWNLOAD (hijau, unduh
  semua), FEEDBACK (abu-abu gelap). File browser: breadcrumb
  "ROOT / WAV", "All files", folder "nama — N items, durasi", baris
  track selang-seling putih/abu-abu dengan tombol play bundar BIRU +
  durasi di bawah nama file, file subtitle `.vtt` berikon dokumen
  biru. Tidak ada seksi deskripsi/review/related (situs pun tidak ada).
- **PERBAIKAN REGRESI tanpa VPN (penyebab v0.4):** `await
  loadSoraFonts()` sebelum `runApp()` dihapus — FontLoader.load()
  menggantung di HP Fiz dan menahan frame pertama (gejala sama seperti
  splash nyangkut v0.1/v0.2). Sekarang font dimuat fire-and-forget
  dengan timeout keras 2 detik (juga di dalam `loadSoraFonts`), audio
  background tetap fire-and-forget, dan SATU-SATUNYA yang di-await
  sebelum `runApp` adalah `AppStore.load()` (SharedPreferences lokal)
  dengan timeout 3 detik + satu retry; kalau dua-duanya gagal, aplikasi
  tetap dibuka ke layar error jujur + tombol "Coba lagi" — bukan splash
  nyangkut. Home langsung me-render shell terang (header biru, menu,
  search, sort, Popular + All works) dengan skeleton + kartu error +
  "Coba lagi" walau tanpa internet/VPN dan tanpa cache sama sekali.
- Semua yang dijaga dari v0.4 tetap ada: terjemahan offline ML Kit,
  Cek Pembaruan, backup JSON `suara-asmr` v1 (token tidak ikut
  diekspor), tab Unduhan (file tersimpan, putar offline), playlist /
  riwayat / favorit, trim, sleep timer, kecepatan.

Yang TIDAK bisa 100% sama dengan asmr.one (jujur): durasi track hanya
tampil kalau API memberikannya (field `duration` di node track —
sejauh ini tidak terlihat di respons list, jadi kartu/detail umumnya
tidak menampilkan durasi); "My rating" hanya terurut kalau user sudah
login dan API mengembalikan `userRating`; halaman protest situs
("remember, no english") TIDAK ditiru — itu perilaku situs sendiri,
bukan UI; unduh potongan WAV hanya bisa dari file WAV yang sudah
diunduh (Dart tidak bisa decode MP3/M4A ke PCM); nama akun hanya
tampil kalau server mengembalikannya; badge SUB / "Multi Lang." hanya
kalau karya diketahui ber-subtitle.

## Fitur v0.4.0 (baru di v0.4.0, dari v0.3.0)

- **Tampilan APK kini mirip web Suara ASMR Server ("beneran mirip 100%"
  sebisa mungkin di Flutter)** — token desain web dipakai 1:1:
  gelap saja (`#131016` / `#1e1822` / `#282030`, aksen `#ff5d73`),
  font **Sora** untuk judul (dibundel sebagai base64 di
  `lib/ui/sora_font.dart` supaya tetap offline — file `.ttf` tidak bisa
  di-push ke GitHub lewat API, jadi tidak dideklarasikan di pubspec),
  semua kontrol pill, tanpa AppBar judul, tanpa bottom navigation bar.
- **6 tab pill di atas (wrap 2 baris di HP): Katalog, Favorit, Playlist,
  Riwayat, Unduhan, Setelan.** Katalog: search bar sticky + tombol
  "Cari", sort Terbaru/Rilis/Paling laris/Rating, toggle "Bersubtitle
  saja", hitungan "62.978 work", grid 2 kolom, tombol "Muat lagi"
  (20 work per halaman). Kartu karya: badge SUB, badge RJ, tombol hati,
  judul 2 baris, circle, "<n> unduhan · ★ rating".
- **Detail karya ala web**: bar "‹ Kembali", cover 128/176px, chip RJ /
  Bersubtitle / Rilis / unduhan / rating / harga, "Pengisi suara: ...",
  tombol favorit pill, "Putar semua" + "Unduh semua" (dengan status
  "Mengunduh track X dari N…" yang hilang setelah 5 detik), daftar track
  per folder, tombol + untuk tambah ke playlist, file non-audio
  (subtitle berlabel "Subtitle").
- **Mini player baru**: progress bar aksen di tepi atas, baris subtitle
  aktif sebagai baris kedua, sisa sleep timer, tombol play 44px pink,
  X untuk berhenti total.
- **Full player baru**: tutup chevron-down, "♪ RJxxxxxxxx", cover 320px
  radius 24, slider custom (track 6px, thumb putih 18px), transport
  prev/play 64px/next (redup di ujung antrean), pill kecepatan siklus
  0.5x–2x, "Unduh", "Potong", sleep timer Mati/15/30/60 mnt +
  "Berhenti dalam mm:ss", subtitle Mati/Asli/Indonesia + tombol
  "Terjemahkan", daftar cue max 288px dengan auto-scroll ke baris aktif
  dan ketuk untuk loncat, footer "Track n dari total".
- **Panel Potong audio**: slider + kolom mm:ss untuk Mulai/Akhir
  (langkah 0,5 dtk, validasi akhir ≥ mulai + 0,5 dtk), checkbox loop,
  "Putar potongan" (segmen diputar dari audio yang sudah dimuat,
  diulang kalau loop), "Unduh potongan (WAV)" dan "Matikan potongan".
- **Playlist (baru di APK)**: buat playlist, detail playlist (putar
  semua berurutan, ganti nama, hapus dengan konfirmasi), tambah track
  dari detail lewat bottom sheet (tutup otomatis ~450 ms setelah
  ditambah).
- **Riwayat (baru, posisi tersimpan)**: maks 40 entri, progress bar,
  meta "posisi / durasi · tanggal", tombol resume (lanjut dari posisi
  tersimpan; kalau file sudah diunduh, resume jalan offline tanpa
  internet), hapus per entri / hapus semua.
- **Tab Unduhan (baru, fitur APK yang tidak ada di web)**: daftar file
  yang tersimpan di HP, total ukuran penyimpanan, putar offline,
  hapus per item.
- **Setelan ala web (5 seksi + Pembaruan aplikasi)**: Subtitle (font
  80–160% + preview, offset ±2000 ms, dua bahasa), Terjemahan Gemini
  (kunci + mode Otomatis/Offline/Gemini + unduh model offline + hapus
  cache), Koneksi & host API (Otomatis + 4 host dengan latensi "· n ms"
  setelah Uji koneksi), Akun asmr.one (tempel token sesi, status
  terhubung), Backup data (ekspor/impor JSON `suara-asmr` v1 — token
  akun TIDAK ikut diekspor; ekspor menyimpan file
  `suara-asmr-backup-yyyy-mm-dd.json` di folder dokumen app + menyalin
  JSON ke clipboard; impor lewat tempel JSON). **Cek Pembaruan tetap
  ada** (seksi ke-6). Tidak ada mode terang.
- Semua yang dijaga dari v0.3.0 tetap ada: startup offline-first (home
  langsung terbuka, katalog tersimpan ditampilkan offline), terjemahan
  offline ML Kit, cache terjemahan, backup JSON.

Yang TIDAK bisa 100% sama dengan web (jujur): unduh potongan WAV hanya
bisa dibuat dari file WAV yang sudah diunduh — Dart murni tidak bisa
mengubah MP3/M4A menjadi WAV di HP (tombolnya menampilkan alasan ini,
bukan gagal diam-diam); "Terhubung sebagai <nama>" menampilkan nama
hanya kalau server mengembalikannya, kalau tidak tampil "Token
tersimpan, tapi sesi tidak aktif lagi" / "Terhubung (nama tidak
diketahui)"; badge SUB di kartu hanya muncul kalau karya diketahui
ber-subtitle (filter subtitle / field API), bukan ditebak; font Sora
adalah file TTF asli Google Fonts yang dibundel sebagai base64 di kode,
bukan file `.ttf` di repo (file biner tidak bisa di-push lewat API).

## Fitur v0.3.0 (baru di v0.3.0, dari v0.2.0)

- **Offline-first / langsung terbuka tanpa internet** — aplikasi tidak
  lagi nyangkut di splash screen saat dibuka:
  - Beranda langsung tampil. Katalog terakhir yang berhasil dimuat
    disimpan lokal dan ditampilkan saat dibuka tanpa internet, dengan
    banner "Mode offline — menampilkan data tersimpan" + alasan
    gagalnya + tombol **"Coba lagi"**. Tidak ada retry otomatis.
  - Login guest jalan di latar belakang (maks 2 host x 8 dtk, tidak
    pernah memblokir UI, tidak pernah throw). Katalog (`/api/works`,
    `/api/search`) tidak menunggu login — endpoint itu mengembalikan
    JSON tanpa token (terverifikasi live).
  - Saat pertama kali memuat dan belum ada data tersimpan: skeleton
    grid + teks "Memuat katalog...", bukan layar hitam / spinner polos.
  - Favorit, Riwayat, Playlist, Pengaturan, dan tab Unduhan semuanya
    bisa dibuka offline; unduhan yang sudah tersimpan bisa diputar
    offline. Hanya muat ulang katalog / cari / streaming yang butuh
    internet, dan kalau gagal pesannya jelas + ada tombol coba lagi.
  - Timeout API dipendekkan (connect 8 dtk, receive 20 dtk) supaya
    kegagalan gagal cepat, bukan 20-60 dtk per host.
- **Cek Pembaruan** tetap ada (lihat di bawah); repo sekarang publik,
  jadi `version.json` bisa dibaca tanpa login.
- Semua fitur v0.2.0 tetap ada (di bawah).

## Fitur v0.2.0 (baru di v0.2.0, dari v0.1.0)

- **Terjemahan offline (ML Kit)** — lihat di bawah (mode Offline).
- **Cek Pembaruan** (Pengaturan → "Pembaruan aplikasi"): tombol
  "Cek Pembaruan" mengecek versi terbaru dari GitHub, menampilkan
  versi saat ini (`0.2.0+2`), changelog, dan tombol "Buka halaman
  unduhan" kalau ada update. Lihat bagian "Cek Pembaruan" di bawah.
- Semua fitur v0.1.0 tetap ada (di bawah).

## Fitur v0.1.0

- **Beranda**: grid cover, infinite scroll, urutan Terbaru / Rilis /
  Terpopuler / Rating, filter "Ada subtitle", cari kata kunci / kode RJ /
  circle / VA (mendukung sintaks `$tag:`, `$circle:`, `$va:`).
- **Detail karya**: cover besar, metadata (circle, VA, tag, rilis, rating,
  jumlah unduh), pohon track per folder, ketuk track untuk memutar,
  favorit, unduh per track / semua track.
- **Player**: `just_audio` polos (v0.9.2 — `just_audio_background`
  dilepas karena melempar "single player instance" di HP Fiz di
  v0.8.4/v0.9.0/v0.9.1; putar di background/notifikasi nonaktif
  sementara, audio berhenti kalau aplikasi diminimize), mini player
  bawah (ketuk untuk buka full player), full player cover besar,
  slider, prev/next, antrean, kecepatan 0.5x–2x, sleep timer
  15/30/60 menit.
- **Subtitle**: tampil live sinkron dengan audio, ketuk baris untuk loncat,
  parser `.lrc` / `.srt` / `.vtt` / `.ass` (hanya teks + timestamp),
  ukuran font dan geser waktu bisa diatur.
- **Terjemahan**: Jepang → Bahasa Indonesia, tiga mode (Pengaturan →
  "Mode terjemahan"):
  - **Otomatis** (default): Gemini kalau ada kunci, kalau tidak ada
    kunci pakai Offline.
  - **Offline (ML Kit)**: terjemahan on-device di HP, tanpa kunci API
    dan tanpa internet saat menerjemahkan. Model Jepang + Indonesia
    diunduh sekali dari server Google (Pengaturan → "Unduh model
    offline", puluhan MB per bahasa, memakai data seluler kalau tidak
    ada Wi-Fi; butuh internet/VPN saat mengunduh).
  - **Gemini**: lewat Gemini API (kunci milik user, gratis).
    Batch 20 baris + 3 baris konteks, prefetch, cache lokal per
    teks+konteks supaya tidak translate ulang.
  - Jujur soal kualitas: Offline lebih literal dan kurang natural
    dibanding Gemini, karena ML Kit menerjemahkan per baris tanpa
    konteks baris tetangga. Kalau model belum diunduh, subtitle tampil
    Jepang dulu + ada petunjuk unduh model, tidak crash.
- **Unduhan / cache**: unduh track/karya lewat URL media asmr.one
  (pakai token guest yang sama dengan streaming — tidak perlu buka
  halaman download web), putar offline dari tab Unduhan.
- **Perpustakaan**: Favorit, Riwayat (lokal), Unduhan.
- **Pengaturan**: pilih host API, uji koneksi + login guest, kunci Gemini,
  mode terjemahan (Otomatis / Offline / Gemini), unduh model offline,
  on/off terjemahan, ukuran font subtitle, tema gelap/terang, hapus cache,
  **Cek Pembaruan** (lihat di atas).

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

## Cek Pembaruan (v0.2.0)

Aplikasi mengecek versi terbaru dari GitHub saat user menekan
**Pengaturan → "Cek Pembaruan"** (tidak jalan otomatis saat startup —
cek ini tidak memblokir katalog). Urutan sumber:

1. **`version.json`** — file indeks versi di root repo
   (`raw.githubusercontent.com/Hafiz543/asmr-player/main/version.json`),
   berisi `version`, `build`, `changelog`, `apk_artifact_name`, `repo`.
   Ini cara yang diminta Fiz ("kayak index html"). Setiap rilis baru,
   perbarui file ini (versi + build + changelog) **sebelum** push —
   nilainya harus sama dengan `version:` di `pubspec.yaml` dan
   konstanta `kAppVersion` / `kAppBuildNumber` di
   `lib/services/update_checker.dart`.
2. **GitHub Releases API** (`/releases/latest`) sebagai fallback —
   parse `tag_name` (mis. `v0.2.0`) dan `html_url`.

Perbandingan versi numerik (0.10.0 > 0.9.9), build ikut dibandingkan
kalau versinya sama. Timeout 10 detik per sumber. Hasilnya tiga macam:
sudah terbaru / ada update (dengan changelog + tombol "Buka halaman
unduhan") / tidak bisa dicek (dengan alasan jujur, tanpa mengklaim
ada update).

**Catatan repo — sekarang publik:** repo ini dibuat publik oleh Fiz
pada 2026-12-06 (sebelumnya private) supaya Cek Pembaruan bisa jalan —
raw GitHub dan Releases API sekarang bisa dibaca tanpa login
(terverifikasi: `version.json` bisa diakses publik). Aplikasi tetap
**tidak menyematkan token GitHub apa pun** di APK. Kalau suatu saat
repo dikembalikan ke private dan kedua sumber 404, aplikasi bilang
apa adanya ("repo private, buka GitHub manual") dan tombol
"Buka halaman unduhan" / "Buka tab Actions (artifact APK)" membuka
browser — di sana Fiz sudah login GitHub, jadi dia mengunduh artifact
`asmr-player-release-apk` dari tab Actions seperti biasa. Unduhan
otomatis di dalam aplikasi tetap **tidak bisa** (APK sideload).

## Kunci Gemini (untuk terjemahan)

1. Buka Google AI Studio, buat kunci API gratis.
2. Di aplikasi: Pengaturan → "Kunci API Gemini" → tempel kunci.
3. Kunci hanya tersimpan di HP (SharedPreferences), tidak dikirim ke
   mana pun selain `generativelanguage.googleapis.com`.

## Terjemahan offline (ML Kit, tanpa kunci API)

1. Di aplikasi: Pengaturan → "Mode terjemahan" → pilih **Offline**
   (atau **Otomatis** tanpa kunci Gemini — otomatis pakai Offline).
2. Ketuk **"Unduh model di latar belakang"** dan biarkan berjalan —
   boleh keluar dari Pengaturan, unduhan tetap jalan. Status
   menampilkan langkah + waktu berlalu (ML Kit tidak memberi
   progres persen/MB). Unduhan butuh internet — pakai VPN kalau
   gagal (model diunduh dari server Google, bukan dari asmr.one).
   Ukuran ~30 MB per bahasa; di VPN 2–15 KB/s bisa berjam-jam —
   unduhan ini tanpa batas waktu dan dilanjutkan otomatis kalau
   aplikasi ditutup lalu dibuka lagi. Unduhan memakai data
   seluler kalau tidak ada Wi-Fi.
3. Putar karya ber-subtitle seperti biasa — terjemahan jalan di HP,
   tanpa internet dan tanpa kunci API.
4. Kalau model belum diunduh, subtitle tampil Jepang dulu dan ada
   petunjuk unduh model di halaman player.
5. Kualitas: hasil Offline lebih literal / kaku dibanding Gemini
   (ML Kit menerjemahkan per baris tanpa konteks). Terjemahan Offline
   juga masuk cache lokal yang sama, tapi dipisah dengan awalan
   `offline|` supaya tidak tercampur hasil Gemini.

### v0.8.0 — kenapa unduhan dulu tidak pernah jalan

Gejala di HP Fiz: menekan "Unduh model" tidak memulai apa-apa
("bahkan jalan pun enggak"), dengan error
`MissingPluginException (No implementation found for method
nlp#manageLanguageModelModels on channel
google_mlkit_on_device_translator)`. Itu BUKAN jaringan/VPN/
kecepatan — plugin pihak ketiga `google_mlkit_translation`
gagal terdaftar di build release: konstruktor handler-nya
(`TextTranslator`) langsung membuat `GenericModelManager()` →
`RemoteModelManager.getInstance()`, dan kalau itu melempar saat
registrasi, `GeneratedPluginRegistrant` menelan exception-nya
(try/catch + Log saja) sehingga channel tidak punya handler.
Perbaikan v0.8.0: ML Kit dipakai LANGSUNG lewat plugin native
milik aplikasi sendiri (`SuaraAsmrTranslatorPlugin.kt`, channel
`suara_asmr_translator`) — registrasi hanya membuat MethodChannel,
tidak menyentuh ML Kit, jadi tidak bisa gagal diam-diam. Pengaturan
menampilkan hasil self-test registrasi (`ping`) dan membedakan
error registrasi dari gagal jaringan.

### Model manual (Bergamot / Firefox Translations, v0.8.0)

Model ML Kit TIDAK bisa diunduh manual (Google tidak
mempublikasikan file-nya). Alternatifnya: model Mozilla Firefox
Translations — file-nya bebas diunduh sebagai .gz dari registry
Mozilla, dijalankan di HP lewat plugin `mariannmt_wrapper`
(Bergamot/Marian). Alurnya Jepang/Cina → Inggris → Indonesia (pivot,
karena tidak ada model ja→id atau zh→id langsung).

1. Unduh ke-9 file .gz ini (total ~90 MB) — boleh diunduh di
   laptop/PC lalu dipindah ke HP lewat kabel:
   - Jepang→Inggris ("base-memory", Release Android):
     `.../models/ja-en/cjk_retrain_base-memory_NLRJLD_pQFyrvgKtbie2nA/exported/model.jaen.intgemm.alphas.bin.gz` (~32,6 MB),
     `.../vocab.jaen.spm.gz`, `.../lex.50.50.jaen.s2t.bin.gz`
     (base: `https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/`)
   - Cina→Inggris ("base-memory", Release Android, v0.9.0 — fallback
     judul Cina):
     `.../models/zh-en/cjk_retrain_base-memory_cNY_yaJCStGwnTeXgW8A5w/exported/model.zhen.intgemm.alphas.bin.gz` (~44,0 MB uncompressed),
     `.../vocab.zhen.spm.gz`, `.../lex.50.50.zhen.s2t.bin.gz`
   - Inggris→Indonesia ("tiny", Release):
     `.../models/en-id/spring-2024_bbjDBFoDTNGSUo2if3ET_A/exported/model.enid.intgemm.alphas.bin.gz` (~12,5 MB),
     `.../vocab.enid.spm.gz`, `.../lex.50.50.enid.s2t.bin.gz`
   (Daftar lengkap + URL persis ada di Pengaturan → "Model manual
   (Bergamot)"; registry: `.../db/models.json`.)
2. Di aplikasi: Pengaturan → "Model manual (Bergamot)" → "Pilih
   file model (.gz)" → pilih ke-9 file sekaligus. Aplikasi
   men-decompress dan menyimpannya ke penyimpanan aplikasi.
3. Kalau model ML Kit belum siap tapi model Bergamot lengkap,
   terjemahan offline otomatis memakai Bergamot. Tombol "Uji
   terjemahan" menerjemahkan contoh `こんにちは、元気ですか？`.
   Model Mozilla berlisensi MPL-2.0.

Paket yang dipakai: ML Kit `com.google.mlkit:translate:17.0.3`
langsung (bukan lewat plugin pihak ketiga) + `mariannmt_wrapper`
1.0.4 + `file_picker` 13.5.0. Butuh Flutter >=3.44, Android
compileSdk 36 / AGP 9.1 — sudah dipenuhi proyek ini
(Flutter 3.47.9, AGP 9.1.0).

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

## GitHub Actions (repo publik sejak 2026-12-06)

1. Repo GitHub `Hafiz543/asmr-player` — dibuat publik oleh Fiz pada
   2026-12-06 supaya Cek Pembaruan bisa jalan tanpa login.
2. Push kode ini ke repo itu **lewat web / git** (jangan lewat API untuk
   file workflow — GitHub menolak file `.github/workflows/` lewat API).
3. Workflow `build-apk.yml` jalan otomatis tiap push ke `main`:
   setup Java 17 → Flutter 3.47.9 → `flutter pub get` → `flutter analyze`
   → `flutter test` → `flutter build apk --release` → upload artifact.
4. Unduh APK dari tab Actions → artifact `asmr-player-release-apk`,
   lalu install di HP (sideload, izinkan "install dari sumber tak dikenal").

## Yang belum terverifikasi (perlu tes di HP)

- **Offline-first v0.3.0 (penting):** buka aplikasi (a) tanpa internet
  sama sekali — Beranda harus langsung tampil (katalog tersimpan kalau
  pernah berhasil dimuat, kalau belum pernah: skeleton lalu kartu error
  + "Coba lagi"), (b) VPN mati — sama seperti (a) + banner offline,
  (c) VPN nyala — katalog baru harus muncul dan banner offline hilang.
  Juga: Favorit / Riwayat / Unduhan harus bisa dibuka di semua kasus.
- Streaming dari jaringan Indonesia (blokir region / kecepatan guest).
- Sinkron subtitle di HP fisik, terjemahan dengan kunci Gemini asli.
- Unduh model ML Kit + terjemahan offline di HP fisik (ukuran model,
  kecepatan unduh lewat VPN/data seluler, kualitas hasil offline).
- Cek Pembaruan di HP fisik (repo sekarang publik — harusnya hasil
  "Sudah versi terbaru" untuk 0.3.0+3; tombol buka GitHub harus jalan
  kalau ada update).
- Background playback + notifikasi, unduh offline, sleep timer.
- **Tanpa VPN v0.6.0 (penting):** (1) tanpa Worker: katalog dari nol
  tanpa VPN — apakah ada host yang lolos fallback ke-4 host, atau
  tetap kartu error; (2) dengan Worker: deploy dari `proxy/`, tempel
  URL di Setelan → Proxy, Uji koneksi, lalu katalog/search/detail/
  streaming/unduhan tanpa VPN; (3) mode pesawat setelah katalog
  pernah dimuat — cache tetap tampil.

## Struktur kode

```
lib/
  main.dart                 # login guest + PlayerService (tanpa init background, v0.9.2)
  app_deps.dart             # dependensi tunggal (api/store/player/...)
  api/asmr_api.dart         # client asmr.one (guest JWT, fallback host)
  models/work.dart          # Work, WorksPage, TrackNode
  player/player_service.dart# just_audio + antrean + sleep timer
  subtitle/subtitle.dart    # parser LRC/SRT/VTT/ASS
  subtitle/translator.dart  # Gemini JP->ID + cache terjemahan
  subtitle/offline_translator.dart # ML Kit offline JP->ID + mode
  services/app_store.dart   # pengaturan/favorit/riwayat (lokal)
  services/download_service.dart # unduh via mediaDownloadUrl
  services/update_checker.dart   # Cek Pembaruan via version.json/Releases
version.json                # indeks versi untuk Cek Pembaruan
proxy/worker.js             # Cloudflare Worker (proxy tanpa VPN)
proxy/README.md             # cara deploy Worker + pakai di APK
proxy/wrangler.toml         # konfigurasi deploy manual (wrangler)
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
