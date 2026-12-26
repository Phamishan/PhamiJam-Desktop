import 'package:flutter_test/flutter_test.dart';
import 'package:phamijam/models/play_event.dart';
import 'package:phamijam/services/wrapped_stats.dart';

PlayEvent _play(DateTime at, {int minutes = 3}) => PlayEvent(
  videoId: 'a',
  title: 'Song',
  artist: 'Artist',
  thumbnailUrl: '',
  startedAt: at,
  listenedMs: minutes * 60000,
);

void main() {
  test('a week is split into named weekdays, today last', () {
    final buckets = ListeningBucket.over(
      [_play(DateTime(2026, 12, 25, 23, 59)), _play(DateTime(2026, 12, 19))],
      DateTime(2026, 12, 19),
      DateTime(2026, 12, 26),
    );
    expect(buckets, hasLength(7));
    expect(buckets.first.minutes, 3);
    expect(buckets.last.phrase, 'on Friday');
    expect(buckets.last.minutes, 3);
  });

  test('a year has twelve months and loses no listening', () {
    final buckets = ListeningBucket.over(
      [
        for (var month = 1; month <= 12; month++)
          _play(DateTime(2026, month, 28), minutes: month),
      ],
      DateTime(2026),
      DateTime(2027),
    );
    expect(buckets.map((b) => b.minutes), List.generate(12, (i) => i + 1));
    expect(buckets.last.phrase, 'in December');
  });

  test('30 days across a clock change stay 30 days', () {
    final buckets = ListeningBucket.over(
      const [],
      DateTime(2026, 3, 10),
      DateTime(2026, 4, 9),
    );
    expect(buckets, hasLength(30));
    expect(buckets.last.name, '8 April');
  });

  test('long histories fall back to years', () {
    final buckets = ListeningBucket.over(
      [_play(DateTime(2023, 5, 2)), _play(DateTime(2026, 12, 25))],
      DateTime(2022, 5, 2),
      DateTime(2026, 12, 26),
    );
    expect(buckets.map((b) => b.name), [
      '2022',
      '2023',
      '2024',
      '2025',
      '2026',
    ]);
    expect(buckets[1].minutes, 3);
  });

  test('stats keep listening per hour and weekday', () {
    final stats = WrappedStats.fromEvents([_play(DateTime(2026, 12, 25, 21))]);
    expect(stats.msByHour, hasLength(24));
    expect(stats.msByHour[21], 180000);
    expect(stats.msByWeekday[4], 180000);
  });

  test('hours read as a 24-hour clock', () {
    expect(WrappedStats.formatHour(0), '00:00');
    expect(WrappedStats.formatHour(9), '09:00');
    expect(WrappedStats.formatHour(21), '21:00');
  });
}
