import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class SpotifyTrack {
  const SpotifyTrack({
    required this.title,
    required this.artists,
    required this.durationSeconds,
  });

  final String title;
  final List<String> artists;
  final int durationSeconds;

  String get artistLabel => artists.join(', ');
}

class SpotifyPlaylist {
  const SpotifyPlaylist({required this.name, required this.tracks});

  final String name;
  final List<SpotifyTrack> tracks;

  static const int maxTracks = 100;

  bool get mayBeCutOff => tracks.length >= maxTracks;
}

class SpotifyPlaylistException implements Exception {
  const SpotifyPlaylistException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SpotifyPlaylistService {
  SpotifyPlaylistService._();

  static final RegExp _playlistId = RegExp(
    r'(?:open\.spotify\.com/(?:[\w-]+/)*playlist/|spotify:playlist:)'
    r'([A-Za-z0-9]{22})(?![A-Za-z0-9])',
  );
  static final RegExp _pageData = RegExp(
    r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>',
    dotAll: true,
  );

  static String? parsePlaylistId(String link) =>
      _playlistId.firstMatch(link.trim())?.group(1);

  static Future<SpotifyPlaylist> fetch(
    String link, {
    http.Client? client,
  }) async {
    final id = parsePlaylistId(link);
    if (id == null) {
      if (link.contains('spotify.link')) {
        throw const SpotifyPlaylistException(
          'Short spotify.link addresses are not supported. Open it in your '
          'browser and copy the open.spotify.com address instead.',
        );
      }
      throw const SpotifyPlaylistException(
        "That doesn't look like a Spotify playlist link.",
      );
    }

    final uri = Uri.https('open.spotify.com', '/embed/playlist/$id');
    final http.Response response;
    try {
      response = await (client?.get(uri) ?? http.get(uri)).timeout(
        const Duration(seconds: 20),
      );
    } catch (_) {
      throw const SpotifyPlaylistException(
        "Couldn't reach Spotify. Check your connection and try again.",
      );
    }
    if (response.statusCode == 404) throw _notFound;
    if (response.statusCode != 200) {
      throw SpotifyPlaylistException(
        'Spotify returned an error (${response.statusCode}). Try again later.',
      );
    }
    return parsePage(utf8.decode(response.bodyBytes, allowMalformed: true));
  }

  static const _notFound = SpotifyPlaylistException(
    'Spotify could not find that playlist. It may be private or deleted.',
  );
  static const _unreadable = SpotifyPlaylistException(
    "Couldn't read that playlist. Spotify may have changed its page.",
  );

  static SpotifyPlaylist parsePage(String html) {
    final Object? decoded;
    try {
      decoded = jsonDecode(_pageData.firstMatch(html)?.group(1) ?? '');
    } on FormatException {
      throw _unreadable;
    }

    final page = _child(_child(decoded, 'props'), 'pageProps');
    if (_child(page, 'status') == 404) throw _notFound;

    final entity = _child(_child(_child(page, 'state'), 'data'), 'entity');
    final rawTracks = _child(entity, 'trackList');
    if (rawTracks is! List) throw _unreadable;

    final tracks = <SpotifyTrack>[];
    for (final raw in rawTracks) {
      if (raw is! Map || raw['entityType'] != 'track') continue;
      final title = '${raw['title'] ?? ''}'.trim();
      if (title.isEmpty) continue;
      tracks.add(
        SpotifyTrack(
          title: title,
          artists: _splitArtists('${raw['subtitle'] ?? ''}'),
          durationSeconds: ((raw['duration'] as num?) ?? 0) ~/ 1000,
        ),
      );
    }

    final name = '${_child(entity, 'name') ?? ''}'.trim();
    return SpotifyPlaylist(
      name: name.isEmpty ? 'Spotify playlist' : name,
      tracks: tracks,
    );
  }

  static List<String> _splitArtists(String subtitle) => subtitle
      .split(',\u00a0')
      .map((name) => name.replaceAll('\u00a0', ' ').trim())
      .where((name) => name.isNotEmpty)
      .toList();

  static Object? _child(Object? node, String key) =>
      node is Map ? node[key] : null;
}
