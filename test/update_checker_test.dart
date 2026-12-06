import 'package:asmr_player/services/update_checker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppVersion.parse + compare', () {
    test('parse "v0.2.0" dan "0.2" toleran', () {
      expect(AppVersion.parse('v0.2.0'), const AppVersion(0, 2, 0));
      expect(AppVersion.parse('0.2'), const AppVersion(0, 2, 0));
      expect(AppVersion.parse(' 1.10.3 '), const AppVersion(1, 10, 3));
    });

    test('perbandingan versi numerik (bukan string)', () {
      expect(AppVersion.parse('0.10.0') > AppVersion.parse('0.9.9'), isTrue);
      expect(AppVersion.parse('0.2.0') < AppVersion.parse('0.2.1'), isTrue);
      expect(AppVersion.parse('0.2.0'), AppVersion.parse('v0.2.0'));
    });

    test('build ikut dibandingkan kalau versi sama', () {
      final a = AppVersion.parse('0.2.0').withBuild(1);
      final b = AppVersion.parse('0.2.0').withBuild(2);
      expect(a < b, isTrue);
      expect(b > a, isTrue);
      expect(a, isNot(b));
    });
  });

  group('UpdateChecker dengan mock fetch (tanpa jaringan)', () {
    test('version.json lebih baru -> available + changelog', () async {
      final checker = UpdateChecker(
        fetchJson: (_) async => {
          'version': '0.3.0',
          'build': 3,
          'changelog': 'Fitur baru X.',
          'repo': 'Hafiz543/asmr-player',
        },
      );
      final r = await checker.check(
        currentVersion: '0.2.0',
        currentBuild: 2,
      );
      expect(r.status, UpdateCheckStatus.available);
      expect(r.latestVersion, AppVersion.parse('0.3.0').withBuild(3));
      expect(r.changelog, 'Fitur baru X.');
      expect(r.downloadUrl, UpdateChecker.releasesPageUrl);
      expect(r.hasUpdate, isTrue);
    });

    test('version.json sama -> upToDate, tidak klaim update', () async {
      final checker = UpdateChecker(
        fetchJson: (_) async => {'version': '0.2.0', 'build': 2},
      );
      final r = await checker.check(
        currentVersion: '0.2.0',
        currentBuild: 2,
      );
      expect(r.status, UpdateCheckStatus.upToDate);
      expect(r.hasUpdate, isFalse);
    });

    test('version.json 404 -> fallback Releases API (tag v0.4.0)', () async {
      var calls = 0;
      final checker = UpdateChecker(
        fetchJson: (url) async {
          calls++;
          if (url.contains('raw.githubusercontent.com')) {
            throw const UpdateNotFound();
          }
          return {
            'tag_name': 'v0.4.0',
            'html_url': 'https://github.com/Hafiz543/asmr-player/releases/tag/v0.4.0',
            'body': 'Rilis 0.4.0.',
          };
        },
      );
      final r = await checker.check(
        currentVersion: '0.2.0',
        currentBuild: 2,
      );
      expect(calls, 2);
      expect(r.status, UpdateCheckStatus.available);
      expect(r.latestVersion, AppVersion.parse('0.4.0'));
      expect(
        r.downloadUrl,
        'https://github.com/Hafiz543/asmr-player/releases/tag/v0.4.0',
      );
    });

    test('kedua sumber 404 (repo private) -> cannotCheck, pesan jujur', () async {
      final checker = UpdateChecker(
        fetchJson: (_) async => throw const UpdateNotFound(),
      );
      final r = await checker.check(
        currentVersion: '0.2.0',
        currentBuild: 2,
      );
      expect(r.status, UpdateCheckStatus.cannotCheck);
      expect(r.hasUpdate, isFalse);
      expect(r.message, contains('private'));
      expect(r.downloadUrl, isNull);
    });

    test('gagal jaringan -> cannotCheck, bukan available', () async {
      final checker = UpdateChecker(
        fetchJson: (_) async => throw Exception('SocketException'),
      );
      final r = await checker.check(
        currentVersion: '0.2.0',
        currentBuild: 2,
      );
      expect(r.status, UpdateCheckStatus.cannotCheck);
      expect(r.hasUpdate, isFalse);
    });

    test('version.json tanpa field version -> cannotCheck', () async {
      final checker = UpdateChecker(
        fetchJson: (_) async => {'changelog': 'tanpa versi'},
      );
      final r = await checker.check(
        currentVersion: '0.2.0',
        currentBuild: 2,
      );
      expect(r.status, UpdateCheckStatus.cannotCheck);
    });
  });
}
