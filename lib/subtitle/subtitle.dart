// Parser subtitle: LRC, SRT, VTT, ASS.
// Hanya teks + timestamp yang diambil; style/posisi diabaikan.
// Hasil: daftar baris terurut berdasarkan waktu mulai.

class SubtitleLine {
  const SubtitleLine({
    required this.start,
    required this.end,
    required this.text,
  });
  final Duration start;
  final Duration end;
  final String text;
}

/// Cari baris yang aktif pada [position] (atau null kalau belum/lewat).
SubtitleLine? lineAt(List<SubtitleLine> lines, Duration position) {
  for (final line in lines) {
    if (position >= line.start && position < line.end) return line;
  }
  return null;
}

/// Parser umum: pilih berdasarkan ekstensi/nama file.
List<SubtitleLine> parseSubtitle(String content, String extension) {
  final ext = extension.toLowerCase();
  if (ext == '.lrc') return parseLrc(content);
  if (ext == '.ass' || ext == '.ssa') return parseAss(content);
  if (ext == '.vtt') return parseVtt(content);
  return parseSrt(content); // default: SRT
}

Duration _ms(int ms) => Duration(milliseconds: ms);

int _toMs(int h, int m, int s, int ms) =>
    ((h * 60 + m) * 60 + s) * 1000 + ms;

// ---------------------------------------------------------------- LRC
// [00:01.43]teks   atau   [00:01:43.20]teks (jam opsional, sep . atau :)
// Baris tanpa timestamp berikutnya berakhir saat baris berikut mulai.
List<SubtitleLine> parseLrc(String content) {
  final out = <SubtitleLine>[];
  final re = RegExp(r'^\s*\[(\d{1,2}):(\d{2})(?:[.:](\d{2,3}))?\]\s*(.*)$');
  for (final raw in content.split('\n')) {
    final line = raw.trimRight();
    final m = re.firstMatch(line);
    if (m == null) continue;
    final min = int.parse(m.group(1)!);
    final sec = int.parse(m.group(2)!);
    final frac = m.group(3);
    var ms = 0;
    if (frac != null) {
      ms = frac.length == 2
          ? int.parse(frac) * 10
          : int.parse(frac.padRight(3, '0').substring(0, 3));
    }
    final text = (m.group(4) ?? '').trim();
    if (text.isEmpty) continue;
    out.add(SubtitleLine(
      start: _ms((min * 60 + sec) * 1000 + ms),
      end: _ms((min * 60 + sec) * 1000 + ms),
      text: text,
    ));
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  // End = start baris berikutnya (atau +5 detik untuk baris terakhir).
  return [
    for (var i = 0; i < out.length; i++)
      SubtitleLine(
        start: out[i].start,
        end: i + 1 < out.length
            ? out[i + 1].start
            : out[i].start + const Duration(seconds: 5),
        text: out[i].text,
      ),
  ];
}

// ---------------------------------------------------------------- SRT / VTT
Duration? _parseSrtTime(String s) {
  // 00:00:03,200 atau 00:00:03.200 (VTT), jam opsional.
  final m = RegExp(r'^(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d{1,3})$')
      .firstMatch(s.trim());
  if (m == null) return null;
  final h = int.tryParse(m.group(1) ?? '0') ?? 0;
  final min = int.tryParse(m.group(2) ?? '0') ?? 0;
  final sec = int.tryParse(m.group(3) ?? '0') ?? 0;
  final ms = int.tryParse((m.group(4) ?? '0').padRight(3, '0')) ?? 0;
  return _ms(_toMs(h, min, sec, ms));
}

String _stripVttTags(String s) =>
    s.replaceAll(RegExp(r'<[^>]*>'), '').trim();

List<SubtitleLine> _parseTimedBlocks(String content, {bool vtt = false}) {
  final out = <SubtitleLine>[];
  // Pisah blok berdasarkan baris kosong.
  final blocks = content.replaceAll('\r\n', '\n').split('\n\n');
  final timeRe =
      RegExp(r'(.+?)\s*-->\s*(.+?)(?:\s+.*)?$');
  for (final block in blocks) {
    final lines = block
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (lines.isEmpty) continue;
    if (vtt && lines.first == 'WEBVTT') lines.removeAt(0);
    if (lines.isEmpty) continue;
    // Lewati nomor urut SRT ("1", "2", ...) kalau ada.
    var startIdx = 0;
    if (lines.length > 1 && int.tryParse(lines[0]) != null) startIdx = 1;
    if (startIdx >= lines.length) continue;
    final m = timeRe.firstMatch(lines[startIdx]);
    if (m == null) continue;
    final start = _parseSrtTime(m.group(1)!);
    final end = _parseSrtTime(m.group(2)!);
    if (start == null || end == null) continue;
    final textLines = lines.sublist(startIdx + 1).map(_stripVttTags).toList();
    final text = textLines.where((e) => e.isNotEmpty).join('\n');
    if (text.isEmpty) continue;
    out.add(SubtitleLine(start: start, end: end, text: text));
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  return out;
}

List<SubtitleLine> parseSrt(String content) =>
    _parseTimedBlocks(content);

List<SubtitleLine> parseVtt(String content) =>
    _parseTimedBlocks(content, vtt: true);

// ---------------------------------------------------------------- ASS
// Format: Dialogue: 0,0:00:03.20,0:00:06.00,Default,,0,0,0,,teks
// Teks bisa berisi {\...} (style) dan \N (baris baru).
List<SubtitleLine> parseAss(String content) {
  final out = <SubtitleLine>[];
  var inEvents = false;
  // Urutan kolom diambil dari baris Format: di [Events].
  List<String> format = const [
    'Layer', 'Start', 'End', 'Style', 'Name', 'MarginL', 'MarginR',
    'MarginV', 'Effect', 'Text',
  ];
  final timeRe = RegExp(r'^(\d+):(\d{2}):(\d{2})\.(\d{2})$');
  for (final raw in content.split('\n')) {
    final line = raw.trim();
    if (line.startsWith('[Events]')) {
      inEvents = true;
      continue;
    }
    if (line.startsWith('[') && line.endsWith(']')) {
      inEvents = false;
      continue;
    }
    if (!inEvents) continue;
    if (line.toLowerCase().startsWith('format:')) {
      format = line
          .substring('format:'.length)
          .split(',')
          .map((e) => e.trim())
          .toList();
      continue;
    }
    if (!line.toLowerCase().startsWith('dialogue:')) continue;
    final body = line.substring('dialogue:'.length);
    // Text adalah kolom terakhir dan boleh mengandung koma: split max 9.
    final parts = body.split(',');
    final textIdx = format.indexOf('Text');
    final startIdx = format.indexOf('Start');
    final endIdx = format.indexOf('End');
    if (textIdx < 0 || startIdx < 0 || endIdx < 0) continue;
    if (parts.length <= textIdx) continue;
    final text = parts.sublist(textIdx).join(',');
    final startM = timeRe.firstMatch(parts[startIdx].trim());
    final endM = timeRe.firstMatch(parts[endIdx].trim());
    if (startM == null || endM == null) continue;
    int toMs(RegExpMatch m) {
      final h = int.parse(m.group(1)!);
      final min = int.parse(m.group(2)!);
      final sec = int.parse(m.group(3)!);
      final cs = int.parse(m.group(4)!);
      return _toMs(h, min, sec, cs * 10);
    }

    final clean = text
        .replaceAll(RegExp(r'\{[^}]*\}'), '')
        .replaceAll(r'\N', '\n')
        .replaceAll(r'\n', '\n')
        .trim();
    if (clean.isEmpty) continue;
    out.add(SubtitleLine(
      start: _ms(toMs(startM)),
      end: _ms(toMs(endM)),
      text: clean,
    ));
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  return out;
}
