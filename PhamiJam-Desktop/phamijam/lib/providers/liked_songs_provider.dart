import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:phamijam/services/drive_song_names.dart';
import 'package:phamijam/services/liked_songs_service.dart';
import 'package:phamijam/services/log_service.dart';

class LikedSongsProvider extends ChangeNotifier {
  LikedSongsProvider() {
    DriveSongNames.instance.addListener(_applyDriveSongNames);
  }

  @override
  void dispose() {
    DriveSongNames.instance.removeListener(_applyDriveSongNames);
    super.dispose();
  }

  void _applyDriveSongNames() {
    var changed = false;
    for (final song in songs) {
      changed = DriveSongNames.instance.renameSong(song) || changed;
    }
    if (changed) notifyListeners();
  }

  bool isLoading = false;
  bool hasLoadedOnce = false;
  List<Map<String, dynamic>> songs = [];

  final Set<String> _likedVideoIds = {};

  bool isLiked(String videoId) => _likedVideoIds.contains(videoId);

  Future<void> refresh() async {
    isLoading = true;
    notifyListeners();

    try {
      final liked = await LikedSongsService.fetchAll();
      await DriveSongNames.instance.load();
      liked.forEach(DriveSongNames.instance.renameSong);
      songs = liked;
      _likedVideoIds
        ..clear()
        ..addAll(liked.map((s) => s['videoId'] as String));
      unawaited(
        DriveSongNames.instance.learnArtists(
          liked.map(
            (s) => (
              videoId: '${s['videoId'] ?? ''}',
              artist: '${s['artist'] ?? ''}',
            ),
          ),
        ),
      );
    } catch (error) {
      Log.e('library', 'refresh failed', error);
      debugPrint('LikedSongsProvider: refresh failed: $error');
    } finally {
      isLoading = false;
      hasLoadedOnce = true;
      notifyListeners();
    }
  }

  Future<void> toggleLike(Map<String, dynamic> song) async {
    final videoId = song['videoId'] as String?;
    if (videoId == null || videoId.isEmpty) return;
    final alreadyLiked = _likedVideoIds.contains(videoId);

    _applyLikeState(videoId: videoId, song: song, liked: !alreadyLiked);
    notifyListeners();

    try {
      if (alreadyLiked) {
        await LikedSongsService.unlike(videoId);
      } else {
        await LikedSongsService.like(song);
      }
    } catch (error) {
      Log.e('library', 'toggle like failed', error);
      _applyLikeState(videoId: videoId, song: song, liked: alreadyLiked);
      notifyListeners();
      rethrow;
    }
  }

  void _applyLikeState({
    required String videoId,
    required Map<String, dynamic> song,
    required bool liked,
  }) {
    if (liked) {
      _likedVideoIds.add(videoId);
      if (songs.any((s) => s['videoId'] == videoId)) return;
      songs = [Map<String, dynamic>.from(song), ...songs];
    } else {
      _likedVideoIds.remove(videoId);
      songs = songs.where((s) => s['videoId'] != videoId).toList();
    }
  }
}
