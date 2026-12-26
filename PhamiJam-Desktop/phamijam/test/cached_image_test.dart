import 'package:flutter_test/flutter_test.dart';
import 'package:phamijam/widgets/cached_image.dart';

void main() {
  test('letterboxed YouTube thumbnails are recognised', () {
    for (final url in [
      'https://i.ytimg.com/vi/abc123/hqdefault.jpg',
      'https://i.ytimg.com/vi/abc123/default.jpg',
      'https://i.ytimg.com/vi/abc123/sddefault.jpg',
      'https://i1.ytimg.com/vi/abc123/0.jpg',
      'https://i.ytimg.com/vi_webp/abc123/hqdefault.webp',
    ]) {
      expect(CachedImage.isLetterboxedYouTube(url), isTrue, reason: url);
    }
  });

  test('thumbnails without black bars are left alone', () {
    for (final url in [
      'https://i.ytimg.com/vi/abc123/mqdefault.jpg',
      'https://i.ytimg.com/vi/abc123/maxresdefault.jpg',
      'https://i.ytimg.com/vi/abc123/hq720.jpg',
      'https://i.ytimg.com/vi/abc123/hqdefault.jpg?sqp=-oaymwEj&rs=AOn4',
      'https://lh3.googleusercontent.com/abc=w120-h120-l90-rj',
      '',
    ]) {
      expect(CachedImage.isLetterboxedYouTube(url), isFalse, reason: url);
    }
  });
}
