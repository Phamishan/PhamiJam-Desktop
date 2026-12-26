import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ytmusicapi_dart/enums.dart';
import 'package:ytmusicapi_dart/ytmusicapi_dart.dart';

class ArtistProfile {
  const ArtistProfile({
    required this.id,
    required this.name,
    required this.thumbnailUrl,
  });

  final String id;
  final String name;
  final String thumbnailUrl;

  Map<String, String> toJson() => {
    'id': id,
    'name': name,
    'thumbnailUrl': thumbnailUrl,
  };

  static ArtistProfile? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final thumb = json['thumbnailUrl'];
    if (id is! String || name is! String || thumb is! String) return null;
    return ArtistProfile(id: id, name: name, thumbnailUrl: thumb);
  }
}

class ArtistProfileService {
  ArtistProfileService._();

  static const String _prefsKey = 'phamijam.artist_profiles.v1';
  static const int _maxStored = 500;
  static const int _maxConcurrent = 3;

  static final LinkedHashMap<String, ArtistProfile> _stored = LinkedHashMap();
  static final Map<String, Future<ArtistProfile?>> _inFlight = {};
  static Future<void>? _loaded;
  static Future<YTMusic>? _ytmusic;
  static Timer? _saveTimer;
  static int _running = 0;
  static final Queue<Completer<void>> _waiting = Queue();

  static ArtistProfile? cached(String channelId, String name) =>
      _stored[_cacheKey(channelId, name)];

  static String _cacheKey(String channelId, String name) =>
      '$channelId|${artistKey(name)}';

  static Future<ArtistProfile?> resolve(String channelId, String name) async {
    await (_loaded ??= _load());
    final key = _cacheKey(channelId, name);
    final hit = _stored[key];
    if (hit != null) return hit;
    return _inFlight[key] ??= _limited(() => _resolve(channelId, name))
        .then((profile) {
          if (profile != null) {
            _stored.remove(key);
            _stored[key] = profile;
            _scheduleSave();
          }
          return profile;
        })
        .whenComplete(() => _inFlight.remove(key));
  }

  static Future<ArtistProfile?> _resolve(String channelId, String name) async {
    final wanted = artistKey(name);
    try {
      final ytmusic = await (_ytmusic ??= YTMusic.create());
      final results = await ytmusic
          .search(
            cleanArtistName(name),
            filter: SearchFilterType.artists,
            limit: 5,
          )
          .timeout(const Duration(seconds: 8));
      final artists = results.whereType<Map>().toList();
      Map? pick;
      for (final candidate in artists) {
        if (candidate['browseId'] == channelId) {
          pick = candidate;
          break;
        }
      }
      pick ??= artists
          .where((a) => artistKey('${a['artist'] ?? ''}') == wanted)
          .firstOrNull;
      if (pick != null) {
        final id = '${pick['browseId'] ?? ''}';
        final thumb = _squareThumb(pick['thumbnails']);
        if (id.isNotEmpty) {
          return ArtistProfile(
            id: id,
            name: cleanArtistName('${pick['artist'] ?? name}'),
            thumbnailUrl: thumb,
          );
        }
      }
    } catch (error) {
      Log.w('artists', 'artist search failed for "$name"', error);
    }
    return null;
  }

  static String _squareThumb(Object? thumbnails) {
    if (thumbnails is! List || thumbnails.isEmpty) return '';
    final best = thumbnails.whereType<Map>().fold<Map?>(null, (best, t) {
      final w = (t['width'] as num?) ?? 0;
      final bw = (best?['width'] as num?) ?? -1;
      return w > bw ? t : best;
    });
    final url = '${best?['url'] ?? ''}';
    if (url.isEmpty) return '';
    return url.replaceFirst(RegExp(r'=w\d+-h\d+'), '=w240-h240');
  }

  static Future<T> _limited<T>(Future<T> Function() task) async {
    if (_running >= _maxConcurrent) {
      final waiter = Completer<void>();
      _waiting.add(waiter);
      await waiter.future;
    }
    _running++;
    try {
      return await task();
    } finally {
      _running--;
      if (_waiting.isNotEmpty) _waiting.removeFirst().complete();
    }
  }

  static Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      decoded.forEach((key, value) {
        final profile = ArtistProfile.fromJson(value);
        if (key is String && profile != null) _stored[key] = profile;
      });
    } catch (error) {
      Log.w('artists', 'loading saved artist profiles failed', error);
    }
  }

  static void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () async {
      try {
        while (_stored.length > _maxStored) {
          _stored.remove(_stored.keys.first);
        }
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          _prefsKey,
          jsonEncode({
            for (final entry in _stored.entries)
              entry.key: entry.value.toJson(),
          }),
        );
      } catch (error) {
        Log.w('artists', 'saving artist profiles failed', error);
      }
    });
  }
}
