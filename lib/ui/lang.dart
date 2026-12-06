// Label UI dalam 4 bahasa untuk pemilih "Lang" ala asmr.one
// (English / Chinese / Japanese di situs; APK default Indonesia).
// Lengkap untuk Indonesia + English; Chinese/Japanese hanya untuk label
// utama — kunci yang belum diterjemahkan jatuh kembali ke English
// (lihat [tr]). Label lain di luar peta ini (Setelan, Player) tetap
// Bahasa Indonesia untuk sementara.
String tr(String lang, String key) {
  final byLang = _strings[key];
  if (byLang == null) return key;
  return byLang[lang] ?? byLang['en'] ?? key;
}

/// Bahasa yang didukung pemilih Lang: id (default), en, zh, ja.
const List<(String, String)> supportedLangs = [
  ('id', 'Indonesia'),
  ('en', 'English'),
  ('zh', '中文'),
  ('ja', '日本語'),
];

const Map<String, Map<String, String>> _strings = {
  'tabCatalog': {
    'id': 'Katalog',
    'en': 'Library',
    'zh': '作品库',
    'ja': 'ライブラリ',
  },
  'tabFavorites': {
    'id': 'Favorit',
    'en': 'My Favourites',
    'zh': '我的收藏',
    'ja': 'お気に入り',
  },
  'tabPlaylist': {
    'id': 'Playlist',
    'en': 'Playlists',
    'zh': '播放列表',
    'ja': 'プレイリスト',
  },
  'tabHistory': {
    'id': 'Riwayat',
    'en': 'History',
    'zh': '历史记录',
    'ja': '履歴',
  },
  'tabDownloads': {
    'id': 'Unduhan',
    'en': 'Downloads',
    'zh': '下载',
    'ja': 'ダウンロード',
  },
  'tabSettings': {
    'id': 'Setelan',
    'en': 'Settings',
    'zh': '设置',
    'ja': '設定',
  },
  'searchHint': {
    'id': 'Cari judul, circle, pengisi suara, atau kode RJ…',
    'en': 'Search title, circle, voice actor, or RJ code…',
    'zh': '搜索标题、社团、声优或 RJ 代码…',
    'ja': 'タイトル、サークル、声優、RJコードで検索…',
  },
  'search': {'id': 'Cari', 'en': 'Search', 'zh': '搜索', 'ja': '検索'},
  'advancedSearch': {
    'id': 'Pencarian lanjutan',
    'en': 'Advanced search',
    'zh': '高级搜索',
    'ja': '詳細検索',
  },
  'advancedSearchHint': {
    'id':
        'Awali kata kunci dengan \$tag:, \$circle:, atau \$va: untuk menyaring berdasarkan tag, circle, atau pengisi suara.',
    'en':
        'Start your keyword with \$tag:, \$circle:, or \$va: to filter by tag, circle, or voice actor.',
    'zh': '用 \$tag:、\$circle: 或 \$va: 开头可按标签、社团或声优筛选。',
    'ja':
        'キーワードの先頭に \$tag:、\$circle:、\$va: を付けるとタグ・サークル・声優で絞り込めます。',
  },
  'sort': {'id': 'Urutkan', 'en': 'Sort', 'zh': '排序', 'ja': '並び替え'},
  'sortNewest': {
    'id': 'Terbaru',
    'en': 'Newest',
    'zh': '最新',
    'ja': '新着順',
  },
  'sortReleaseDesc': {
    'id': 'Tanggal rilis (terbaru)',
    'en': 'Release date descending',
    'zh': '发售日期降序',
    'ja': '発売日が新しい順',
  },
  'sortReleaseAsc': {
    'id': 'Tanggal rilis (terlama)',
    'en': 'Release date ascending',
    'zh': '发售日期升序',
    'ja': '発売日が古い順',
  },
  'sortMyRatingDesc': {
    'id': 'Rating saya (tertinggi)',
    'en': 'My rating descending',
    'zh': '我的评分降序',
    'ja': '自分の評価が高い順',
  },
  'sortSalesDesc': {
    'id': 'Paling laris',
    'en': 'Sales count descending',
    'zh': '销量降序',
    'ja': '売上数順',
  },
  'sortPriceAsc': {
    'id': 'Harga (termurah)',
    'en': 'Price ascending',
    'zh': '价格升序',
    'ja': '価格が安い順',
  },
  'sortPriceDesc': {
    'id': 'Harga (termahal)',
    'en': 'Price descending',
    'zh': '价格降序',
    'ja': '価格が高い順',
  },
  'sortRatingDesc': {
    'id': 'Rating (tertinggi)',
    'en': 'Rating descending',
    'zh': '评分降序',
    'ja': '評価が高い順',
  },
  'sortReviewDesc': {
    'id': 'Jumlah ulasan (terbanyak)',
    'en': 'Review count descending',
    'zh': '评论数降序',
    'ja': 'レビュー数順',
  },
  'sortRjDesc': {
    'id': 'Kode RJ (terbesar)',
    'en': 'RJ code descending',
    'zh': 'RJ 代码降序',
    'ja': 'RJコード降順',
  },
  'sortRjAsc': {
    'id': 'Kode RJ (terkecil)',
    'en': 'RJ code ascending',
    'zh': 'RJ 代码升序',
    'ja': 'RJコード昇順',
  },
  'sortSfwOnly': {
    'id': 'Hanya SFW',
    'en': 'SFW only',
    'zh': '仅全年龄',
    'ja': '全年齢のみ',
  },
  'sortRandom': {'id': 'Acak', 'en': 'Random', 'zh': '随机', 'ja': 'ランダム'},
  'popularWorks': {
    'id': 'Karya populer',
    'en': 'Popular works',
    'zh': '热门作品',
    'ja': '人気作品',
  },
  'allWorks': {'id': 'Semua karya', 'en': 'All works', 'zh': '全部作品', 'ja': '全作品'},
  'perPage': {'id': '/ halaman', 'en': '/ page', 'zh': '/ 页', 'ja': '/ ページ'},
  'nextPage': {
    'id': 'Halaman berikutnya',
    'en': 'Next Page',
    'zh': '下一页',
    'ja': '次のページ',
  },
  'loadingCatalog': {
    'id': 'Memuat katalog dari asmr.one…',
    'en': 'Loading catalog from asmr.one…',
    'zh': '正在从 asmr.one 加载目录…',
    'ja': 'asmr.oneからカタログを読み込み中…',
  },
  'catalogFailed': {
    'id': 'Katalog gagal dimuat.',
    'en': 'Failed to load catalog.',
    'zh': '目录加载失败。',
    'ja': 'カタログの読み込みに失敗しました。',
  },
  'retry': {'id': 'Coba lagi', 'en': 'Retry', 'zh': '重试', 'ja': '再試行'},
  'noResults': {
    'id': 'Tidak ada hasil.',
    'en': 'No results.',
    'zh': '没有结果。',
    'ja': '結果がありません。',
  },
  'catalogEmpty': {
    'id': 'Katalog kosong dari asmr.one.',
    'en': 'Catalog is empty from asmr.one.',
    'zh': 'asmr.one 的目录为空。',
    'ja': 'asmr.oneのカタログは空です。',
  },
  'subtitleOnly': {
    'id': 'Bersubtitle saja',
    'en': 'Subtitled only',
    'zh': '仅有字幕',
    'ja': '字幕ありのみ',
  },
  'resultsFor': {'id': 'Hasil untuk', 'en': 'Results for', 'zh': '搜索结果', 'ja': '検索結果'},
  'offlineMode': {
    'id': 'Mode offline — menampilkan data tersimpan.',
    'en': 'Offline mode — showing saved data.',
    'zh': '离线模式——显示已保存的数据。',
    'ja': 'オフラインモード — 保存済みデータを表示しています。',
  },
  'playAll': {'id': 'Putar semua', 'en': 'Play all', 'zh': '全部播放', 'ja': 'すべて再生'},
  'downloadAll': {
    'id': 'Unduh semua',
    'en': 'Download all',
    'zh': '全部下载',
    'ja': 'すべてダウンロード',
  },
  'addToPlaylist': {
    'id': 'Tambah ke playlist',
    'en': 'Add to playlist',
    'zh': '添加到播放列表',
    'ja': 'プレイリストに追加',
  },
  'back': {'id': 'Kembali', 'en': 'Back', 'zh': '返回', 'ja': '戻る'},
  'trackList': {'id': 'Daftar track', 'en': 'Track list', 'zh': '曲目列表', 'ja': 'トラック一覧'},
  'language': {'id': 'Bahasa', 'en': 'Language', 'zh': '语言', 'ja': '言語'},
  'sales': {'id': 'Penjualan', 'en': 'Sales', 'zh': '销量', 'ja': '売上'},
  'multiLang': {'id': 'Multi Lang.', 'en': 'Multi Lang.', 'zh': '多语言', 'ja': '多言語'},
};
