import 'package:phamijam/models/play_event.dart';
import 'package:phamijam/services/artist_name.dart';

class WrappedEntry {
  final String name;
  final String subtitle;
  final String thumbnailUrl;
  final int plays;
  final int listenedMs;
  final String? channelId;

  const WrappedEntry({
    required this.name,
    required this.subtitle,
    required this.thumbnailUrl,
    required this.plays,
    required this.listenedMs,
    this.channelId,
  });

  int get minutes => listenedMs ~/ 60000;
}

class WrappedStats {
  final int totalPlays;
  final int totalMs;
  final int uniqueTracks;
  final int uniqueArtists;
  final List<WrappedEntry> topTracks;
  final List<WrappedEntry> topArtists;
  final String busiestDay;
  final int longestStreakDays;
  final int topArtistPercent;
  final List<int> msByHour;
  final List<int> msByWeekday;

  const WrappedStats({
    required this.totalPlays,
    required this.totalMs,
    required this.uniqueTracks,
    required this.uniqueArtists,
    required this.topTracks,
    required this.topArtists,
    required this.busiestDay,
    required this.longestStreakDays,
    required this.topArtistPercent,
    required this.msByHour,
    required this.msByWeekday,
  });

  int get totalMinutes => totalMs ~/ 60000;
  bool get isEmpty => totalPlays == 0;

  static const List<String> dayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  static String formatHour(int hour) => '${hour.toString().padLeft(2, '0')}:00';

  factory WrappedStats.fromEvents(List<PlayEvent> events) {
    if (events.isEmpty) {
      return const WrappedStats(
        totalPlays: 0,
        totalMs: 0,
        uniqueTracks: 0,
        uniqueArtists: 0,
        topTracks: [],
        topArtists: [],
        busiestDay: '',
        longestStreakDays: 0,
        topArtistPercent: 0,
        msByHour: [],
        msByWeekday: [],
      );
    }

    var totalMs = 0;
    final byTrack = <String, List<PlayEvent>>{};
    final byArtist = <String, List<PlayEvent>>{};
    final msByWeekday = <int, int>{};
    final msByHour = <int, int>{};
    final daysListened = <int>{};
    final artistSpellings = <String, Map<String, int>>{};

    for (final event in events) {
      totalMs += event.listenedMs;
      byTrack.putIfAbsent(event.videoId, () => []).add(event);
      final artist = event.countedArtist;
      if (!isUnknownArtist(artist)) {
        final key = artistKey(artist);
        byArtist.putIfAbsent(key, () => []).add(event);
        final spellings = artistSpellings.putIfAbsent(key, () => {});
        final clean = cleanArtistName(artist);
        final score = clean == artist.trim() ? 1000000 : 0;
        spellings[clean] = (spellings[clean] ?? score) + 1;
      }
      final weekday = event.startedAt.weekday;
      msByWeekday[weekday] = (msByWeekday[weekday] ?? 0) + event.listenedMs;
      final hour = event.startedAt.hour;
      msByHour[hour] = (msByHour[hour] ?? 0) + event.listenedMs;
      final day = event.startedAt;
      daysListened.add(day.year * 10000 + day.month * 100 + day.day);
    }

    List<WrappedEntry> rank(
      Map<String, List<PlayEvent>> groups,
      WrappedEntry Function(String key, List<PlayEvent> plays) build,
    ) {
      final entries = groups.entries.map((e) => build(e.key, e.value)).toList();
      entries.sort((a, b) {
        final byPlays = b.plays.compareTo(a.plays);
        return byPlays != 0 ? byPlays : b.listenedMs.compareTo(a.listenedMs);
      });
      return entries.take(5).toList();
    }

    int sumMs(List<PlayEvent> plays) =>
        plays.fold(0, (sum, e) => sum + e.listenedMs);

    final topTracks = rank(byTrack, (videoId, plays) {
      final latest = plays.last;
      return WrappedEntry(
        name: latest.title,
        subtitle: cleanArtistName(latest.artist),
        thumbnailUrl: latest.thumbnailUrl,
        plays: plays.length,
        listenedMs: sumMs(plays),
      );
    });

    String bestSpelling(String key) {
      final spellings = artistSpellings[key]!.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      return spellings.first.key;
    }

    final topArtists = rank(byArtist, (key, plays) {
      final latest = plays.last;
      return WrappedEntry(
        name: bestSpelling(key),
        subtitle: '${plays.length} plays',
        thumbnailUrl: latest.thumbnailUrl,
        plays: plays.length,
        listenedMs: sumMs(plays),
        channelId: plays
            .map((e) => e.channelId ?? '')
            .where((id) => id.isNotEmpty)
            .lastOrNull,
      );
    });

    int busiestKey(Map<int, int> map) =>
        map.entries.reduce((a, b) => b.value > a.value ? b : a).key;

    final sortedDays = daysListened.toList()..sort();
    var longestStreak = 0;
    var streak = 0;
    DateTime? previousDay;
    for (final key in sortedDays) {
      final day = DateTime(key ~/ 10000, (key ~/ 100) % 100, key % 100);
      if (previousDay != null && day.difference(previousDay).inDays == 1) {
        streak++;
      } else {
        streak = 1;
      }
      if (streak > longestStreak) longestStreak = streak;
      previousDay = day;
    }

    final topArtistMs = topArtists.isEmpty ? 0 : topArtists.first.listenedMs;

    return WrappedStats(
      totalPlays: events.length,
      totalMs: totalMs,
      uniqueTracks: byTrack.length,
      uniqueArtists: byArtist.length,
      topTracks: topTracks,
      topArtists: topArtists,
      busiestDay: dayNames[busiestKey(msByWeekday) - 1],
      longestStreakDays: longestStreak,
      topArtistPercent: totalMs == 0 ? 0 : (topArtistMs * 100 ~/ totalMs),
      msByHour: [for (var h = 0; h < 24; h++) msByHour[h] ?? 0],
      msByWeekday: [for (var d = 1; d <= 7; d++) msByWeekday[d] ?? 0],
    );
  }
}

class ListeningBucket {
  const ListeningBucket({
    required this.label,
    required this.name,
    required this.phrase,
    required this.ms,
  });

  final String label;
  final String name;
  final String phrase;
  final int ms;

  int get minutes => ms ~/ 60000;

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static List<ListeningBucket> over(
    List<PlayEvent> events,
    DateTime from,
    DateTime to,
  ) {
    final days = to.difference(from).inHours / 24;
    final lastDay = to.subtract(const Duration(hours: 1));
    final months =
        (lastDay.year - from.year) * 12 + lastDay.month - from.month + 1;

    final totals = <int, int>{};
    void count(int Function(DateTime at) keyOf) {
      for (final event in events) {
        final key = keyOf(event.startedAt);
        totals[key] = (totals[key] ?? 0) + event.listenedMs;
      }
    }

    if (days <= 45) {
      count((at) => at.year * 10000 + at.month * 100 + at.day);
      final length = days.round();
      return List.generate(length, (i) {
        final day = DateTime(from.year, from.month, from.day + i);
        final date = '${day.day} ${_months[day.month - 1]}';
        final weekday = WrappedStats.dayNames[day.weekday - 1];
        final isWeek = length <= 7;
        return ListeningBucket(
          label: isWeek
              ? weekday.substring(0, 3)
              : (length - 1 - i) % 5 == 0
              ? '${day.day} ${_months[day.month - 1].substring(0, 3)}'
              : '',
          name: isWeek ? weekday : date,
          phrase: 'on ${isWeek ? weekday : date}',
          ms: totals[day.year * 10000 + day.month * 100 + day.day] ?? 0,
        );
      });
    }

    if (months <= 36) {
      count((at) => at.year * 100 + at.month);
      return List.generate(months, (i) {
        final month = DateTime(from.year, from.month + i);
        final name = _months[month.month - 1];
        final named = months <= 12 ? name : '$name ${month.year}';
        return ListeningBucket(
          label: months <= 12
              ? name.substring(0, 3)
              : month.month == 1 || i == 0
              ? '${month.year}'
              : '',
          name: named,
          phrase: 'in $named',
          ms: totals[month.year * 100 + month.month] ?? 0,
        );
      });
    }

    count((at) => at.year);
    return [
      for (var year = from.year; year <= lastDay.year; year++)
        ListeningBucket(
          label: '$year',
          name: '$year',
          phrase: 'in $year',
          ms: totals[year] ?? 0,
        ),
    ];
  }
}
