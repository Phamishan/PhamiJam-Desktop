import 'package:firebase_auth/firebase_auth.dart';
import 'package:phamijam/models/play_event.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/listening_history_service.dart';
import 'package:phamijam/services/wrapped_stats.dart';

abstract final class ListeningStats {
  static const Duration _maxAge = Duration(minutes: 5);

  static Future<List<PlayEvent>>? _events;
  static DateTime? _loadedAt;
  static String? _loadedFor;

  static Future<List<PlayEvent>> _recentYears() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final now = DateTime.now();
    final stale = _loadedAt == null || now.difference(_loadedAt!) > _maxAge;
    if (_events == null || stale || _loadedFor != uid) {
      _loadedAt = now;
      _loadedFor = uid;
      final future = _load(now);
      _events = future;
      future.catchError((Object _) {
        if (identical(_events, future)) _events = null;
        return const <PlayEvent>[];
      });
    }
    return _events!;
  }

  static void forget() => _events = null;

  static Future<List<PlayEvent>> _load(DateTime now) async {
    final years = {now.year, now.subtract(const Duration(days: 7)).year};
    final lists = await Future.wait(
      years.map(
        (year) => ListeningHistoryService.eventsSince(
          DateTime(year),
          until: DateTime(year + 1),
        ),
      ),
    );
    return [for (final list in lists) ...list];
  }

  static Future<WrappedStats> lastSevenDays() async {
    final since = DateTime.now().subtract(const Duration(days: 7));
    final events = await _recentYears();
    return WrappedStats.fromEvents(
      events.where((e) => e.startedAt.isAfter(since)).toList(),
    );
  }

  static Future<List<PlayEvent>> eventsThisYear() => _recentYears();

  static Future<int> artistPlaysThisYear({
    required String artistName,
    String? channelId,
  }) async {
    final key = artistKey(artistName);
    final year = DateTime.now().year;
    final events = await _recentYears();
    return events.where((e) {
      if (e.startedAt.year != year) return false;
      if (channelId != null &&
          channelId.isNotEmpty &&
          e.channelId == channelId) {
        return true;
      }
      return key.isNotEmpty && artistKey(e.countedArtist) == key;
    }).length;
  }

  static Future<Map<String, int>> songPlaysThisYear() async {
    final year = DateTime.now().year;
    final counts = <String, int>{};
    for (final event in await _recentYears()) {
      if (event.startedAt.year != year || event.videoId.isEmpty) continue;
      counts[event.videoId] = (counts[event.videoId] ?? 0) + 1;
    }
    return counts;
  }
}
