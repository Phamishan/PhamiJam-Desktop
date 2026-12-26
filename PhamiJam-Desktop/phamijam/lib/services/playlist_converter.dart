import 'package:flutter/foundation.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/mixed_playlist_service.dart';
import 'package:phamijam/services/song_match_service.dart';
import 'package:phamijam/services/spotify_playlist_service.dart';

enum MatchStatus { waiting, matched, unsure, notFound, failed }

class ConversionItem {
  ConversionItem(this.source);

  final SpotifyTrack source;
  MatchStatus status = MatchStatus.waiting;
  List<SongCandidate> candidates = const [];
  SongCandidate? selected;

  bool included = false;
}

class PlaylistConverter extends ChangeNotifier {
  PlaylistConverter._();

  static final PlaylistConverter instance = PlaylistConverter._();
  static const int _workers = 2;
  static const Duration _pause = Duration(milliseconds: 150);
  static const int _maxFailuresInARow = 4;

  SpotifyPlaylist? playlist;
  List<ConversionItem> items = const [];
  String? error;
  bool isLoading = false;
  bool isMatching = false;
  bool isSaving = false;
  int _run = 0;

  int count(MatchStatus status) =>
      items.where((item) => item.status == status).length;

  int get includedCount =>
      items.where((item) => item.included && item.selected != null).length;

  Future<void> start(String link) async {
    if (isSaving) return;
    final run = ++_run;
    playlist = null;
    items = const [];
    error = null;
    isMatching = false;
    isLoading = true;
    notifyListeners();
    try {
      final loaded = await SpotifyPlaylistService.fetch(link);
      if (run != _run) return;
      if (loaded.tracks.isEmpty) {
        throw const SpotifyPlaylistException('That playlist has no songs.');
      }
      playlist = loaded;
      items = loaded.tracks.map(ConversionItem.new).toList();
      Log.i('converter', 'loaded Spotify playlist: ${items.length} songs');
    } catch (e) {
      if (run != _run) return;
      Log.w('converter', 'loading Spotify playlist failed', e);
      error = e is SpotifyPlaylistException
          ? e.message
          : 'Something went wrong while reading that playlist.';
    }
    isLoading = false;
    notifyListeners();
    if (items.isNotEmpty) await _match(run);
  }

  Future<void> retryFailed() async {
    if (isMatching || isSaving) return;
    for (final item in items) {
      if (item.status == MatchStatus.failed) item.status = MatchStatus.waiting;
    }
    await _match(_run);
  }

  Future<void> _match(int run) async {
    final pending = items
        .where((item) => item.status == MatchStatus.waiting)
        .toList();
    if (pending.isEmpty) return;
    isMatching = true;
    notifyListeners();

    var next = 0;
    var failuresInARow = 0;
    Future<void> worker() async {
      while (run == _run &&
          next < pending.length &&
          failuresInARow < _maxFailuresInARow) {
        final item = pending[next++];
        try {
          final candidates = await SongMatchService.findCandidates(item.source);
          if (run != _run) return;
          _apply(item, candidates);
          failuresInARow = 0;
        } catch (e) {
          if (run != _run) return;
          Log.w('converter', 'search failed for "${item.source.title}"', e);
          item.status = MatchStatus.failed;
          failuresInARow++;
        }
        notifyListeners();
        await Future<void>.delayed(_pause);
      }
    }

    await Future.wait([for (var i = 0; i < _workers; i++) worker()]);
    if (run != _run) return;
    for (final item in pending) {
      if (item.status == MatchStatus.waiting) item.status = MatchStatus.failed;
    }
    isMatching = false;
    Log.i(
      'converter',
      'matching done: ${count(MatchStatus.matched)} matched, '
          '${count(MatchStatus.unsure)} unsure, '
          '${count(MatchStatus.notFound)} not found, '
          '${count(MatchStatus.failed)} failed',
    );
    notifyListeners();
  }

  static void _apply(ConversionItem item, List<SongCandidate> candidates) {
    item.candidates = candidates;
    item.selected = candidates.firstOrNull;
    if (candidates.isEmpty) {
      item.status = MatchStatus.notFound;
      return;
    }
    final confident = candidates.first.score >= SongMatchService.confidentScore;
    item.status = confident ? MatchStatus.matched : MatchStatus.unsure;
    item.included = confident;
  }

  void setIncluded(ConversionItem item, bool included) {
    if (isSaving) return;
    item.included = included;
    notifyListeners();
  }

  void choose(ConversionItem item, SongCandidate candidate) {
    if (isSaving) return;
    item.selected = candidate;
    item.status = MatchStatus.matched;
    item.included = true;
    notifyListeners();
  }

  void clear() {
    if (isSaving) return;
    _run++;
    playlist = null;
    items = const [];
    error = null;
    isLoading = false;
    isMatching = false;
    notifyListeners();
  }

  Future<({String id, int added})> save() async {
    final name = playlist?.name ?? 'Spotify playlist';
    final tracks = [
      for (final item in items)
        if (item.included && item.selected != null)
          MixedPlaylistService.trackFromSong(item.selected!.toSong()),
    ];
    isSaving = true;
    notifyListeners();
    try {
      final id = await MixedPlaylistService.create(name);
      try {
        final added = await MixedPlaylistService.addTracks(id, tracks);
        Log.i('converter', 'saved converted playlist: $added songs');
        return (id: id, added: added);
      } catch (_) {
        await MixedPlaylistService.delete(id).catchError((_) {});
        rethrow;
      }
    } finally {
      isSaving = false;
      notifyListeners();
    }
  }
}
