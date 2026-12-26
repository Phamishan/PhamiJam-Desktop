import 'dart:async';
import 'dart:math';

import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/spotify_playlist_service.dart';
import 'package:ytmusicapi_dart/enums.dart';
import 'package:ytmusicapi_dart/ytmusicapi_dart.dart';

class SongCandidate {
  const SongCandidate({
    required this.videoId,
    required this.title,
    required this.artists,
    required this.artistId,
    required this.thumbnailUrl,
    required this.durationSeconds,
    this.score = 0,
  });

  final String videoId;
  final String title;
  final List<String> artists;
  final String artistId;
  final String thumbnailUrl;
  final int durationSeconds;
  final double score;

  String get artistLabel => artists.join(', ');

  SongCandidate withScore(double score) => SongCandidate(
    videoId: videoId,
    title: title,
    artists: artists,
    artistId: artistId,
    thumbnailUrl: thumbnailUrl,
    durationSeconds: durationSeconds,
    score: score,
  );

  Map<String, dynamic> toSong() => {
    'videoId': videoId,
    'title': title,
    'artist': artists.isEmpty ? '' : artists.first,
    'artistId': artistId,
    'thumbnailUrl': thumbnailUrl,
    'durationSeconds': durationSeconds,
  };

  static SongCandidate? fromSearchResult(Object? raw) {
    if (raw is! Map) return null;
    final videoId = raw['videoId'];
    final title = '${raw['title'] ?? ''}'.trim();
    if (videoId is! String || videoId.isEmpty || title.isEmpty) return null;

    final rawArtists = raw['artists'];
    final artists = rawArtists is List
        ? rawArtists.whereType<Map>().toList()
        : const <Map>[];
    final thumbnails = raw['thumbnails'];
    final thumbnail = thumbnails is List
        ? thumbnails.whereType<Map>().lastOrNull
        : null;
    final duration = raw['duration_seconds'];
    return SongCandidate(
      videoId: videoId,
      title: title,
      artists: [
        for (final artist in artists)
          if ('${artist['name'] ?? ''}'.trim().isNotEmpty)
            cleanArtistName('${artist['name']}'),
      ],
      artistId: '${artists.firstOrNull?['id'] ?? ''}',
      thumbnailUrl: '${thumbnail?['url'] ?? ''}',
      durationSeconds: duration is num ? duration.toInt() : 0,
    );
  }
}

class SongMatchService {
  SongMatchService._();

  static const double confidentScore = 0.8;
  static const double minimumScore = 0.45;
  static const int _maxCandidates = 6;
  static Future<YTMusic>? _ytmusic;

  static Future<YTMusic> _client() =>
      _ytmusic ??= YTMusic.create().catchError((Object error) {
        _ytmusic = null;
        throw error;
      });

  static Future<List<SongCandidate>> findCandidates(SpotifyTrack track) async {
    final artist = track.artists.firstOrNull ?? '';
    final songs = await _search(
      '${track.title} $artist',
      SearchFilterType.songs,
    );
    final ranked = rank(track, songs);
    if (ranked.isNotEmpty && ranked.first.score >= confidentScore) {
      return ranked;
    }
    final videos = await _search(
      '${_withoutNoise(track.title)} $artist',
      SearchFilterType.videos,
    );
    return rank(track, [...songs, ...videos]);
  }

  static Future<List<SongCandidate>> _search(
    String query,
    SearchFilterType filter,
  ) async {
    Future<List<SongCandidate>> attempt() async {
      final client = _client();
      try {
        final results = await (await client)
            .search(query.trim(), filter: filter, limit: 10)
            .timeout(const Duration(seconds: 10));
        return results
            .map(SongCandidate.fromSearchResult)
            .whereType<SongCandidate>()
            .toList();
      } on TimeoutException {
        if (identical(client, _ytmusic)) _ytmusic = null;
        rethrow;
      }
    }

    try {
      return await attempt();
    } on TimeoutException {
      return attempt();
    }
  }

  static List<SongCandidate> rank(
    SpotifyTrack track,
    List<SongCandidate> candidates,
  ) {
    final seen = <String>{};
    final scored = [
      for (final candidate in candidates)
        if (seen.add(candidate.videoId))
          candidate.withScore(score(track, candidate)),
    ].where((c) => c.score >= minimumScore).toList();
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(_maxCandidates).toList();
  }

  static double score(SpotifyTrack track, SongCandidate candidate) {
    final title = _similarity(
      _words(_withoutNoise(track.title)),
      _words(_withoutNoise(candidate.title)),
    );
    final artist = _artistScore(track.artists, candidate);

    final double length;
    if (track.durationSeconds <= 0 || candidate.durationSeconds <= 0) {
      length = 0.5;
    } else {
      final gap = (track.durationSeconds - candidate.durationSeconds).abs();
      length = gap <= 3 ? 1 : max(0, 1 - (gap - 3) / 27);
    }

    final wantedVersion = _versionWords(track.title);
    final foundVersion = _versionWords(candidate.title);
    final differences =
        wantedVersion.difference(foundVersion).length +
        foundVersion.difference(wantedVersion).length;

    var total = 0.45 * title + 0.35 * artist + 0.2 * length;
    total -= 0.3 * differences;
    if (artist < 0.5) total = min(total, confidentScore - 0.01);
    return total.clamp(0, 1).toDouble();
  }

  static double _artistScore(List<String> wanted, SongCandidate candidate) {
    if (wanted.isEmpty) return 0.5;
    final wantedKeys = wanted.map(_artistKey).toSet();
    final foundKeys = candidate.artists.map(_artistKey).toSet();
    if (wantedKeys.intersection(foundKeys).isNotEmpty) return 1;

    final titleWords = _words(candidate.title).toSet();
    final mainArtist = _words(wanted.first);
    if (mainArtist.isNotEmpty && mainArtist.every(titleWords.contains)) {
      return 0.7;
    }
    return _similarity(
      _words(wanted.join(' ')),
      _words(candidate.artists.join(' ')),
    );
  }

  static String _artistKey(String name) => _words(artistKey(name)).join();

  static double _similarity(List<String> a, List<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    if (a.join() == b.join()) return 1;
    final setA = a.toSet();
    final setB = b.toSet();
    return 2 * setA.intersection(setB).length / (setA.length + setB.length);
  }

  static final RegExp _brackets = RegExp(r'\(([^)]*)\)|\[([^\]]*)\]');
  static final RegExp _noise = RegExp(
    r'^\s*(feat\b|ft\b|featuring\b|with\s|from\s|prod\b|official\b|lyrics?\b|'
    r'audio\b|video\b|hd\b|hq\b|4k\b|explicit\b)|remaster|\bversion originale\b',
    caseSensitive: false,
  );
  static final RegExp _trailingFeature = RegExp(
    r'\s(feat|ft)\.?\s.*$',
    caseSensitive: false,
  );

  static String _withoutNoise(String title) {
    var result = title.replaceAllMapped(_brackets, (match) {
      final inner = match.group(1) ?? match.group(2) ?? '';
      return _noise.hasMatch(inner) ? ' ' : ' $inner ';
    });
    final parts = result.split(RegExp(r'\s[-–—]\s'));
    result = [
      parts.first,
      ...parts.skip(1).where((part) => !_noise.hasMatch(part)),
    ].join(' ');
    result = result.replaceFirst(_trailingFeature, '').trim();
    return result.isEmpty ? title : result;
  }

  static const Set<String> _versions = {
    'live',
    'remix',
    'acoustic',
    'instrumental',
    'karaoke',
    'cover',
    'demo',
    'slowed',
    'sped',
    'nightcore',
    'unplugged',
    '8d',
    'mashup',
    'tribute',
  };

  static Set<String> _versionWords(String title) {
    final extras = StringBuffer();
    for (final match in _brackets.allMatches(title)) {
      extras.write(' ${match.group(1) ?? match.group(2) ?? ''}');
    }
    final parts = title
        .replaceAll(_brackets, ' ')
        .split(RegExp(r'\s[-–—]\s'))
        .skip(1);
    extras.write(' ${parts.join(' ')}');
    return _words(extras.toString()).toSet().intersection(_versions);
  }

  static const String _accented =
      'àáâãäåāăąçćčďđèéêëēėęěğìíîïīįıłñńňòóôõöøōőřśšşșťțùúûüūůűųýÿźżž';
  static const String _plain =
      'aaaaaaaaacccddeeeeeeeegiiiiiiilnnnoooooooorsssstt'
      'uuuuuuuuyyzzz';

  static List<String> _words(String text) {
    final buffer = StringBuffer();
    for (final char in text.toLowerCase().split('')) {
      final index = _accented.indexOf(char);
      buffer.write(index < 0 ? char : _plain[index]);
    }
    return buffer
        .toString()
        .replaceAll(RegExp("['’`.]"), '')
        .replaceAll('&', ' and ')
        .split(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true))
        .where((word) => word.isNotEmpty)
        .toList();
  }
}
