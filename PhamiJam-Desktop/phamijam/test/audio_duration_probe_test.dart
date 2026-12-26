import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phamijam/services/audio_duration_probe.dart';

/// Serves [files] over HTTP with Range support, like Google Drive does.
Future<HttpServer> _serve(Map<String, Uint8List> files) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final bytes = files[request.uri.path.substring(1)]!;
    final range = request.headers.value('range');
    final response = request.response;
    if (range != null) {
      final parts = range.substring(6).split('-');
      final start = int.parse(parts[0]);
      var end = int.parse(parts[1]);
      if (end >= bytes.length) end = bytes.length - 1;
      response.statusCode = 206;
      response.headers.set(
        'content-range',
        'bytes $start-$end/${bytes.length}',
      );
      response.add(bytes.sublist(start, end + 1));
    } else {
      response.add(bytes);
    }
    await response.close();
  });
  return server;
}

Uint8List _wav(int seconds) {
  const byteRate = 44100 * 2 * 2;
  final dataSize = byteRate * seconds;
  final b = ByteData(44 + dataSize);
  void ascii(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      b.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  b.setUint32(4, 36 + dataSize, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 2, Endian.little);
  b.setUint32(24, 44100, Endian.little);
  b.setUint32(28, byteRate, Endian.little);
  ascii(36, 'data');
  b.setUint32(40, dataSize, Endian.little);
  return b.buffer.asUint8List();
}

Uint8List _flac(int seconds) {
  final b = Uint8List(4 + 4 + 34 + 64);
  b.setAll(0, 'fLaC'.codeUnits);
  b[7] = 34; // STREAMINFO length
  const si = 8;
  const rate = 44100;
  final samples = rate * seconds;
  b[si + 10] = (rate >> 12) & 0xFF;
  b[si + 11] = (rate >> 4) & 0xFF;
  b[si + 12] = ((rate & 0x0F) << 4) | (1 << 1); // + channel bits
  b[si + 13] = 0x00;
  b[si + 14] = (samples >> 24) & 0xFF;
  b[si + 15] = (samples >> 16) & 0xFF;
  b[si + 16] = (samples >> 8) & 0xFF;
  b[si + 17] = samples & 0xFF;
  return b;
}

Uint8List _cbrMp3(int seconds) {
  const tag = 20; // ID3v2 header (10) + 10 bytes of tag data
  const bytesPerSecond = 128000 ~/ 8;
  final b = Uint8List(10 + tag + bytesPerSecond * seconds);
  b.setAll(0, 'ID3'.codeUnits);
  b[3] = 3;
  b[9] = tag; // syncsafe size
  final frame = 10 + tag;
  b.setAll(frame, [0xFF, 0xFB, 0x90, 0x64]); // MPEG1 L3 128k 44.1kHz
  return b;
}

/// An MP3 whose cover art sits before its title and artist.
Uint8List _taggedMp3({required int coverBytes}) {
  List<int> frame(String id, List<int> data) => [
    ...id.codeUnits,
    for (final shift in [24, 16, 8, 0]) (data.length >> shift) & 0xFF,
    0,
    0,
    ...data,
  ];
  List<int> utf16(String text) => [
    1,
    0xFF,
    0xFE,
    for (final unit in text.codeUnits) ...[unit & 0xFF, unit >> 8],
  ];
  final frames = [
    ...frame('APIC', List.filled(coverBytes, 7)),
    ...frame('TIT2', utf16('Déjà Vu')),
    ...frame('TPE1', utf16('Beyoncé')),
  ];
  return Uint8List.fromList([
    ...'ID3'.codeUnits,
    3,
    0,
    0,
    for (final shift in [21, 14, 7, 0]) (frames.length >> shift) & 0x7F,
    ...frames,
    0xFF,
    0xFB,
    0x90,
    0x64,
    ...List.filled(20000, 0),
  ]);
}

void main() {
  late HttpServer server;
  setUpAll(() async {
    server = await _serve({
      'song.wav': _wav(3),
      'song.flac': _flac(5),
      'song.mp3': _cbrMp3(10),
      'small_cover.mp3': _taggedMp3(coverBytes: 500),
      'large_cover.mp3': _taggedMp3(coverBytes: 300000),
    });
  });
  tearDownAll(() => server.close(force: true));

  Future<Duration?> probe(String name) async => (await AudioDurationProbe.probe(
    Uri.parse('http://127.0.0.1:${server.port}/$name'),
  ))?.duration;

  test('reads WAV length', () async {
    expect(await probe('song.wav'), const Duration(seconds: 3));
  });

  test('reads FLAC length', () async {
    expect(await probe('song.flac'), const Duration(seconds: 5));
  });

  test('estimates constant-bitrate MP3 length behind an ID3 tag', () async {
    expect(await probe('song.mp3'), const Duration(seconds: 10));
  });

  for (final name in ['small_cover.mp3', 'large_cover.mp3']) {
    test('reads the tags of $name', () async {
      final details = await AudioDurationProbe.probe(
        Uri.parse('http://127.0.0.1:${server.port}/$name'),
      );
      expect(details?.tags, (title: 'Déjà Vu', artist: 'Beyoncé'));
    });
  }

  test('a refused download is reported instead of hidden', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.statusCode = 403;
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    await expectLater(
      AudioDurationProbe.probe(
        Uri.parse('http://127.0.0.1:${server.port}/song.mp3'),
      ),
      throwsA(
        isA<ProbeRefusedException>().having((e) => e.statusCode, 'status', 403),
      ),
    );
  });
}
