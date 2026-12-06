// Potong file WAV (PCM) di perangkat — dipakai panel "Potong audio"
// untuk "Unduh potongan (WAV)". Fungsi murni (tanpa I/O) supaya bisa
// dites unit. Hanya WAV PCM 16-bit yang didukung; format lain
// mengembalikan null (pemutar tidak bisa decode MP3/M4A ke PCM di Dart
// murni — batasan ini ditampilkan jujur di UI, bukan disembunyikan).
import 'dart:typed_data';

/// Potong [bytes] WAV dari [start] sampai [end].
/// Mengembalikan byte WAV baru (header diperbarui) atau null kalau
/// input bukan WAV PCM yang bisa dipotong.
Uint8List? sliceWav(Uint8List bytes, Duration start, Duration end) {
  if (bytes.length < 44) return null;
  if (String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF') return null;
  if (String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') return null;
  // Cari chunk 'fmt ' dan 'data' (fmt tidak selalu di offset 12).
  var offset = 12;
  int? audioFormat;
  int? numChannels;
  int? sampleRate;
  int? bitsPerSample;
  int? dataOffset;
  int? dataSize;
  while (offset + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
    final size = ByteData.view(bytes.buffer, bytes.offsetInBytes + offset + 4, 4)
        .getUint32(0, Endian.little);
    if (id == 'fmt ' && size >= 16) {
      final fmt = ByteData.view(
          bytes.buffer, bytes.offsetInBytes + offset + 8, 16);
      audioFormat = fmt.getUint16(0, Endian.little);
      numChannels = fmt.getUint16(2, Endian.little);
      sampleRate = fmt.getUint32(4, Endian.little);
      bitsPerSample = fmt.getUint16(14, Endian.little);
    } else if (id == 'data') {
      dataOffset = offset + 8;
      dataSize = size;
      break;
    }
    offset += 8 + size + (size % 2);
  }
  if (audioFormat != 1 ||
      numChannels == null ||
      sampleRate == null ||
      bitsPerSample == null ||
      dataOffset == null ||
      dataSize == null) {
    return null;
  }
  final bytesPerSample = (bitsPerSample ~/ 8) * numChannels;
  if (bytesPerSample <= 0 || sampleRate <= 0) return null;
  final totalFrames = dataSize ~/ bytesPerSample;
  var startFrame = (start.inMilliseconds * sampleRate ~/ 1000)
      .clamp(0, totalFrames);
  var endFrame =
      (end.inMilliseconds * sampleRate ~/ 1000).clamp(0, totalFrames);
  if (endFrame <= startFrame) return null;
  final startByte = dataOffset + startFrame * bytesPerSample;
  final endByte = dataOffset + endFrame * bytesPerSample;
  final pcm = bytes.sublist(startByte, endByte);
  // Salin header 44 byte pertama (asumsi header standar) lalu perbarui
  // ukuran RIFF + ukuran chunk data.
  final headerLen = dataOffset - 8;
  final out = Uint8List(headerLen + 8 + pcm.length);
  out.setRange(0, headerLen, bytes.sublist(0, headerLen));
  final outData = ByteData.view(out.buffer);
  outData.setUint32(4, out.length - 8, Endian.little);
  // Tulis ulang header chunk 'data' di posisi aslinya.
  final dataChunkPos = dataOffset - 8;
  out.setRange(dataChunkPos, dataChunkPos + 4, 'data'.codeUnits);
  outData.setUint32(dataChunkPos + 4, pcm.length, Endian.little);
  out.setRange(dataChunkPos + 8, out.length, pcm);
  return out;
}
