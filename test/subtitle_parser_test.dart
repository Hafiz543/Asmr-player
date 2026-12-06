import 'package:asmr_player/subtitle/subtitle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LRC', () {
    test('parse dasar + end dari baris berikut', () {
      const input = '[00:01.43]Halo\n[00:04.00]Dunia\n';
      final lines = parseLrc(input);
      expect(lines.length, 2);
      expect(lines[0].text, 'Halo');
      expect(lines[0].start, const Duration(milliseconds: 1430));
      expect(lines[0].end, const Duration(seconds: 4));
      expect(lines[1].end, const Duration(seconds: 9));
    });

    test('lineAt menemukan baris aktif', () {
      const input = '[00:01.00]Satu\n[00:05.00]Dua\n';
      final lines = parseLrc(input);
      expect(lineAt(lines, const Duration(seconds: 2))?.text, 'Satu');
      expect(lineAt(lines, const Duration(seconds: 6))?.text, 'Dua');
      expect(lineAt(lines, const Duration(milliseconds: 500)), isNull);
    });
  });

  group('SRT', () {
    test('parse dasar dengan koma milidetik', () {
      const input = '''
1
00:00:03,200 --> 00:00:05,400
Halo dunia

2
00:00:06,000 --> 00:00:08,000
Baris kedua
''';
      final lines = parseSrt(input);
      expect(lines.length, 2);
      expect(lines[0].text, 'Halo dunia');
      expect(lines[0].start, const Duration(milliseconds: 3200));
      expect(lines[0].end, const Duration(milliseconds: 5400));
      expect(lines[1].text, 'Baris kedua');
    });
  });

  group('VTT', () {
    test('parse dengan header WEBVTT + titik milidetik + tag', () {
      const input = '''
WEBVTT

00:00:01.000 --> 00:00:03.000
<b>Halo</b> dunia

00:00:04.000 --> 00:00:06.000
Kedua
''';
      final lines = parseVtt(input);
      expect(lines.length, 2);
      expect(lines[0].text, 'Halo dunia');
      expect(lines[0].start, const Duration(seconds: 1));
    });
  });

  group('ASS', () {
    test('parse Dialogue dengan \\N dan style {..}', () {
      const input = '''
[Script Info]
Title: test

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:03.20,0:00:06.00,Default,,0,0,0,,{\\i1}Halo\\NDunia
Dialogue: 0,0:00:07.00,0:00:09.00,Default,,0,0,0,,Kedua
''';
      final lines = parseAss(input);
      expect(lines.length, 2);
      expect(lines[0].text, 'Halo\nDunia');
      expect(lines[0].start, const Duration(milliseconds: 3200));
      expect(lines[0].end, const Duration(milliseconds: 6000));
    });
  });

  group('parseSubtitle dispatcher', () {
    test('pilih parser berdasarkan ekstensi', () {
      expect(parseSubtitle('[00:01.00]x', '.lrc').length, 1);
      expect(parseSubtitle('1\n00:00:01,000 --> 00:00:02,000\nx\n', '.srt').length, 1);
      expect(parseSubtitle('WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nx\n', '.vtt').length, 1);
    });
  });
}
