// Format angka / waktu / ukuran / tanggal gaya web Suara ASMR:
// angka id-ID (62.978), waktu m:ss atau h:mm:ss, ukuran "12.3 MB",
// tanggal id-ID ("6 Des 23:54"). Fungsi murni, dites unit.
String formatIdNumber(int n) {
  final neg = n < 0;
  var s = n.abs().toString();
  final parts = <String>[];
  while (s.length > 3) {
    parts.insert(0, s.substring(s.length - 3));
    s = s.substring(0, s.length - 3);
  }
  parts.insert(0, s);
  return '${neg ? '-' : ''}${parts.join('.')}';
}

String formatDuration(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$m:$ss';
}

String formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(bytes % 1024 == 0 ? 0 : 1)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(1)} GB';
}

const List<String> _bulanSingkat = [
  'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
  'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
];

/// "6 Des 23:54" — format tanggal riwayat ala web.
String formatIdDateTime(DateTime d) {
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '${d.day} ${_bulanSingkat[d.month - 1]} $hh:$mm';
}

/// "disimpan 6/12 22:54" — label katalog tersimpan.
String formatCacheLabel(DateTime d) {
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return 'disimpan ${d.day}/${d.month} $hh:$mm';
}

/// Nama file backup: suara-asmr-backup-2026-12-06.json
String backupFileName(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return 'suara-asmr-backup-$y-$m-$day.json';
}
