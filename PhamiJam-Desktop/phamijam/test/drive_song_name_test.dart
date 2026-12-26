import 'package:flutter_test/flutter_test.dart';
import 'package:phamijam/models/play_event.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/drive_song_name.dart';
import 'package:phamijam/services/drive_song_names.dart';
import 'package:phamijam/services/wrapped_stats.dart';
import 'package:shared_preferences/shared_preferences.dart';

ArtistDirectory _artists(List<String> names) => {
  for (final name in names) artistKey(name): name,
};

final _heard = _artists(['The Kid LAROI', 'Drake', 'Queen', 'The Weeknd']);

String _show(DriveSongName name) =>
    '${name.mainArtist} | ${name.artist} | ${name.title}';

String _read(String fileName, {SongNames? tags, SongNames? edit}) => _show(
  resolveDriveSongName(
    fileName: fileName,
    tags: tags,
    edit: edit,
    heard: _heard,
  ),
);

PlayEvent _play(String id, String artist, String title, int minute) =>
    PlayEvent(
      videoId: id,
      title: title,
      artist: artist,
      thumbnailUrl: '',
      startedAt: DateTime(2026, 5, 1, 12, minute),
      listenedMs: 60000,
    );

void main() {
  group('file names', () {
    const laroi = 'The Kid LAROI | The Kid LAROI';
    final expected = {
      'The Kid LAROI - Stay': '$laroi | Stay',
      'the kid laroi - Stay': '$laroi | Stay',
      'Stay - The Kid LAROI': '$laroi | Stay',
      'Stay – The Kid LAROI': '$laroi | Stay',
      'The_Kid_LAROI_-_Stay': '$laroi | Stay',
      '01. The Kid LAROI - Stay': '$laroi | Stay',
      '01 - The Kid LAROI - Stay': '$laroi | Stay',
      'The Kid LAROI- Stay': '$laroi | Stay',
      'the kid laroi stay (official audio)': '$laroi | stay (official audio)',
      'stay the kid laroi': '$laroi | stay',
      'the-kid-laroi-stay': '$laroi | stay',
      'TheKidLAROI-Stay': '$laroi | Stay',
      'Stay by The Kid LAROI (Lyrics)': '$laroi | Stay (Lyrics)',
      'The Kid LAROI - Stay [dQw4w9WgXcQ]': '$laroi | Stay',
      'The Kid LAROI - Go (Live - 2021)': '$laroi | Go (Live - 2021)',
      'The Kid LAROI & Justin Bieber - Stay':
          'The Kid LAROI | The Kid LAROI & Justin Bieber | Stay',
      'The Kid LAROI, Juice WRLD - Go':
          'The Kid LAROI | The Kid LAROI, Juice WRLD | Go',
      'The Kid LAROI ft. Justin Bieber - Stay':
          'The Kid LAROI | The Kid LAROI ft. Justin Bieber | Stay',
      'Stay - The Kid LAROI & Justin Bieber':
          'The Kid LAROI | The Kid LAROI & Justin Bieber | Stay',
    };
    expected.forEach((fileName, names) {
      test(fileName, () => expect(_read(fileName), names));
    });

    test('names nobody is known in are read as before', () {
      expect(
        _read('Tyler, The Creator - EARFQUAKE'),
        'Tyler, The Creator | Tyler, The Creator | EARFQUAKE',
      );
      expect(
        _read('Simon & Garfunkel - The Boxer'),
        'Simon & Garfunkel | Simon & Garfunkel | The Boxer',
      );
      expect(_read('21 Savage - a lot'), '21 Savage | 21 Savage | a lot');
      expect(_read('AC/DC - T.N.T.'), 'AC/DC | AC/DC | T.N.T.');
      expect(
        _read('My recording'),
        'Unknown artist | Unknown artist | My recording',
      );
    });

    test('a one-word artist inside a title is not a match', () {
      expect(
        _read('Drake Bell tour diary'),
        'Unknown artist | Unknown artist | Drake Bell tour diary',
      );
      expect(
        _read('Stand by Me'),
        'Unknown artist | Unknown artist | Stand by Me',
      );
    });
  });

  group('tags', () {
    test('win over a file name that says nothing', () {
      expect(
        _read('track 7', tags: (title: 'Stay', artist: 'The Kid LAROI')),
        'The Kid LAROI | The Kid LAROI | Stay',
      );
      expect(
        _read('x', tags: (title: 'Fly', artist: 'Some New Band')),
        'Some New Band | Some New Band | Fly',
      );
    });

    test('with an uploader as artist lose to an artist that is known', () {
      expect(
        _read(
          'The Kid LAROI - Stay (Lyrics)',
          tags: (title: 'The Kid LAROI - Stay (Lyrics)', artist: '7clouds'),
        ),
        'The Kid LAROI | The Kid LAROI | Stay (Lyrics)',
      );
    });

    test('with a web address or placeholder are ignored', () {
      for (final artist in [
        'mp3site.com',
        'Unknown Artist',
        'Various Artists',
      ]) {
        expect(
          _read('Drake - Hotline Bling', tags: (title: 'x', artist: artist)),
          'Drake | Drake | Hotline Bling',
        );
      }
    });

    test('repeating the artist in the title are cleaned', () {
      expect(
        _read(
          'x',
          tags: (title: 'The Kid LAROI - Stay', artist: 'The Kid LAROI'),
        ),
        'The Kid LAROI | The Kid LAROI | Stay',
      );
    });
  });

  test('what the user typed always wins', () {
    expect(
      _read(
        'The Kid LAROI - Stay',
        tags: (title: 'Stay', artist: 'Drake'),
        edit: (title: 'My edit', artist: 'Me'),
      ),
      'Me | Me | My edit',
    );
  });

  group('plays', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('of differently named files count towards one artist', () async {
      final names = DriveSongNames();
      final events = [
        _play('yt1', 'The Kid LAROI - Topic', 'Without You', 1),
        _play('drive:a', 'The Kid LAROI & Justin Bieber', 'Stay', 2),
        _play('drive:b', 'Thousand Miles', 'The Kid LAROI', 3),
        _play('drive:c', 'Unknown artist', 'the kid laroi go', 4),
        _play('drive:d', 'Unknown artist', 'My recording', 5),
      ];
      final stats = WrappedStats.fromEvents(await names.nameEvents(events));
      expect(stats.totalPlays, 5);
      expect(stats.uniqueArtists, 1);
      expect(stats.topArtists.single.name, 'The Kid LAROI');
      expect(stats.topArtists.single.plays, 4);
    });

    test('from before an edit move to the new artist and back', () async {
      final names = DriveSongNames()..rememberFiles({'d': 'My recording'});
      final events = [_play('drive:d', 'Unknown artist', 'My recording', 1)];

      await names.edit('d', (title: 'Go', artist: 'The Kid LAROI'));
      var event = (await names.nameEvents(events)).single;
      expect('${event.countedArtist} | ${event.title}', 'The Kid LAROI | Go');

      await names.resetEdit('d');
      event = (await names.nameEvents(events)).single;
      expect(event.title, 'My recording');
      expect(isUnknownArtist(event.countedArtist), isTrue);
    });

    test('are named from tags once a file has been read', () async {
      final names = DriveSongNames()..rememberFiles({'d': 'track 7'});
      var notified = 0;
      names.addListener(() => notified++);
      await names.load();
      names
        ..rememberFiles({'d': 'track 7'})
        ..setTags('d', (title: 'Go', artist: 'The Kid LAROI'));
      expect(notified, 1);
      final song = {'videoId': 'drive:d', 'title': 'track 7', 'artist': ''};
      expect(names.renameSong(song), isTrue);
      expect(song['artist'], 'The Kid LAROI');
      expect(names.renameSong(song), isFalse);
    });

    test('names survive a restart', () async {
      final names = DriveSongNames();
      await names.load();
      names.setTags('d', (title: 'Go', artist: 'The Kid LAROI'));
      await names.edit('e', (title: 'T', artist: 'A'));
      await Future<void>.delayed(const Duration(milliseconds: 2200));

      final restarted = DriveSongNames();
      await restarted.load();
      expect(restarted.hasReadTags('d'), isTrue);
      expect(restarted.nameOf('d').artist, 'The Kid LAROI');
      expect(restarted.nameOf('e').title, 'T');
    });
  });
}
