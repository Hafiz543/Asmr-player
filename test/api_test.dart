import 'package:asmr_player/api/asmr_api.dart';
import 'package:asmr_player/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AsmrApi URL building (tanpa jaringan)', () {
    test('default host + fallback ada', () {
      expect(AsmrApi.defaultHosts.first, 'https://api.asmr-200.com');
      expect(AsmrApi.defaultHosts, contains('https://api.asmr.one'));
      expect(AsmrApi.defaultHosts, contains('https://api.asmr-100.com'));
      expect(AsmrApi.defaultHosts, contains('https://api.asmr-300.com'));
    });

    test('stream/download/cover URL memakai token', () {
      final api = AsmrApi(baseUrl: 'https://api.asmr-200.com');
      api.setToken('tok123');
      expect(api.streamUrl('1426915/0'),
          'https://api.asmr-200.com/api/media/stream/1426915/0?token=tok123');
      expect(api.downloadUrl('1426915/0'),
          'https://api.asmr-200.com/api/media/download/1426915/0?token=tok123');
      expect(api.coverUrl('01426915'),
          'https://api.asmr-200.com/api/cover/01426915');
    });

    test('setBaseUrl menghapus token + trailing slash', () {
      final api = AsmrApi(baseUrl: 'https://api.asmr-200.com/');
      api.setToken('x');
      api.setBaseUrl('https://api.asmr-300.com/');
      expect(api.baseUrl, 'https://api.asmr-300.com');
      expect(api.hasToken, isFalse);
    });
  });

  group('Work JSON parsing (mock)', () {
    test('parse work lengkap', () {
      final work = Work.fromJson({
        'id': 1426915,
        'title': 'Contoh Karya',
        'circle': {'id': 'RG123', 'name': 'Circle A'},
        'tags': [
          {'id': 1, 'name': 'ASMR'},
        ],
        'vas': [
          {'id': 'v1', 'name': 'VA Satu'},
        ],
        'release': '2024-01-02',
        'price': 1320,
        'dl_count': 1234,
        'rate_average_2dp': 4.75,
        'review_count': 42,
        'nsfw': true,
      });
      expect(work.id, 1426915);
      expect(work.idPadded, '01426915');
      expect(work.rjCode, 'RJ01426915');
      expect(work.circle?.name, 'Circle A');
      expect(work.tags.first.name, 'ASMR');
      expect(work.vas.first.name, 'VA Satu');
      expect(work.rateAverage, 4.75);
      expect(work.nsfw, isTrue);
    });

    test('parse halaman works + pagination', () {
      final page = WorksPage.fromJson({
        'works': [
          {'id': 1, 'title': 'A'},
          {'id': 2, 'title': 'B'},
        ],
        'pagination': {'totalCount': 50},
      });
      expect(page.works.length, 2);
      expect(page.totalCount, 50);
    });

    test('field hilang tidak crash', () {
      final work = Work.fromJson({'id': 7});
      expect(work.id, 7);
      expect(work.title, '');
      expect(work.tags, isEmpty);
    });
  });

  group('TrackNode JSON parsing (mock)', () {
    test('pohon folder -> audio + subtitle se-nama', () {
      final root = TrackNode.fromJson({
        'type': 'folder',
        'title': 'Track01',
        'hash': '',
        'children': [
          {
            'type': 'audio',
            'title': '01_main.mp3',
            'hash': '1426915/0',
            'mediaStreamUrl': 'https://x/stream/0',
            'mediaDownloadUrl': 'https://x/download/0',
          },
          {
            'type': 'text',
            'title': '01_main.vtt',
            'hash': '1426915/1',
          },
          {
            'type': 'audio',
            'title': '02_lain.mp3',
            'hash': '1426915/2',
          },
        ],
      });
      final audios = root.allAudio;
      expect(audios.length, 2);
      expect(audios.first.mediaStreamUrl, 'https://x/stream/0');
      final sub = root.subtitleFor(audios.first);
      expect(sub?.title, '01_main.vtt');
      expect(root.subtitleFor(audios.last), isNull);
      expect(root.allSubtitles.length, 1);
    });
  });
}
