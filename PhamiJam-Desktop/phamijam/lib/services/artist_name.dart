String cleanArtistName(String raw) {
  final name = raw.trim();
  final cleaned = name
      .replaceFirst(RegExp(r'\s*[-–—]\s*topic$', caseSensitive: false), '')
      .replaceFirst(RegExp(r'\s*vevo$', caseSensitive: false), '')
      .trim();
  return cleaned.isEmpty ? name : cleaned;
}

String artistKey(String raw) =>
    cleanArtistName(raw).toLowerCase().replaceAll(RegExp(r'[\s\-_.]+'), '');

bool isUnknownArtist(String raw) {
  final key = artistKey(raw);
  return key.isEmpty || key == 'unknownartist';
}
