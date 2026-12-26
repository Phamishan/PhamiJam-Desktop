import 'package:flutter_test/flutter_test.dart';
import 'package:phamijam/models/play_event.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/wrapped_stats.dart';

PlayEvent _play(String id, String artist, int minute) => PlayEvent(
  videoId: id,
  title: 'Song $id',
  artist: artist,
  thumbnailUrl: '',
  startedAt: DateTime(2026, 5, 1, 12, minute),
  listenedMs: 60000,
);

void main() {
  test('cleans Topic and VEVO suffixes', () {
    expect(cleanArtistName('Polo G - Topic'), 'Polo G');
    expect(cleanArtistName('PoloGVEVO'), 'PoloG');
    expect(cleanArtistName('Drake VEVO'), 'Drake');
    expect(cleanArtistName('Drake'), 'Drake');
    expect(cleanArtistName('- Topic'), '- Topic');
  });

  test('merges channel variants into one artist with the clean name', () {
    final stats = WrappedStats.fromEvents([
      _play('a', 'Polo G', 1),
      _play('b', 'Polo G - Topic', 2),
      _play('c', 'PoloGVEVO', 3),
      _play('d', 'Drake', 4),
    ]);
    expect(stats.uniqueArtists, 2);
    expect(stats.topArtists.first.name, 'Polo G');
    expect(stats.topArtists.first.plays, 3);
  });

  test('Drive file names and YouTube channels add up to one artist', () {
    final stats = WrappedStats.fromEvents([
      _play('drive:1', 'The Kid LAROI', 1),
      _play('drive:2', 'the kid laroi', 2),
      _play('drive:3', 'The_Kid_LAROI.', 3),
      _play('yt1', 'The Kid LAROI - Topic', 4),
      _play('yt2', 'TheKidLAROIVEVO', 5),
    ]);
    expect(stats.uniqueArtists, 1);
    expect(stats.topArtists.single.name, 'The Kid LAROI');
    expect(stats.topArtists.single.plays, 5);
  });

  test('collaborations count as an artist of their own', () {
    final stats = WrappedStats.fromEvents([
      _play('drive:1', 'The Kid LAROI', 1),
      _play('drive:2', 'The Kid LAROI & Justin Bieber', 2),
      _play('drive:3', 'The Kid LAROI, Juice WRLD', 3),
    ]);
    expect(stats.uniqueArtists, 3);
  });

  test('songs without a known artist count as plays, not as an artist', () {
    final stats = WrappedStats.fromEvents([
      _play('drive:1', 'Unknown artist', 1),
      _play('drive:1', 'Unknown Artist', 2),
      _play('drive:2', '', 3),
      _play('a', 'Drake', 4),
    ]);
    expect(stats.totalPlays, 4);
    expect(stats.uniqueArtists, 1);
    expect(stats.topArtists.single.name, 'Drake');
    expect(stats.topTracks.first.plays, 2);
  });
}
