import 'package:phamijam/models/play_event.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/autoplay_service.dart';
import 'package:phamijam/services/listening_stats.dart';
import 'package:ytmusicapi_dart/ytmusicapi_dart.dart';

typedef ChartCountry = ({String code, String name});
typedef Chart = ({String title, String playlistId});

class ChartsPage {
  const ChartsPage({
    required this.countries,
    required this.selectedCountry,
    required this.charts,
  });

  final List<ChartCountry> countries;
  final String selectedCountry;
  final List<Chart> charts;
}

class DiscoverService {
  DiscoverService._();

  static const Duration _maxAge = Duration(hours: 1);
  static const Duration _timeout = Duration(seconds: 20);
  static Future<YTMusic>? _ytmusic;
  static final Map<String, ({DateTime at, Future<Object> value})> _cache = {};

  static Future<YTMusic> _client() =>
      _ytmusic ??= YTMusic.create().catchError((Object error) {
        _ytmusic = null;
        throw error;
      });

  static void clearCache() {
    _cache.clear();
    _ytmusic = null;
  }

  static Future<T> _cached<T extends Object>(
    String key,
    Future<T> Function() load,
  ) {
    final hit = _cache[key];
    if (hit != null && DateTime.now().difference(hit.at) < _maxAge) {
      return hit.value.then((value) => value as T);
    }
    final future = load();
    _cache[key] = (at: DateTime.now(), value: future);
    return future.catchError((Object error) {
      _cache.remove(key);
      throw error;
    });
  }

  static Future<ChartsPage> fetchCharts({String? country}) =>
      _cached('charts:${country ?? ''}', () async {
        final response = await (await _client())
            .sendRequest('browse', {
              'browseId': 'FEmusic_charts',
              if (country != null)
                'formData': {
                  'selectedValues': [country],
                },
            })
            .timeout(_timeout);
        return parseCharts(response);
      });

  static ChartsPage parseCharts(Map<String, dynamic> response) {
    final names = <String, String>{};
    final codes = <String, String>{};
    final charts = <Chart>[];
    var selected = '';

    void walk(Object? node) {
      if (node is List) {
        node.forEach(walk);
        return;
      }
      if (node is! Map) return;

      final menuItem = node['musicMultiSelectMenuItemRenderer'];
      if (menuItem is Map) {
        final key = menuItem['formItemEntityKey'];
        final name = _text(menuItem['title']);
        if (key is String && name.isNotEmpty) names[key] = name;
      }
      final choice = node['musicFormBooleanChoice'];
      if (choice is Map) {
        final key = choice['id'];
        final code = choice['opaqueToken'];
        if (key is String && code is String && code.isNotEmpty) {
          codes[key] = code;
          if (choice['selected'] == true) selected = code;
        }
      }
      final card = node['musicTwoRowItemRenderer'];
      if (card is Map) {
        final navigation = card['navigationEndpoint'];
        final browse = navigation is Map ? navigation['browseEndpoint'] : null;
        final id = browse is Map ? browse['browseId'] : null;
        final title = _text(card['title']);
        if (id is String && id.startsWith('VL') && title.isNotEmpty) {
          charts.add((title: title, playlistId: id.substring(2)));
        }
      }
      node.values.forEach(walk);
    }

    walk(response);
    final countries = <ChartCountry>[
      for (final entry in names.entries)
        if (codes[entry.key] != null)
          (code: codes[entry.key]!, name: entry.value),
    ];
    final country = countries
        .where((c) => c.code == selected)
        .map((c) => c.name)
        .firstOrNull;
    return ChartsPage(
      countries: countries,
      selectedCountry: selected,
      charts: [
        for (final chart in charts)
          (
            title: _withoutCountry(chart.title, country),
            playlistId: chart.playlistId,
          ),
      ],
    );
  }

  static String _text(Object? node) {
    final runs = node is Map ? node['runs'] : null;
    if (runs is! List) return '';
    return runs.whereType<Map>().map((run) => run['text'] ?? '').join().trim();
  }

  static String _withoutCountry(String title, String? country) {
    if (country == null || !title.endsWith(country)) return title;
    final short = title
        .substring(0, title.length - country.length)
        .replaceFirst(RegExp(r'[\s\-–]+$'), '');
    return short.isEmpty ? title : short;
  }

  static Future<List<Map<String, dynamic>>> fetchChartSongs(
    String playlistId,
  ) => _cached('chart:$playlistId', () async {
    final playlist = await (await _client())
        .getPlaylist(playlistId, limit: 100)
        .timeout(_timeout);
    final tracks = playlist['tracks'];
    return [
      if (tracks is List)
        for (final track in tracks) ?_songFromTrack(track),
    ];
  });

  static Map<String, dynamic>? _songFromTrack(Object? track) {
    if (track is! Map) return null;
    final videoId = track['videoId'];
    if (videoId is! String || videoId.isEmpty) return null;
    final artists = track['artists'];
    final names = artists is List
        ? artists.whereType<Map>().toList()
        : const <Map>[];
    return {
      'videoId': videoId,
      'title': '${track['title'] ?? 'Unknown song'}',
      'artist': cleanArtistName('${names.firstOrNull?['name'] ?? ''}'),
      'artistId': '${names.firstOrNull?['id'] ?? ''}',
      'thumbnailUrl': _thumbnail(videoId),
      'durationSeconds': (track['duration_seconds'] as num?)?.toInt() ?? 0,
    };
  }

  static String _thumbnail(String videoId) =>
      'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';

  static Future<List<PlayEvent>> fetchMixSeeds() async => pickMixSeeds(
    await ListeningStats.eventsThisYear(),
    since: DateTime.now().subtract(const Duration(days: 60)),
  );

  static List<PlayEvent> pickMixSeeds(
    List<PlayEvent> events, {
    required DateTime since,
    int limit = 6,
  }) {
    final byArtist = <String, List<PlayEvent>>{};
    for (final event in events) {
      if (event.startedAt.isBefore(since) ||
          event.videoId.isEmpty ||
          event.videoId.contains(':') ||
          isUnknownArtist(event.artist)) {
        continue;
      }
      byArtist.putIfAbsent(artistKey(event.artist), () => []).add(event);
    }
    final artists = byArtist.values.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return [for (final plays in artists.take(limit)) _mostPlayed(plays)];
  }

  static PlayEvent _mostPlayed(List<PlayEvent> plays) {
    final counts = <String, int>{};
    for (final play in plays) {
      counts[play.videoId] = (counts[play.videoId] ?? 0) + 1;
    }
    return plays.reduce(
      (best, play) =>
          counts[play.videoId]! > counts[best.videoId]! ? play : best,
    );
  }

  static Future<List<Map<String, dynamic>>> fetchMix(PlayEvent seed) =>
      _cached('mix:${seed.videoId}', () async {
        final songs = await AutoplayService.fetchAutoplayContinuation(
          await _client(),
          seed.videoId,
          limit: 30,
        ).timeout(_timeout);
        if (songs.isEmpty) throw StateError('No songs came back for the mix.');
        return [
          {
            'videoId': seed.videoId,
            'title': seed.title,
            'artist': cleanArtistName(seed.artist),
            'artistId': seed.channelId ?? '',
            'thumbnailUrl': seed.thumbnailUrl,
            'durationSeconds': 0,
          },
          for (final song in songs)
            {
              'videoId': song['videoId'],
              'title': song['songName'],
              'artist': cleanArtistName('${song['artistName']}'),
              'artistId': song['artistId'] ?? '',
              'thumbnailUrl': _thumbnail('${song['videoId']}'),
              'durationSeconds': song['durationSeconds'],
            },
        ];
      });
}
