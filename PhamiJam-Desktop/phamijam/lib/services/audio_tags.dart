import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

typedef AudioTags = ({String title, String artist});

const AudioTags noAudioTags = (title: '', artist: '');

typedef FetchBytes = Future<Uint8List?> Function(int start, int length);

class AudioTagReader {
  AudioTagReader(this._head, this._fetch);

  static const _windowBytes = 4096;
  static const _maxFetches = 3;
  static const _maxTextBytes = 2048;

  final Uint8List _head;
  final FetchBytes _fetch;
  int _fetches = 0;
  int _windowStart = 0;
  Uint8List _window = Uint8List(0);

  Future<Uint8List?> _at(int offset, int length) async {
    Uint8List? from(Uint8List bytes, int start) {
      final o = offset - start;
      return o >= 0 && o + length <= bytes.length
          ? Uint8List.sublistView(bytes, o, o + length)
          : null;
    }

    final local = from(_head, 0) ?? from(_window, _windowStart);
    if (local != null) return local;
    if (_fetches >= _maxFetches) return null;
    _fetches++;
    final bytes = await _fetch(offset, max(length, _windowBytes));
    if (bytes == null) return null;
    _window = bytes;
    _windowStart = offset;
    return from(bytes, offset);
  }

  Future<AudioTags> id3() async {
    if (_head.length < 10) return noAudioTags;
    final version = _head[3];
    if (version < 2 || version > 4) return noAudioTags;
    final flags = _head[5];
    final end = 10 + _synchsafe(_head, 6);
    if (flags & 0x80 != 0 && version < 4) {
      final plain = _withoutPadding(
        Uint8List.sublistView(_head, 10, min(end, _head.length)),
      );
      final copy = Uint8List(10 + plain.length)
        ..setAll(0, _head.sublist(0, 10))
        ..setAll(10, plain);
      copy[5] = flags & 0x7F;
      return AudioTagReader(copy, (_, _) async => null).id3();
    }

    var offset = 10;
    if (flags & 0x40 != 0 && version > 2) {
      final header = await _at(offset, 4);
      if (header == null) return noAudioTags;
      offset += version == 4 ? _synchsafe(header, 0) : 4 + _u32be(header, 0);
    }

    final idLength = version == 2 ? 3 : 4;
    final headerLength = version == 2 ? 6 : 10;
    var title = '';
    var artist = '';
    while (offset + headerLength < end && (title.isEmpty || artist.isEmpty)) {
      final header = await _at(offset, headerLength);
      if (header == null) break;
      final id = latin1.decode(header.sublist(0, idLength));
      if (!RegExp(r'^[A-Z0-9]+$').hasMatch(id)) break;
      final size = switch (version) {
        2 => (header[3] << 16) | (header[4] << 8) | header[5],
        3 => _u32be(header, 4),
        _ => _synchsafe(header, 4),
      };
      if (size <= 0) break;
      final isTitle = id == 'TIT2' || id == 'TT2';
      final isArtist = id == 'TPE1' || id == 'TP1';
      if (isTitle || isArtist) {
        var data = await _at(offset + headerLength, min(size, _maxTextBytes));
        if (data == null) break;
        if (version == 4 && header[9] & 0x01 != 0 && data.length > 4) {
          data = Uint8List.sublistView(data, 4);
        }
        final text = _id3Text(data);
        if (isTitle) title = text;
        if (isArtist) artist = text;
      }
      offset += headerLength + size;
    }
    return (title: title, artist: artist);
  }

  Future<AudioTags> flac() async {
    var offset = 4;
    for (var block = 0; block < 64; block++) {
      final header = await _at(offset, 4);
      if (header == null) break;
      final size = (header[1] << 16) | (header[2] << 8) | header[3];
      if (header[0] & 0x7F == 4) {
        final data = await _at(offset + 4, min(size, 32 * 1024));
        return data == null ? noAudioTags : vorbisComments(data);
      }
      if (header[0] & 0x80 != 0) break;
      offset += 4 + size;
    }
    return noAudioTags;
  }

  AudioTags ogg() {
    for (final marker in ['\u0003vorbis', 'OpusTags']) {
      final at = _indexOf(_head, latin1.encode(marker));
      if (at >= 0) {
        return vorbisComments(Uint8List.sublistView(_head, at + marker.length));
      }
    }
    return noAudioTags;
  }

  static AudioTags vorbisComments(Uint8List b) {
    if (b.length < 8) return noAudioTags;
    var offset = 4 + _u32le(b, 0);
    if (offset + 4 > b.length) return noAudioTags;
    final count = _u32le(b, offset);
    offset += 4;
    var title = '';
    final artists = <String>[];
    for (var i = 0; i < count && offset + 4 <= b.length; i++) {
      final size = _u32le(b, offset);
      offset += 4;
      if (offset + size > b.length) break;
      if (size <= _maxTextBytes) {
        final entry = utf8.decode(
          b.sublist(offset, offset + size),
          allowMalformed: true,
        );
        final equals = entry.indexOf('=');
        if (equals > 0) {
          final value = _tidy(entry.substring(equals + 1));
          switch (entry.substring(0, equals).toUpperCase()) {
            case 'TITLE' when title.isEmpty:
              title = value;
            case 'ARTIST' when value.isNotEmpty:
              artists.add(value);
          }
        }
      }
      offset += size;
    }
    return (title: title, artist: artists.join(', '));
  }

  static AudioTags mp4(Uint8List moov) {
    String read(String name) {
      final at = _indexOf(moov, [0xA9, ...name.codeUnits]);
      if (at < 0 || at + 20 > moov.length) return '';
      final size = _u32be(moov, at + 4);
      if (latin1.decode(moov.sublist(at + 8, at + 12)) != 'data') return '';
      final end = at + 4 + size;
      if (size < 16 || size > _maxTextBytes || end > moov.length) return '';
      return _tidy(
        utf8.decode(moov.sublist(at + 20, end), allowMalformed: true),
      );
    }

    return (title: read('nam'), artist: read('ART'));
  }

  static String _id3Text(Uint8List data) {
    if (data.isEmpty) return '';
    final body = data.sublist(1);
    switch (data[0]) {
      case 1 || 2:
        var little = data[0] == 1;
        var start = 0;
        if (body.length >= 2) {
          if (body[0] == 0xFF && body[1] == 0xFE) {
            little = true;
            start = 2;
          } else if (body[0] == 0xFE && body[1] == 0xFF) {
            little = false;
            start = 2;
          }
        }
        return _tidy(
          String.fromCharCodes([
            for (var i = start; i + 1 < body.length; i += 2)
              little
                  ? body[i] | (body[i + 1] << 8)
                  : (body[i] << 8) | body[i + 1],
          ]).replaceAll('\uFEFF', ''),
        );
      case 3:
        return _tidy(utf8.decode(body, allowMalformed: true));
      default:
        try {
          return _tidy(utf8.decode(body));
        } on FormatException {
          return _tidy(latin1.decode(body));
        }
    }
  }

  static String _tidy(String text) => text
      .split('\u0000')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .join(', ');

  static Uint8List _withoutPadding(Uint8List b) {
    final out = BytesBuilder(copy: false);
    for (var i = 0; i < b.length; i++) {
      out.addByte(b[i]);
      if (b[i] == 0xFF && i + 1 < b.length && b[i + 1] == 0x00) i++;
    }
    return out.takeBytes();
  }

  static int _indexOf(Uint8List b, List<int> codes) {
    outer:
    for (var i = 0; i + codes.length <= b.length; i++) {
      for (var j = 0; j < codes.length; j++) {
        if (b[i + j] != codes[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  static int _synchsafe(Uint8List b, int o) =>
      ((b[o] & 0x7F) << 21) |
      ((b[o + 1] & 0x7F) << 14) |
      ((b[o + 2] & 0x7F) << 7) |
      (b[o + 3] & 0x7F);

  static int _u32be(Uint8List b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

  static int _u32le(Uint8List b, int o) =>
      b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
}
