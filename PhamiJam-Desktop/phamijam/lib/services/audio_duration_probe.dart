import 'dart:async';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:phamijam/services/audio_tags.dart';

typedef AudioDetails = ({Duration? duration, AudioTags tags});

class ProbeRefusedException implements Exception {
  final int statusCode;
  const ProbeRefusedException(this.statusCode);

  @override
  String toString() => 'server refused the request ($statusCode)';
}

class AudioDurationProbe {
  AudioDurationProbe._();

  static const int _headBytes = 64 * 1024;
  static const Duration _timeout = Duration(seconds: 15);

  static Future<AudioDetails?> probe(
    Uri uri, {
    Map<String, String> headers = const {},
  }) async {
    final client = http.Client();
    try {
      final head = await _range(client, uri, headers, 0, _headBytes);
      if (head == null || head.bytes.length < 12) return null;
      final b = head.bytes;
      final size = head.totalSize;

      final tagReader = AudioTagReader(
        b,
        (start, length) async =>
            (await _range(client, uri, headers, start, length))?.bytes,
      );

      if (_ascii(b, 0, 4) == 'fLaC') {
        return (duration: _flac(b), tags: await tagReader.flac());
      }
      if (_ascii(b, 0, 4) == 'RIFF' && _ascii(b, 8, 4) == 'WAVE') {
        return (duration: _wav(b), tags: noAudioTags);
      }
      if (_ascii(b, 0, 4) == 'OggS') {
        return (
          duration: await _ogg(client, uri, headers, b, size),
          tags: tagReader.ogg(),
        );
      }
      if (_ascii(b, 4, 4) == 'ftyp') {
        return await _mp4(client, uri, headers, b, size);
      }

      var audioStart = 0;
      var frames = b;
      var tags = noAudioTags;
      if (_ascii(b, 0, 3) == 'ID3') {
        final tagSize =
            ((b[6] & 0x7F) << 21) |
            ((b[7] & 0x7F) << 14) |
            ((b[8] & 0x7F) << 7) |
            (b[9] & 0x7F);
        tags = await tagReader.id3();
        audioStart = 10 + tagSize + ((b[5] & 0x10) != 0 ? 10 : 0);
        if (audioStart + 4096 > b.length) {
          final tail = await _range(client, uri, headers, audioStart, 16384);
          if (tail == null) return (duration: null, tags: tags);
          frames = tail.bytes;
        } else {
          frames = Uint8List.sublistView(b, audioStart);
        }
      }
      return (
        duration: _mp3(frames, size == null ? null : size - audioStart),
        tags: tags,
      );
    } on ProbeRefusedException {
      rethrow;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static const _mpeg1L3 = [
    0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, //
  ];
  static const _mpeg2L3 = [
    0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, //
  ];

  static Duration? _mp3(Uint8List b, int? audioBytes) {
    for (var i = 0; i + 4 <= b.length && i < 8192; i++) {
      if (b[i] != 0xFF || (b[i + 1] & 0xE0) != 0xE0) continue;
      final version = (b[i + 1] >> 3) & 0x03;
      final layer = (b[i + 1] >> 1) & 0x03;
      final bitrateIndex = (b[i + 2] >> 4) & 0x0F;
      final rateIndex = (b[i + 2] >> 2) & 0x03;
      if (version == 1 || layer != 1) continue;
      if (bitrateIndex == 0 || bitrateIndex == 15 || rateIndex == 3) continue;

      final mpeg1 = version == 3;
      final sampleRate = [
        [11025, 12000, 8000],
        null,
        [22050, 24000, 16000],
        [44100, 48000, 32000],
      ][version]![rateIndex];
      final samplesPerFrame = mpeg1 ? 1152 : 576;
      final mono = ((b[i + 3] >> 6) & 0x03) == 3;
      final bitrate = (mpeg1 ? _mpeg1L3 : _mpeg2L3)[bitrateIndex] * 1000;

      final xing = i + 4 + (mpeg1 ? (mono ? 17 : 32) : (mono ? 9 : 17));
      final tag = _ascii(b, xing, 4);
      if ((tag == 'Xing' || tag == 'Info') && (b[xing + 7] & 0x01) != 0) {
        final count = _u32be(b, xing + 8);
        if (count > 0) {
          return _seconds(count * samplesPerFrame / sampleRate);
        }
      }
      if (_ascii(b, i + 36, 4) == 'VBRI') {
        final count = _u32be(b, i + 36 + 14);
        if (count > 0) {
          return _seconds(count * samplesPerFrame / sampleRate);
        }
      }
      if (audioBytes == null || audioBytes <= 0) return null;
      return _seconds(audioBytes * 8 / bitrate);
    }
    return null;
  }

  static Duration? _flac(Uint8List b) {
    const si = 8;
    if (b.length < si + 18) return null;
    final sampleRate =
        (b[si + 10] << 12) | (b[si + 11] << 4) | (b[si + 12] >> 4);
    final totalSamples =
        ((b[si + 13] & 0x0F) * 4294967296) + _u32be(b, si + 14);
    if (sampleRate <= 0 || totalSamples <= 0) return null;
    return _seconds(totalSamples / sampleRate);
  }

  static Duration? _wav(Uint8List b) {
    var offset = 12;
    int? byteRate;
    while (offset + 8 <= b.length) {
      final id = _ascii(b, offset, 4);
      final size = _u32le(b, offset + 4);
      if (id == 'fmt ' && offset + 16 <= b.length) {
        byteRate = _u32le(b, offset + 8 + 8);
      } else if (id == 'data') {
        if (byteRate == null || byteRate <= 0) return null;
        return _seconds(size / byteRate);
      }
      offset += 8 + size + (size.isOdd ? 1 : 0);
    }
    return null;
  }

  static Future<Duration?> _ogg(
    http.Client client,
    Uri uri,
    Map<String, String> headers,
    Uint8List head,
    int? size,
  ) async {
    int? sampleRate;
    var preSkip = 0;
    final vorbis = _indexOf(head, 'vorbis');
    final opus = _indexOf(head, 'OpusHead');
    if (opus >= 0 && opus + 12 <= head.length) {
      sampleRate = 48000;
      preSkip = head[opus + 10] | (head[opus + 11] << 8);
    } else if (vorbis > 0 && vorbis + 15 <= head.length) {
      sampleRate = _u32le(head, vorbis + 11);
    }
    if (sampleRate == null || sampleRate <= 0 || size == null) return null;

    final tailStart = size > _headBytes ? size - _headBytes : 0;
    final tail = await _range(client, uri, headers, tailStart, _headBytes);
    if (tail == null) return null;
    final t = tail.bytes;
    for (var i = t.length - 14; i >= 0; i--) {
      if (_ascii(t, i, 4) != 'OggS') continue;
      final high = _u32le(t, i + 10);
      if (high == 0xFFFFFFFF) continue;
      final granule = _u32le(t, i + 6) + high * 4294967296;
      if (granule <= 0) continue;
      return _seconds((granule - preSkip) / sampleRate);
    }
    return null;
  }

  static Future<AudioDetails?> _mp4(
    http.Client client,
    Uri uri,
    Map<String, String> headers,
    Uint8List head,
    int? size,
  ) async {
    var offset = 0;
    for (var hop = 0; hop < 12; hop++) {
      Uint8List box;
      if (offset + 16 <= head.length) {
        box = Uint8List.sublistView(head, offset);
      } else {
        if (size != null && offset >= size) return null;
        final fetched = await _range(client, uri, headers, offset, 16);
        if (fetched == null || fetched.bytes.length < 8) return null;
        box = fetched.bytes;
      }
      var boxSize = _u32be(box, 0);
      final type = _ascii(box, 4, 4);
      if (boxSize == 1) boxSize = _u32be(box, 8) * 4294967296 + _u32be(box, 12);
      if (boxSize == 0 && size != null) boxSize = size - offset;
      if (boxSize < 8) return null;

      if (type == 'moov') {
        final want = boxSize < 2 * 1024 * 1024 ? boxSize : 2 * 1024 * 1024;
        final moov = offset + want <= head.length
            ? Uint8List.sublistView(head, offset, offset + want)
            : (await _range(client, uri, headers, offset, want))?.bytes;
        if (moov == null) return null;
        final tags = AudioTagReader.mp4(moov);
        final mvhd = _indexOf(moov, 'mvhd');
        if (mvhd < 0) return (duration: null, tags: tags);
        final data = mvhd + 4;
        final v1 = moov[data] == 1;
        final timescale = _u32be(moov, data + (v1 ? 20 : 12));
        final duration = v1
            ? _u32be(moov, data + 24) * 4294967296 + _u32be(moov, data + 28)
            : _u32be(moov, data + 16);
        return (
          duration: timescale <= 0 || duration <= 0
              ? null
              : _seconds(duration / timescale),
          tags: tags,
        );
      }
      offset += boxSize;
    }
    return null;
  }

  static Future<({Uint8List bytes, int? totalSize})?> _range(
    http.Client client,
    Uri uri,
    Map<String, String> headers,
    int start,
    int length,
  ) async {
    final request = http.Request('GET', uri)
      ..headers.addAll(headers)
      ..headers['Range'] = 'bytes=$start-${start + length - 1}';
    final response = await client.send(request).timeout(_timeout);
    if (response.statusCode != 206 && response.statusCode != 200) {
      await response.stream.drain<void>().catchError((_) {});
      final status = response.statusCode;
      if (status == 401 || status == 403 || status == 429) {
        throw ProbeRefusedException(status);
      }
      return null;
    }
    final skip = response.statusCode == 200 ? start : 0;
    final builder = BytesBuilder(copy: false);
    var seen = 0;
    final done = Completer<void>();
    late final StreamSubscription<List<int>> sub;
    sub = response.stream.listen(
      (chunk) {
        final from = (skip - seen).clamp(0, chunk.length);
        seen += chunk.length;
        if (from < chunk.length) builder.add(chunk.sublist(from));
        if (builder.length >= length) {
          sub.cancel();
          if (!done.isCompleted) done.complete();
        }
      },
      onError: (Object e) {
        if (!done.isCompleted) done.completeError(e);
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    await done.future.timeout(_timeout);
    final bytes = builder.takeBytes();

    int? total;
    final contentRange = response.headers['content-range'];
    if (contentRange != null) {
      total = int.tryParse(contentRange.split('/').last);
    } else if (response.statusCode == 200) {
      total = response.contentLength;
    }
    return (
      bytes: bytes.length > length
          ? Uint8List.sublistView(bytes, 0, length)
          : bytes,
      totalSize: total,
    );
  }

  static Duration? _seconds(double seconds) {
    if (seconds.isNaN || seconds <= 0 || seconds > 6 * 3600) return null;
    return Duration(milliseconds: (seconds * 1000).round());
  }

  static String _ascii(Uint8List b, int offset, int length) {
    if (offset < 0 || offset + length > b.length) return '';
    return String.fromCharCodes(b.sublist(offset, offset + length));
  }

  static int _indexOf(Uint8List b, String text) {
    final codes = text.codeUnits;
    outer:
    for (var i = 0; i + codes.length <= b.length; i++) {
      for (var j = 0; j < codes.length; j++) {
        if (b[i + j] != codes[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  static int _u32be(Uint8List b, int o) => o + 4 > b.length
      ? 0
      : (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

  static int _u32le(Uint8List b, int o) => o + 4 > b.length
      ? 0
      : b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
}
