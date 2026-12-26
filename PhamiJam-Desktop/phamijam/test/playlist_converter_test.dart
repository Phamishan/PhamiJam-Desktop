import 'package:flutter_test/flutter_test.dart';
import 'package:phamijam/services/song_match_service.dart';
import 'package:phamijam/services/spotify_playlist_service.dart';

const _id = '6UeSakyzhiEt4NB3UAd6NQ';

String _page(String json) =>
    '<html><script id="__NEXT_DATA__" type="application/json">$json</script>';

SongCandidate _song(
  String title,
  String artist, {
  int seconds = 200,
  String id = 'v',
}) => SongCandidate(
  videoId: id,
  title: title,
  artists: [artist],
  artistId: '',
  thumbnailUrl: '',
  durationSeconds: seconds,
);

SpotifyTrack _track(String title, List<String> artists, {int seconds = 200}) =>
    SpotifyTrack(title: title, artists: artists, durationSeconds: seconds);

void main() {
  group('playlist links', () {
    test('accepts the forms Spotify hands out', () {
      for (final link in [
        'https://open.spotify.com/playlist/$_id?si=abc123',
        ' https://open.spotify.com/playlist/$_id ',
        'https://open.spotify.com/intl-de/playlist/$_id',
        'https://open.spotify.com/user/someone/playlist/$_id',
        'spotify:playlist:$_id',
      ]) {
        expect(SpotifyPlaylistService.parsePlaylistId(link), _id, reason: link);
      }
    });

    test('rejects everything else', () {
      for (final link in [
        '',
        'hello',
        'https://open.spotify.com/track/$_id',
        'https://open.spotify.com/playlist/short',
        'https://www.youtube.com/playlist?list=$_id',
      ]) {
        expect(SpotifyPlaylistService.parsePlaylistId(link), isNull);
      }
    });
  });

  group('playlist page', () {
    test('reads songs and skips podcast episodes', () {
      final playlist = SpotifyPlaylistService.parsePage(
        _page(
          '{"props":{"pageProps":{"state":{"data":{"entity":{"name":"Mix",'
          '"trackList":['
          '{"entityType":"track","title":"EARFQUAKE",'
          '"subtitle":"Tyler, The Creator,\u00a0Playboi\u00a0Carti",'
          '"duration":190066},'
          '{"entityType":"episode","title":"Pod","subtitle":"X","duration":1}'
          ']}}}}}}',
        ),
      );
      expect(playlist.name, 'Mix');
      expect(playlist.tracks, hasLength(1));
      expect(playlist.tracks.single.artists, [
        'Tyler, The Creator',
        'Playboi Carti',
      ]);
      expect(playlist.tracks.single.durationSeconds, 190);
      expect(playlist.mayBeCutOff, isFalse);
    });

    test('explains missing playlists and changed pages', () {
      expect(
        () => SpotifyPlaylistService.parsePage(
          _page('{"props":{"pageProps":{"status":404}}}'),
        ),
        throwsA(
          isA<SpotifyPlaylistException>().having(
            (e) => e.message,
            'message',
            contains('private or deleted'),
          ),
        ),
      );
      for (final html in ['<html></html>', _page('{"props":{}}')]) {
        expect(
          () => SpotifyPlaylistService.parsePage(html),
          throwsA(isA<SpotifyPlaylistException>()),
        );
      }
    });
  });

  group('matching', () {
    double score(SpotifyTrack track, SongCandidate song) =>
        SongMatchService.score(track, song);
    const confident = SongMatchService.confidentScore;

    test('ignores remaster and feature labels', () {
      expect(
        score(
          _track('Here Comes The Sun - Remastered 2009', ['The Beatles']),
          _song('Here Comes the Sun', 'The Beatles'),
        ),
        greaterThanOrEqualTo(confident),
      );
      expect(
        score(
          _track('Dracula (with JENNIE)', ['Tame Impala', 'JENNIE']),
          _song('Dracula', 'Tame Impala'),
        ),
        greaterThanOrEqualTo(confident),
      );
    });

    test('ignores accents and handles other scripts', () {
      expect(
        score(_track('Déjà Vu', ['Beyoncé']), _song('Deja Vu', 'Beyonce')),
        greaterThanOrEqualTo(confident),
      );
      expect(
        score(_track('夜に駆ける', ['YOASOBI']), _song('夜に駆ける', 'YOASOBI')),
        greaterThanOrEqualTo(confident),
      );
    });

    test('does not trust other versions or other artists', () {
      final track = _track('Creep', ['Radiohead']);
      for (final song in [
        _song('Creep (Live)', 'Radiohead'),
        _song('Creep (Acoustic)', 'Radiohead'),
        _song('Creep', 'Some Cover Band'),
      ]) {
        expect(score(track, song), lessThan(confident), reason: song.title);
      }
    });

    test('a title that contains "live" is not a live version', () {
      expect(
        score(
          _track('Live Forever', ['Oasis']),
          _song('Live Forever', 'Oasis'),
        ),
        greaterThanOrEqualTo(confident),
      );
    });

    test('puts the studio version first and drops duplicates', () {
      final ranked = SongMatchService.rank(_track('Creep', ['Radiohead']), [
        _song('Creep (Live)', 'Radiohead', id: 'live'),
        _song('Creep', 'Radiohead', id: 'studio'),
        _song('Creep', 'Radiohead', id: 'studio'),
        _song('Something Else', 'Nobody', seconds: 500, id: 'other'),
      ]);
      expect(ranked.map((c) => c.videoId), ['studio', 'live']);
    });
  });
}
