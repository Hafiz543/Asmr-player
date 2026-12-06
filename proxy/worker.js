// Proxy Cloudflare Worker untuk Suara ASMR (v0.6.0).
//
// Kenapa perlu proxy: API asmr.one (api.asmr-200.com dkk.) tidak bisa
// dijangkau langsung dari IP Indonesia tanpa VPN — koneksi ditutup
// sebelum data apa pun kembali. Cloudflare Worker berjalan di server
// Cloudflare (di luar Indonesia), jadi dari Worker-lah API itu bisa
// dijangkau, lalu hasilnya diteruskan ke HP.
//
// CARA PAKAI (ringkas — lengkapnya di proxy/README.md):
//   1. Deploy file ini ke Cloudflare Workers (gratis).
//   2. Salin URL Worker-mu, misal
//      https://suara-asmr-xxx.username.workers.dev
//   3. Di APK: Setelan -> Koneksi & host API -> Proxy sendiri,
//      tempel URL itu -> Simpan proxy.
//
// KEAMANAN — baca sebelum deploy:
//   - Worker ini HANYA meneruskan request ke host api.asmr-*.com dan
//     HANYA path /api/* yang dipakai aplikasi. Path lain -> 404.
//   - Token login guest (header Authorization: Bearer ...) DITERUSKAN
//     ke upstream, karena tanpanya streaming/download tidak jalan.
//     Karena itu JANGAN bagikan URL Worker-mu ke orang lain, dan
//     JANGAN deploy Worker ini dari kode orang lain yang tidak kamu
//     baca. Tidak ada relay publik acak yang boleh dipakai.
//   - Worker ini TIDAK mencatat (log) header Authorization, token,
//     atau isi body apa pun. Jangan tambahkan logging sendiri.
//   - Tidak ada secret/token apa pun yang disimpan di kode ini.

// Host upstream asmr.one, dicoba berurutan kalau yang sebelumnya
// gagal (error jaringan / 403 / 429 / 5xx).
const UPSTREAM_HOSTS = [
  'https://api.asmr-200.com',
  'https://api.asmr.one',
  'https://api.asmr-100.com',
  'https://api.asmr-300.com',
];

// Path /api/* yang boleh diteruskan (yang dipakai aplikasi).
// '/api/auth/me' dan '/api/review' harus cocok persis; sisanya prefix.
const ALLOWED_EXACT = ['/api/auth/me', '/api/review', '/api/works'];
const ALLOWED_PREFIXES = [
  '/api/search/',
  '/api/work/',
  '/api/workinfo/',
  '/api/tracks/',
  '/api/circles/',
  '/api/tags/',
  '/api/vas/',
  '/api/cover/',
  '/api/media/stream/',
  '/api/media/download/',
  '/api/media/check-lrc/',
];

function isAllowedPath(pathname) {
  if (ALLOWED_EXACT.includes(pathname)) return true;
  return ALLOWED_PREFIXES.some((p) => pathname.startsWith(p));
}

// Header CORS untuk jawaban (APK memanggil langsung, jadi izinkan
// semua origin; responsenya bukan data akun yang sensitif di luar
// token yang memang sudah dipegang pemanggil).
function corsHeaders() {
  return {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, PUT, OPTIONS',
    'Access-Control-Allow-Headers':
      'Authorization, Content-Type, Range, Accept-Language, Accept',
    'Access-Control-Expose-Headers':
      'Content-Range, Accept-Ranges, Content-Length, Content-Type',
  };
}

function jsonResponse(status, obj) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: {
      'Content-Type': 'application/json',
      ...corsHeaders(),
    },
  });
}

// Header respons upstream yang boleh diteruskan ke pemanggil.
// Sengaja allow-list: cookie / header internal Cloudflare / dsb.
// tidak ikut diteruskan. Range/206 untuk streaming audio WAJIB
// diteruskan apa adanya supaya seek di pemutar jalan.
const FORWARD_RESPONSE_HEADERS = [
  'content-type',
  'content-length',
  'content-range',
  'accept-ranges',
  'content-disposition',
  'cache-control',
  'etag',
  'last-modified',
];

async function handleRequest(request) {
  // Preflight CORS.
  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: corsHeaders() });
  }

  if (request.method !== 'GET' &&
      request.method !== 'POST' &&
      request.method !== 'PUT') {
    return jsonResponse(405, { error: 'method_not_allowed' });
  }

  const url = new URL(request.url);
  if (!isAllowedPath(url.pathname)) {
    return jsonResponse(404, { error: 'path_not_allowed' });
  }

  // Header yang diteruskan ke upstream. Authorization (token guest /
  // token akun) diteruskan apa adanya — tanpa ini media tidak bisa
  // di-stream. TIDAK PERNAH di-log.
  const headers = new Headers();
  const auth = request.headers.get('Authorization');
  if (auth) headers.set('Authorization', auth);
  headers.set('Accept-Language', 'zh-CN,zh;q=0.9,en;q=0.8');
  headers.set('Origin', 'https://asmr.one');
  headers.set('Referer', 'https://asmr.one/');
  const accept = request.headers.get('Accept');
  if (accept) headers.set('Accept', accept);
  const contentType = request.headers.get('Content-Type');
  if (contentType) headers.set('Content-Type', contentType);
  const range = request.headers.get('Range');
  if (range) headers.set('Range', range);
  headers.set(
    'User-Agent',
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 ' +
      '(KHTML, like Gecko) Chrome/126.0 Mobile Safari/537.36',
  );

  // Body hanya untuk POST/PUT (login guest, review). GET tidak
  // membawa body. Baca sebagai arrayBuffer supaya tidak rusak.
  let body = undefined;
  if (request.method === 'POST' || request.method === 'PUT') {
    body = await request.arrayBuffer();
  }

  let lastError = null;
  for (const host of UPSTREAM_HOSTS) {
    const upstreamUrl = host + url.pathname + url.search;
    try {
      const upstream = await fetch(upstreamUrl, {
        method: request.method,
        headers,
        body,
      });
      // 403/429/5xx: mungkin host ini yang diblokir / mati — coba
      // host berikutnya. Status lain (termasuk 200/206/400/401/404)
      // langsung diteruskan apa adanya.
      if (upstream.status === 403 ||
          upstream.status === 429 ||
          upstream.status >= 500) {
        lastError = new Error('upstream status ' + upstream.status);
        continue;
      }
      const outHeaders = new Headers(corsHeaders());
      for (const name of FORWARD_RESPONSE_HEADERS) {
        const value = upstream.headers.get(name);
        if (value !== null) outHeaders.set(name, value);
      }
      // Body di-stream langsung (penting untuk file audio besar):
      // Response baru memakai body stream upstream apa adanya,
      // termasuk status 206 (Partial Content) untuk Range request.
      return new Response(upstream.body, {
        status: upstream.status,
        headers: outHeaders,
      });
    } catch (e) {
      lastError = e;
      // Error jaringan ke host ini — coba host berikutnya.
    }
  }

  return jsonResponse(502, {
    error: 'upstream_failed',
    message: 'Semua host api.asmr-* tidak bisa dijangkau dari Worker. ' +
      'Coba lagi nanti.',
  });
}

export default {
  async fetch(request) {
    return handleRequest(request);
  },
};
