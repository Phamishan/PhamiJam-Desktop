import 'package:flutter_test/flutter_test.dart';
import 'package:phamijam/services/drive_audio_cache.dart';

List<int> bytes(String text, [List<int> prefix = const []]) => [
  ...prefix,
  ...text.codeUnits,
  ...List.filled(8, 0),
];

void main() {
  group('DriveAudioCache.extensionFor', () {
    test('recognises files from their first bytes', () {
      expect(DriveAudioCache.extensionFor(bytes('ID3'), null), 'mp3');
      expect(
        DriveAudioCache.extensionFor(bytes('ftypM4A ', [0, 0, 0, 32]), null),
        'm4a',
      );
      expect(DriveAudioCache.extensionFor(bytes('RIFF'), null), 'wav');
      expect(DriveAudioCache.extensionFor(bytes('fLaC'), null), 'flac');
      expect(DriveAudioCache.extensionFor(bytes('OggS'), null), 'ogg');
      expect(
        DriveAudioCache.extensionFor([0xFF, 0xFB, 0x90, 0x00], null),
        'mp3',
      );
      expect(
        DriveAudioCache.extensionFor([0xFF, 0xF1, 0x50, 0x80], null),
        'aac',
      );
    });

    test('falls back to the content type, then mp3', () {
      expect(DriveAudioCache.extensionFor(const [], 'audio/x-m4a'), 'm4a');
      expect(DriveAudioCache.extensionFor(const [], 'audio/flac'), 'flac');
      expect(
        DriveAudioCache.extensionFor(const [], 'application/octet-stream'),
        'mp3',
      );
    });
  });
}
