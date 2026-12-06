# Proxy Cloudflare Worker — Suara ASMR (tanpa VPN)

## Masalah yang diselesaikan

API asmr.one (`api.asmr-200.com` dan kawan-kawan) **tidak bisa
dijangkau langsung dari jaringan Indonesia tanpa VPN** — koneksi
ditutup sebelum data kembali, jadi APK menampilkan "Gagal memuat
katalog" walau internet menyala. APK sendiri tidak bisa "membobol"
blokir IP begitu saja: butuh server di luar Indonesia yang
meneruskan request-nya. Worker inilah server itu.

Setelah Worker aktif dan URL-nya ditempel di APK, katalog, pencarian,
detail, track, cover, subtitle, streaming, dan unduhan semuanya
jalan **tanpa VPN** — dari nol, tanpa perlu cache dulu.

## Yang dilakukan Worker ini

- Menerima request hanya untuk path `/api/*` yang dipakai aplikasi
  (`/api/works`, `/api/search/*`, `/api/work/*`, `/api/workinfo/*`,
  `/api/tracks/*`, `/api/circles/*/works`, `/api/tags/*/works`,
  `/api/vas/*/works`, `/api/cover/*`, `/api/media/stream/*`,
  `/api/media/download/*`, `/api/media/check-lrc/*`, `/api/auth/me`,
  `/api/review`). Path lain ditolak 404.
- Meneruskan method, header (`Authorization`, `Accept-Language`
  zh-CN, `Origin`/`Referer` https://asmr.one, `Range`, `Content-Type`),
  dan body ke `https://api.asmr-200.com` — kalau host itu gagal
  (error jaringan / 403 / 429 / 5xx), dicoba host berikutnya
  (`api.asmr.one`, `api.asmr-100.com`, `api.asmr-300.com`).
- Mengembalikan jawaban apa adanya, termasuk status **206 (Partial
  Content)** untuk streaming audio (header `Range` diteruskan, jadi
  seek di pemutar tetap jalan), plus header CORS supaya bisa dipanggil
  dari mana saja.
- **Tidak mencatat (log) token atau isi request apa pun.** Tidak ada
  secret/token di kode ini.

## Keamanan — baca dulu

- Worker ini meneruskan header `Authorization` (token login guest /
  token akun) ke asmr.one, karena tanpa itu streaming/download tidak
  jalan. **Jangan bagikan URL Worker-mu ke orang lain** — siapa pun
  yang tahu URL-nya bisa memakai kuota guest lewat Worker-mu.
- Deploy hanya dari kode di folder `proxy/` ini. Jangan deploy Worker
  dari kode orang lain yang tidak kamu baca.
- Jangan pakai relay CORS publik acak (misalnya corsproxy dan
  sejenisnya) sebagai pengganti Worker ini — tokenmu akan lewat
  server orang yang tidak kamu kenal.

## Cara deploy (5 menit, gratis)

### Cara 1 — Satu klik (paling gampang)

1. Buka link ini (login Cloudflare kalau diminta):
   **https://deploy.workers.cloudflare.com/?url=https://github.com/Hafiz543/asmr-player/tree/main/proxy**
2. Ikuti wizard-nya sampai Worker jadi (nama Worker bebas, misalnya
   `suara-asmr-proxy`).
3. Salin URL Worker-mu, bentuknya kira-kira:
   `https://suara-asmr-proxy.NAMA-USER.workers.dev`

### Cara 2 — Manual lewat Wrangler

```bash
npm install -g wrangler
wrangler login
cd proxy
wrangler deploy
```

URL Worker akan tampil setelah deploy selesai.

## Cara pakai di APK

1. Buka APK **Suara ASMR** → tab **Setelan** → seksi **Koneksi &
   host API** → **Proxy sendiri (tanpa VPN)**.
2. Tempel URL Worker-mu (harus `https://...`, tanpa path/query di
   belakangnya) → ketuk **Simpan proxy**.
3. Ketuk **Uji koneksi** — kalau muncul angka milidetik (misal
   `812 ms`), proxy jalan.
4. Buka tab **Katalog** — katalog harus muncul **tanpa VPN**.
   Kalau masih gagal, ketuk **Coba lagi** atau periksa URL Worker
   (buka URL itu di browser: harusnya menjawab JSON error
   `{"error":"path_not_allowed"}` untuk path root — itu TANDA
   Worker hidup, bukan rusak).
5. Untuk kembali ke jalur langsung (host api.asmr-*), ketuk **Hapus
   proxy** — atau pilih salah satu host di atasnya.

## Kalau tanpa Worker (jujur)

- **Fallback host otomatis tetap jalan:** APK mencoba ke-4 host
  api.asmr-* berurutan kalau satu gagal (koneksi error / timeout /
  403). Kalau salah satu host itu ternyata bisa dijangkau dari
  jaringanmu, katalog muncul tanpa VPN dan host itu diingat untuk
  dibuka berikutnya.
- **Tapi kalau ke-4 host diblokir** (yang terjadi di jaringan Fiz
  selama ini), katalog dari nol **tetap tidak bisa** tanpa VPN dan
  tanpa Worker — yang tampil hanya katalog yang pernah ke-cache
  + kartu error jujur + tombol "Coba lagi". Itu batas nyata, bukan
  bug: tidak ada aplikasi yang bisa memaksa server yang memblokir
  IP Indonesia untuk menerima koneksi langsung dari IP Indonesia.
  Worker di atas adalah jalan keluarnya, karena request-nya datang
  dari server Cloudflare, bukan dari IP Indonesia.

## Biaya

Cloudflare Workers punya paket gratis (free tier) yang lebih dari
cukup untuk pemakaian pribadi: 100.000 request/hari. Streaming audio
lewat Worker dihitung sebagai request biasa (bandwidth egress
gratis di paket free untuk Workers). Kalau suatu hari limit-nya
habis, yang terjadi hanya request ditolak sementara sampai reset
harian — tidak ada tagihan mendadak di paket gratis.
