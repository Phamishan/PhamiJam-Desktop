import 'package:phamijam/services/artist_name.dart';

const String unknownArtistName = 'Unknown artist';

typedef SongNames = ({String title, String artist});

typedef ArtistDirectory = Map<String, String>;

class DriveSongName {
  const DriveSongName({
    required this.title,
    required this.artist,
    required this.mainArtist,
  });

  final String title;
  final String artist;
  final String mainArtist;
}

DriveSongName resolveDriveSongName({
  required String fileName,
  SongNames? edit,
  SongNames? tags,
  ArtistDirectory heard = const {},
  ArtistDirectory known = const {},
  ArtistDirectory repeated = const {},
}) {
  String? find(String name) {
    final key = artistKey(name);
    return heard[key] ?? known[key];
  }

  String? findAny(String name) => find(name) ?? repeated[artistKey(name)];

  DriveSongName result(String title, String? artist) {
    final credit = artist == null || isUnknownArtist(artist)
        ? unknownArtistName
        : artist;
    return DriveSongName(
      title: title,
      artist: credit,
      mainArtist: mainArtistOf(credit, findAny),
    );
  }

  final name = tidyFileName(fileName);
  if (edit != null) {
    return result(edit.title.isEmpty ? name : edit.title, edit.artist);
  }

  final fromName = _readName(name, find, findAny);
  if (tags != null) {
    final tagArtist = _usableTagArtist(tags.artist);
    if (tagArtist != null) {
      final isStranger =
          _knownPart(tagArtist, (n) => heard[artistKey(n)]) == null;
      final nameArtist = fromName.artist;
      final nameIsHeard =
          nameArtist != null &&
          _knownPart(nameArtist, (n) => heard[artistKey(n)]) != null;
      if (!isStranger || !nameIsHeard) {
        final title = tags.title.isEmpty ? fromName.title : tags.title;
        return result(_withoutArtist(title, tagArtist), tagArtist);
      }
    } else if (tags.title.isNotEmpty && fromName.artist == null) {
      final fromTitle = _readName(tidyFileName(tags.title), find, findAny);
      if (fromTitle.artist != null) {
        return result(fromTitle.title, fromTitle.artist);
      }
    }
  }
  return result(fromName.title, fromName.artist);
}

final RegExp _feature = RegExp(
  r'\s*[\(\[]?\b(?:feat|ft|featuring)\b\.?\s.*$',
  caseSensitive: false,
);
final RegExp _joiner = RegExp(
  r'\s*[,;/&+]\s*|\s+(?:x|and|with|vs\.?)\s+',
  caseSensitive: false,
);

String mainArtistOf(String credit, String? Function(String name) find) {
  final whole = cleanArtistName(credit.replaceFirst(_feature, ''));
  if (whole.isEmpty) return credit;
  return _knownPart(whole, find) ?? whole;
}

String? _knownPart(String credit, String? Function(String name) find) {
  final whole = cleanArtistName(credit.replaceFirst(_feature, ''));
  for (final joiner in _joiner.allMatches(whole)) {
    final first = whole.substring(0, joiner.start).trim();
    if (first.isEmpty) continue;
    final match = find(first);
    if (match != null) return match;
  }
  return find(whole);
}

final RegExp _separator = RegExp(r'\s*[–—]\s*|\s+-\s*|\s*-\s+|\s+[|~]\s+');
final RegExp _videoId = RegExp(r'\s*\[(?=[\w-]*[\d_-])[\w-]{11}\]$');
final RegExp _trackNumber = RegExp(r'^(?:\d{1,3}\.\s*(?=\D)|0\d\s+(?=[^\s-]))');
final RegExp _dashedTrackNumber = RegExp(r'^\d{1,3}\s*-\s+(?=.*\s-\s)');

String tidyFileName(String name) {
  var tidy = name.trim();
  if (!tidy.contains(' ')) tidy = tidy.replaceAll('_', ' ');
  tidy = tidy
      .replaceFirst(_videoId, '')
      .replaceFirst(_trackNumber, '')
      .replaceFirst(_dashedTrackNumber, '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return tidy.isEmpty ? name.trim() : tidy;
}

List<String> splitName(String name) {
  final parts = <String>[];
  var start = 0;
  for (final match in _separator.allMatches(name)) {
    final before = name.substring(0, match.start);
    final open = RegExp(r'[\(\[]').allMatches(before).length;
    final closed = RegExp(r'[\)\]]').allMatches(before).length;
    if (open > closed) continue;
    parts.add(name.substring(start, match.start).trim());
    start = match.end;
  }
  parts.add(name.substring(start).trim());
  return parts.where((part) => part.isNotEmpty).toList();
}

typedef _NameGuess = ({String title, String? artist});

_NameGuess _readName(
  String name,
  String? Function(String) find,
  String? Function(String) findAny,
) {
  final parts = splitName(name);
  if (parts.length < 2) return _readUnsplitName(name, find);

  var index = 0;
  if (_knownPart(parts.first, findAny) == null) {
    final later = parts.indexWhere((part) => _knownPart(part, find) != null);
    if (later > 0) index = later;
  }
  final artist = parts.removeAt(index);
  return (title: parts.join(' - '), artist: findAny(artist) ?? artist);
}

final RegExp _by = RegExp(
  r'^(.+?)\s+by\s+(.+?)(\s*[\(\[].*)?$',
  caseSensitive: false,
);
final RegExp _trailingBrackets = RegExp(r'(?:\s*[\(\[][^\)\]]*[\)\]])+$');

_NameGuess _readUnsplitName(String name, String? Function(String) find) {
  final by = _by.firstMatch(name);
  if (by != null) {
    final artist = _knownPart(by[2]!, find);
    if (artist != null) {
      return (title: '${by[1]}${by[3] ?? ''}', artist: find(by[2]!) ?? by[2]!);
    }
  }

  String? multiWord(Iterable<String> words) {
    final match = find(words.join(' '));
    return match != null && match.contains(' ') ? match : null;
  }

  final brackets = _trailingBrackets.stringMatch(name) ?? '';
  final base = name.substring(0, name.length - brackets.length);
  final words = base
      .split(base.contains(' ') ? RegExp(r'\s+') : RegExp(r'[\s-]+'))
      .where((word) => word.isNotEmpty)
      .toList();
  for (var count = words.length - 1; count > 0; count--) {
    final start = multiWord(words.take(count));
    if (start != null) {
      final rest = words.skip(count).join(' ');
      final isCredit = RegExp(
        r'^(?:[,;/&+]|(?:x|and|with|feat|ft|featuring)\b)',
        caseSensitive: false,
      ).hasMatch(rest);
      return (title: isCredit ? name : '$rest$brackets', artist: start);
    }
    final end = multiWord(words.skip(words.length - count));
    if (end != null) {
      final rest = words.take(words.length - count).join(' ');
      return (title: '$rest$brackets', artist: end);
    }
  }
  return (title: name, artist: null);
}

final RegExp _webAddress = RegExp(
  r'https?:|www\.|\.(?:com|net|org|info|cc|to|io|me|ru|co|biz|xyz)\b',
  caseSensitive: false,
);

String? _usableTagArtist(String artist) {
  final name = cleanArtistName(artist);
  if (isUnknownArtist(name)) return null;
  if (_webAddress.hasMatch(name)) return null;
  final key = artistKey(name);
  return key == 'variousartists' || key == 'unknown' || key == 'youtube'
      ? null
      : name;
}

String _withoutArtist(String title, String artist) {
  final parts = splitName(title);
  if (parts.length < 2) return title;
  final key = artistKey(artist);
  final index = parts.indexWhere((part) => artistKey(part) == key);
  if (index < 0) return title;
  parts.removeAt(index);
  return parts.join(' - ');
}
