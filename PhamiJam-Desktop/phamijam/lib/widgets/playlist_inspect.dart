import 'dart:async';
import 'package:phamijam/widgets/like_menu_item.dart';
import 'package:phamijam/widgets/loading_skeletons.dart';
import 'package:phamijam/widgets/motion.dart';
import 'dart:math';
import 'dart:typed_data';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:phamijam/widgets/floating_player_inset.dart';
import 'package:phamijam/widgets/page_design.dart';
import 'package:flutter/material.dart';
import 'package:phamijam/widgets/app_menu_item.dart';
import 'package:phamijam/widgets/artist_line.dart';
import 'package:flutter_context_menu/flutter_context_menu.dart';
import 'package:http/http.dart' as http;
import 'package:phamijam/components/add_to_playlist_dialog.dart';
import 'package:phamijam/components/delete_playlist_dialog.dart';
import 'package:phamijam/components/edit_playlist_dialog.dart';
import 'package:phamijam/components/edit_song_dialog.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/providers/liked_songs_provider.dart';
import 'package:phamijam/providers/playlist_pin_provider.dart';
import 'package:phamijam/services/download_service.dart';
import 'package:phamijam/services/profile_service.dart';
import 'package:phamijam/services/share_link_service.dart';
import 'package:phamijam/services/youtube_playlist_service.dart';
import 'package:phamijam/widgets/playlists.dart';
import 'package:phamijam/services/playlist_sort_prefs.dart';
import 'package:provider/provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/unavailable_songs_service.dart';
import 'package:phamijam/widgets/cached_image.dart';

class _PlaylistInspectCacheEntry {
  const _PlaylistInspectCacheEntry({
    required this.songs,
    required this.playlistCreator,
    required this.playlistSongCount,
    required this.playlistDurationSeconds,
    required this.resolvedPlaylistTitle,
    required this.playlistPrivacyStatus,
    required this.errorMessage,
  });

  final List<Map<String, dynamic>> songs;
  final String? playlistCreator;
  final int? playlistSongCount;
  final int playlistDurationSeconds;
  final String? resolvedPlaylistTitle;
  final String? playlistPrivacyStatus;
  final String? errorMessage;
}

enum _PlaylistSort {
  custom,
  dateAddedNewest,
  dateAddedOldest,
  durationShort,
  durationLong,
}

extension on _PlaylistSort {
  String get label {
    switch (this) {
      case _PlaylistSort.custom:
        return 'Playlist order';
      case _PlaylistSort.dateAddedNewest:
        return 'Recently added';
      case _PlaylistSort.dateAddedOldest:
        return 'Oldest added';
      case _PlaylistSort.durationShort:
        return 'Duration (shortest first)';
      case _PlaylistSort.durationLong:
        return 'Duration (longest first)';
    }
  }
}

class PlaylistInspectPage extends StatefulWidget {
  final Map<String, dynamic>? extra;
  final VoidCallback? onBack;
  final VoidCallback? onPlayPauseToggle;
  final VoidCallback? onShuffleToggle;
  final VoidCallback? onLoopToggle;
  final bool isPlaying;
  final bool isShuffled;
  final PlayerRepeatMode repeatMode;
  final void Function(String artistId, String artistName)? onOpenArtist;

  const PlaylistInspectPage({
    super.key,
    this.extra,
    this.onBack,
    this.onPlayPauseToggle,
    this.onShuffleToggle,
    this.onLoopToggle,
    this.isPlaying = false,
    this.isShuffled = false,
    this.repeatMode = PlayerRepeatMode.off,
    this.onOpenArtist,
  });

  @override
  State<PlaylistInspectPage> createState() => _PlaylistInspectPageState();
}

class _PlaylistInspectPageState extends State<PlaylistInspectPage> {
  static final Map<String, _PlaylistInspectCacheEntry>
  _cachedStateByPlaylistId = <String, _PlaylistInspectCacheEntry>{};
  bool _isLoadingSongs = false;
  String? _errorMessage;
  List<Map<String, dynamic>> _songs = [];
  String? _playlistCreator;
  int? _playlistSongCount;
  int _playlistDurationSeconds = 0;
  String? _resolvedPlaylistTitle;
  String? _playlistPrivacyStatus;
  String? _currentlyLoadingVideoId;
  String _songSearchQuery = '';
  late final TextEditingController _songSearchController;
  late final PlaybackModel _playback;

  Map<String, String>? _itemIdsCache;
  String? _itemIdsCachePlaylistId;
  String? _removingVideoId;
  bool _selectionMode = false;
  final Set<String> _selectedVideoIds = {};
  _PlaylistSort _sort = _PlaylistSort.custom;
  bool _isFeaturedOnProfile = false;

  List<Map<String, dynamic>> get _filteredSongs {
    final query = _songSearchQuery.trim().toLowerCase();
    final base = query.isEmpty
        ? _songs
        : _songs.where((song) {
            final title = (song['title'] as String?) ?? '';
            final artist = (song['artist'] as String?) ?? '';
            return title.toLowerCase().contains(query) ||
                artist.toLowerCase().contains(query);
          }).toList();
    return _applySort(base);
  }

  DateTime? _parseAddedAt(Object? value) {
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  int _compareAddedAt(
    Map<String, dynamic> a,
    Map<String, dynamic> b, {
    required bool newestFirst,
  }) {
    final da = _parseAddedAt(a['addedAt']);
    final db = _parseAddedAt(b['addedAt']);
    if (da == null && db == null) return 0;
    if (da == null) return 1;
    if (db == null) return -1;
    return newestFirst ? db.compareTo(da) : da.compareTo(db);
  }

  List<Map<String, dynamic>> _applySort(List<Map<String, dynamic>> songs) {
    if (_sort == _PlaylistSort.custom) return songs;
    final sorted = List<Map<String, dynamic>>.from(songs);
    switch (_sort) {
      case _PlaylistSort.custom:
        break;
      case _PlaylistSort.dateAddedNewest:
        sorted.sort((a, b) => _compareAddedAt(a, b, newestFirst: true));
      case _PlaylistSort.dateAddedOldest:
        sorted.sort((a, b) => _compareAddedAt(a, b, newestFirst: false));
      case _PlaylistSort.durationShort:
        sorted.sort(
          (a, b) => ((a['durationSeconds'] as int?) ?? 0).compareTo(
            (b['durationSeconds'] as int?) ?? 0,
          ),
        );
      case _PlaylistSort.durationLong:
        sorted.sort(
          (a, b) => ((b['durationSeconds'] as int?) ?? 0).compareTo(
            (a['durationSeconds'] as int?) ?? 0,
          ),
        );
    }
    return sorted;
  }

  void _enterSelectionMode(String videoId) {
    if (videoId.isEmpty) return;
    setState(() {
      _selectionMode = true;
      _selectedVideoIds
        ..clear()
        ..add(videoId);
    });
  }

  void _toggleSongSelection(String videoId) {
    if (videoId.isEmpty) return;
    setState(() {
      if (!_selectedVideoIds.remove(videoId)) {
        _selectedVideoIds.add(videoId);
      }
      if (_selectedVideoIds.isEmpty) _selectionMode = false;
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedVideoIds.clear();
    });
  }

  Future<void> _addSelectedToPlaylist() async {
    final selectedSongs = _songs
        .where(
          (s) => _selectedVideoIds.contains((s['videoId'] as String?) ?? ''),
        )
        .toList();
    if (selectedSongs.isEmpty) return;
    await showAddSongsToPlaylistDialog(context, songs: selectedSongs);
    if (!mounted) return;
    _exitSelectionMode();
  }

  int _sourceSongIndex(Map<String, dynamic> song) {
    final videoId = (song['videoId'] as String?) ?? '';
    if (videoId.isNotEmpty) {
      final byVideoId = _songs.indexWhere(
        (item) => (item['videoId'] as String?) == videoId,
      );
      if (byVideoId >= 0) {
        return byVideoId;
      }
    }

    return _songs.indexOf(song);
  }

  String get _playlistTitle =>
      (widget.extra?['playlistTitle'] as String?) ?? 'Playlist';

  String get _displayPlaylistTitle => _resolvedPlaylistTitle ?? _playlistTitle;

  bool get _isOwnedByUser => (widget.extra?['isOwnedByUser'] as bool?) ?? true;

  bool get _hasRealPlaylistId => widget.extra?['songs'] == null;

  String? get _playlistId => widget.extra?['playlistId'] as String?;

  void _handleBack() {
    final onBack = widget.onBack;
    if (onBack != null) {
      onBack();
      return;
    }
    Navigator.of(context).maybePop();
  }

  String _resolvePlaylistId(String playlistIdOrUrl) {
    final resolved = PlaylistId.parsePlaylistId(playlistIdOrUrl);
    if (resolved != null && resolved.isNotEmpty) {
      return resolved;
    }
    if (playlistIdOrUrl.isNotEmpty) {
      return playlistIdOrUrl;
    }
    throw Exception('Invalid playlist id or url.');
  }

  Future<Map<String, dynamic>> _fetchPlaylistDataWithYoutubeExplode(
    String playlistIdOrUrl,
  ) async {
    final youtube = YoutubeExplode();
    try {
      final playlistId = _resolvePlaylistId(playlistIdOrUrl);
      final playlist = await youtube.playlists.get(playlistId);
      final songs = <Map<String, dynamic>>[];
      var totalDurationSeconds = 0;

      await for (final video in youtube.playlists.getVideos(playlistId)) {
        final videoId = video.id.value;
        if (videoId.isEmpty) {
          continue;
        }

        final durationSeconds = video.duration?.inSeconds ?? 0;
        totalDurationSeconds += durationSeconds;

        final title = video.title.trim().isEmpty ? 'Unknown song' : video.title;
        final artist = video.author.trim().isEmpty
            ? 'Unknown artist'
            : video.author;

        songs.add(<String, dynamic>{
          'title': title,
          'artist': artist,
          'artistId': video.channelId.value,
          'videoId': videoId,
          'thumbnailUrl': video.thumbnails.highResUrl,
          'durationSeconds': durationSeconds,
        });
      }

      return <String, dynamic>{
        'title': playlist.title,
        'creator': playlist.author,
        'songCount': playlist.videoCount ?? songs.length,
        'durationSeconds': totalDurationSeconds,
        'songs': songs,
      };
    } finally {
      youtube.close();
    }
  }

  String _formatDuration(int totalSeconds) {
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;

    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }

    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  Future<Uint8List?> _downloadImageBytes(String imageUrl) async {
    if (imageUrl.isEmpty) return null;
    try {
      final response = await http.get(Uri.parse(imageUrl));
      if (response.statusCode == 200) {
        return response.bodyBytes;
      }
    } catch (error) {
      Log.e('library', 'download image bytes failed', error);
      debugPrint('Failed to download image from $imageUrl: $error');
    }
    return null;
  }

  Widget _buildPinButton() {
    if (!_hasRealPlaylistId) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final playlistId = _playlistId;
    return Consumer<PlaylistPinProvider>(
      builder: (context, pins, _) {
        final isPinned = playlistId != null && pins.isPinned(playlistId);
        return IconButton(
          onPressed: playlistId == null
              ? null
              : () => pins.togglePin(playlistId),
          icon: Icon(
            isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
            color: isPinned ? colorScheme.primary : colorScheme.onSurface,
          ),
        );
      },
    );
  }

  Widget _buildFeatureButton() {
    if (!_isOwnedByUser) return const SizedBox.shrink();
    if (_playlistPrivacyStatus == 'private') return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    return IconButton(
      onPressed: _handleToggleFeatured,
      icon: Icon(
        _isFeaturedOnProfile ? Icons.star_rounded : Icons.star_border_rounded,
        color: _isFeaturedOnProfile
            ? colorScheme.primary
            : colorScheme.onSurface,
      ),
    );
  }

  Future<void> _handleEditPlaylist() async {
    final playlistId = _playlistId;
    if (playlistId == null || playlistId.isEmpty) return;
    Map<String, dynamic>? meta;
    try {
      meta = await YoutubePlaylistService.fetchPlaylistMetadata(playlistId);
    } catch (error) {
      Log.w('library', 'handle edit playlist failed', error);
    }
    if (!mounted) return;
    await showEditPlaylistDialog(
      context,
      playlistId: playlistId,
      initialTitle: (meta?['title'] as String?) ?? _displayPlaylistTitle,
      initialDescription: (meta?['description'] as String?) ?? '',
      initialPrivacyStatus:
          (meta?['privacyStatus'] as String?) ??
          _playlistPrivacyStatus ??
          'public',
      initialThumbnailUrl:
          (meta?['thumbnailUrl'] as String?) ??
          (widget.extra?['thumbnailUrl'] as String?) ??
          '',
      originalThumbnailUrl: meta?['originalThumbnailUrl'] as String?,
      initialCustomCoverUrl: meta?['customCoverUrl'] as String?,
      onUpdated: (title, description, privacyStatus) {
        if (!mounted) return;
        setState(() {
          _resolvedPlaylistTitle = title;
          _playlistPrivacyStatus = privacyStatus;
        });
        PlaylistsPage.resetCache();
      },
    );
  }

  void _handleDeletePlaylist() {
    final playlistId = _playlistId;
    if (playlistId == null || playlistId.isEmpty) return;
    confirmDeletePlaylist(
      context,
      playlistId: playlistId,
      playlistTitle: _displayPlaylistTitle,
      onDeleted: () {
        PlaylistsPage.resetCache();
        if (mounted) _handleBack();
      },
    );
  }

  Widget _buildEditButton() {
    if (!_isOwnedByUser || !_hasRealPlaylistId) return const SizedBox.shrink();
    return IconButton(
      onPressed: _handleEditPlaylist,
      icon: Icon(
        Icons.edit_rounded,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );
  }

  Widget _buildDeleteButton() {
    if (!_isOwnedByUser || !_hasRealPlaylistId) return const SizedBox.shrink();
    return IconButton(
      onPressed: _handleDeletePlaylist,
      icon: Icon(
        Icons.delete_rounded,
        color: Theme.of(context).colorScheme.error,
      ),
    );
  }

  Widget _buildShareButton() {
    if (!_hasRealPlaylistId) return const SizedBox.shrink();
    if (_playlistPrivacyStatus == 'private') return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final playlistId = _playlistId;
    return IconButton(
      onPressed: playlistId == null
          ? null
          : () => ShareLinkService.sharePlaylist(context, playlistId),
      icon: Icon(Icons.share_rounded, color: colorScheme.onSurface),
    );
  }

  Widget _buildMetadataRow() {
    final colorScheme = Theme.of(context).colorScheme;
    final creatorLabel = _playlistCreator ?? 'Unknown creator';
    final songCountLabel = (_playlistSongCount ?? _songs.length).toString();
    final durationLabel = _formatDuration(_playlistDurationSeconds);

    return Wrap(
      spacing: 16,
      runSpacing: 8,
      children: [
        Text(
          creatorLabel,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          '$songCountLabel songs',
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
        Text(
          durationLabel,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _buildControlButtons() {
    final colorScheme = Theme.of(context).colorScheme;
    final needsPlaybackState =
        widget.onPlayPauseToggle == null ||
        widget.onShuffleToggle == null ||
        widget.onLoopToggle == null;
    final playbackState = needsPlaybackState
        ? context.select<PlaybackModel, (bool, bool, PlayerRepeatMode)>(
            (playback) =>
                (playback.isPlaying, playback.isShuffled, playback.repeatMode),
          )
        : null;
    final isPlaying = widget.onPlayPauseToggle != null
        ? widget.isPlaying
        : playbackState!.$1;
    final isShuffled = widget.onShuffleToggle != null
        ? widget.isShuffled
        : playbackState!.$2;
    final repeatMode = widget.onLoopToggle != null
        ? widget.repeatMode
        : playbackState!.$3;

    return Row(
      children: [
        IconButton(
          onPressed: () async {
            if (isPlaying) {
              final onPlayPauseToggle = widget.onPlayPauseToggle;
              if (onPlayPauseToggle != null) {
                onPlayPauseToggle();
                return;
              }
              await _playback.togglePlayPause();
              return;
            }

            if (_songs.isEmpty) {
              return;
            }

            final targetIndex = isShuffled
                ? Random().nextInt(_songs.length)
                : 0;
            await _playYouTubeSongAtIndex(targetIndex, _songs[targetIndex]);
          },
          icon: isPlaying
              ? Icon(Icons.pause_circle_rounded, color: colorScheme.primary)
              : Icon(Icons.play_circle_rounded, color: colorScheme.primary),
        ),
        const SizedBox(width: 4),
        ShuffleButton(
          dense: true,
          active: isShuffled,
          onTap: () {
            final onShuffleToggle = widget.onShuffleToggle;
            if (onShuffleToggle != null) {
              onShuffleToggle();
              return;
            }
            _playback.toggleShuffle();
          },
        ),
        const SizedBox(width: 6),
        RepeatButton(
          dense: true,
          mode: repeatMode,
          onTap: () {
            final onLoopToggle = widget.onLoopToggle;
            if (onLoopToggle != null) {
              onLoopToggle();
              return;
            }
            _playback.cycleRepeatMode();
          },
        ),
        const SizedBox(width: 4),
        if (_songs.isNotEmpty) _buildDownloadPlaylistButton(),
      ],
    );
  }

  Widget _buildDownloadPlaylistButton() {
    final colorScheme = Theme.of(context).colorScheme;
    final downloads = context.watch<DownloadsProvider>();
    final videoIds = _songs
        .map((s) => (s['videoId'] as String?) ?? '')
        .where((id) => id.isNotEmpty);
    final allDownloaded =
        videoIds.isNotEmpty && videoIds.every(downloads.isDownloaded);
    final anyDownloading = videoIds.any(downloads.isDownloading);

    if (anyDownloading) {
      return IconButton(
        onPressed: downloads.cancelAllDownloads,
        icon: SizedBox(
          width: 20,
          height: 20,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const CircularProgressIndicator(strokeWidth: 2),
              Icon(
                Icons.stop_rounded,
                size: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      );
    }

    return IconButton(
      onPressed: allDownloaded
          ? null
          : () => downloads.downloadTracks([
              for (final s in _songs)
                {
                  'videoId': s['videoId'],
                  'songName': s['title'],
                  'artistName': s['artist'],
                  'artistId': s['artistId'],
                  'durationSeconds': s['durationSeconds'],
                },
            ]),
      icon: Icon(
        allDownloaded ? Icons.download_done_rounded : Icons.download_rounded,
        color: allDownloaded ? colorScheme.primary : colorScheme.primary,
      ),
    );
  }

  void _autoplayIfRequested() {
    if (!mounted || _songs.isEmpty) return;
    final extra = widget.extra;
    if (extra == null || extra['autoplay'] != true) return;
    try {
      extra.remove('autoplay');
    } catch (_) {}
    final index = _playback.isShuffled ? Random().nextInt(_songs.length) : 0;
    unawaited(_playYouTubeSongAtIndex(index, _songs[index]));
  }

  Future<void> _loadSongs({bool forceRefresh = false}) async {
    final playlistId = _playlistId;
    if (playlistId == null || playlistId.isEmpty) {
      if (!mounted) return;
      setState(() {
        _isLoadingSongs = false;
        _errorMessage = 'Missing playlist id.';
        _songs = [];
      });
      return;
    }

    final injectedSongs = widget.extra?['songs'] as List?;
    if (injectedSongs != null) {
      final songs = injectedSongs
          .whereType<Map<String, dynamic>>()
          .map((song) => Map<String, dynamic>.from(song))
          .toList();
      final totalDurationSeconds = songs
          .map((song) => song['durationSeconds'])
          .whereType<int>()
          .fold<int>(0, (sum, secs) => sum + secs);
      if (!mounted) return;
      setState(() {
        _songs = songs;
        _playlistSongCount = songs.length;
        _playlistDurationSeconds = totalDurationSeconds;
        _playlistPrivacyStatus = 'public';
        _isLoadingSongs = false;
      });
      return;
    }

    if (!forceRefresh && _cachedStateByPlaylistId.containsKey(playlistId)) {
      final cached = _cachedStateByPlaylistId[playlistId]!;
      if (!mounted) return;
      setState(() {
        _songs = List<Map<String, dynamic>>.from(cached.songs);
        _playlistCreator = cached.playlistCreator;
        _playlistSongCount = cached.playlistSongCount;
        _playlistDurationSeconds = cached.playlistDurationSeconds;
        _resolvedPlaylistTitle = cached.resolvedPlaylistTitle;
        _playlistPrivacyStatus = cached.playlistPrivacyStatus;
        _errorMessage = cached.errorMessage;
        _isLoadingSongs = false;
      });
      return;
    }

    if (!mounted) return;
    setState(() {
      _isLoadingSongs = true;
      _errorMessage = null;
      _playlistCreator = null;
      _playlistSongCount = null;
      _playlistDurationSeconds = 0;
      _resolvedPlaylistTitle = null;
      _playlistPrivacyStatus = null;
    });

    try {
      Map<String, dynamic> playlistData;
      try {
        playlistData = await YoutubePlaylistService.fetchPlaylistSongs(
          playlistId,
        );
      } catch (apiError) {
        Log.e('library', 'load songs failed', apiError);
        debugPrint(
          'Authenticated playlist fetch failed, falling back to public scrape: $apiError',
        );
        playlistData = await _fetchPlaylistDataWithYoutubeExplode(playlistId);
      }
      final songsWithDurations =
          (playlistData['songs'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map((song) => Map<String, dynamic>.from(song))
              .toList() ??
          <Map<String, dynamic>>[];
      final totalDurationSeconds =
          (playlistData['durationSeconds'] as int?) ??
          songsWithDurations
              .map((song) => song['durationSeconds'])
              .whereType<int>()
              .fold<int>(0, (sum, secs) => sum + secs);

      if (!mounted) return;
      setState(() {
        _songs = songsWithDurations;
        _playlistCreator = playlistData['creator'] as String?;
        _playlistSongCount =
            (playlistData['songCount'] as int?) ?? songsWithDurations.length;
        _playlistDurationSeconds = totalDurationSeconds;
        _playlistPrivacyStatus = playlistData['privacyStatus'] as String?;
        final resolvedTitle = playlistData['title'] as String?;
        if (resolvedTitle != null && resolvedTitle.isNotEmpty) {
          _resolvedPlaylistTitle = resolvedTitle;
        }
      });

      final playback = context.read<PlaybackModel>();
      for (final song in songsWithDurations.take(5)) {
        final videoId = (song['videoId'] as String?) ?? '';
        if (videoId.isEmpty) continue;
        playback.prefetchYouTubeVideoById(videoId);
      }

      _cachedStateByPlaylistId[playlistId] = _PlaylistInspectCacheEntry(
        songs: List<Map<String, dynamic>>.from(songsWithDurations),
        playlistCreator: _playlistCreator,
        playlistSongCount: _playlistSongCount,
        playlistDurationSeconds: _playlistDurationSeconds,
        resolvedPlaylistTitle: _resolvedPlaylistTitle,
        playlistPrivacyStatus: _playlistPrivacyStatus,
        errorMessage: null,
      );
    } catch (error) {
      Log.e('library', 'load songs failed', error);
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Failed to load songs from YouTube.\n$error';
      });

      _cachedStateByPlaylistId[playlistId] = _PlaylistInspectCacheEntry(
        songs: List<Map<String, dynamic>>.from(_songs),
        playlistCreator: _playlistCreator,
        playlistSongCount: _playlistSongCount,
        playlistDurationSeconds: _playlistDurationSeconds,
        resolvedPlaylistTitle: _resolvedPlaylistTitle,
        playlistPrivacyStatus: _playlistPrivacyStatus,
        errorMessage: _errorMessage,
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingSongs = false;
        });
      }
    }
  }

  Future<void> _playYouTubeSongAtIndex(
    int? index,
    Map<String, dynamic> song, {
    bool syncQueue = true,
  }) async {
    if (_currentlyLoadingVideoId != null) return;

    final playback = _playback;
    final videoId = (song['videoId'] as String?) ?? '';
    if (videoId.isEmpty) {
      if (!mounted) return;
      AppFlushbar.error(context, 'This song has no playable video id.');
      return;
    }

    setState(() {
      _currentlyLoadingVideoId = videoId;
    });

    try {
      final title = (song['title'] as String?) ?? 'Unknown song';
      final artist = (song['artist'] as String?) ?? 'Unknown artist';
      final thumbnailUrl = (song['thumbnailUrl'] as String?) ?? '';
      final durationSeconds = (song['durationSeconds'] as int?) ?? 0;
      final coverBytes = await _downloadImageBytes(thumbnailUrl);

      playback.setSongName(title);
      playback.setArtist(artist);
      playback.setArtistId(song['artistId'] as String?);
      playback.setCurrentSongPath('yt:$videoId');
      playback.setCoverImageBytes(coverBytes);

      if (durationSeconds > 0) {
        playback.setDuration(Duration(seconds: durationSeconds));
      } else {
        playback.setDuration(Duration.zero);
      }

      await playback.playYouTubeVideoById(videoId);
      await playback.applyVolume(playback.currentSliderValue);

      if (index != null && index >= 0 && index < _songs.length) {
        if (syncQueue) {
          playback.setPlaylistQueue(_songs, startIndex: index);
          playback.setSourcePlaylist(
            id: _playlistId,
            title: _displayPlaylistTitle,
            privacyStatus: _playlistPrivacyStatus,
          );
          final sourceId = _playlistId;
          if (sourceId != null && sourceId.isNotEmpty) {
            playback.rememberQueuePlaylist(sourceId);
          }
          _registerQueueHandlersForSongs(
            List<Map<String, dynamic>>.from(_songs),
          );
        } else {
          playback.markCurrentSourceIndex(index);
        }
      }
    } catch (error) {
      Log.e('library', 'play you tube song at index failed', error);
      debugPrint('YouTube audio playback failed for $videoId: $error');
      if (!mounted) return;
      AppFlushbar.error(context, 'Failed to play audio: $error');
    } finally {
      if (mounted) {
        setState(() {
          _currentlyLoadingVideoId = null;
        });
      }
    }
  }

  void _addYouTubeSongToQueue(Map<String, dynamic> song) {
    final videoId = (song['videoId'] as String?) ?? '';
    if (videoId.isEmpty) {
      if (!mounted) return;
      AppFlushbar.error(context, 'This song cannot be queued.');
      return;
    }

    _playback.addToQueue(Map<String, dynamic>.from(song));
    if (!mounted) return;
    final title = (song['title'] as String?) ?? 'Song';
    AppFlushbar.info(context, '"$title" will play next.');
  }

  void _appendYouTubeSongToQueue(Map<String, dynamic> song) {
    final videoId = (song['videoId'] as String?) ?? '';
    if (videoId.isEmpty) {
      if (!mounted) return;
      AppFlushbar.error(context, 'This song cannot be queued.');
      return;
    }

    _playback.appendToQueue(Map<String, dynamic>.from(song));
    if (!mounted) return;
    final title = (song['title'] as String?) ?? 'Song';
    AppFlushbar.info(context, '"$title" added to queue.');
  }

  Future<void> _removeSongFromPlaylist(String videoId, String title) async {
    final playlistId = _playlistId;
    if (playlistId == null || videoId.isEmpty || _removingVideoId != null) {
      return;
    }
    setState(() => _removingVideoId = videoId);
    try {
      if (_itemIdsCachePlaylistId != playlistId) {
        _itemIdsCache = await YoutubePlaylistService.fetchPlaylistItemIds(
          playlistId,
        );
        _itemIdsCachePlaylistId = playlistId;
      }
      final itemId = _itemIdsCache?[videoId];
      if (itemId == null) {
        throw Exception("Couldn't find this song in the playlist.");
      }
      await YoutubePlaylistService.removeVideoFromPlaylist(itemId);
      _itemIdsCache?.remove(videoId);
      if (!mounted) return;
      setState(() {
        _songs = _songs
            .where((song) => (song['videoId'] as String?) != videoId)
            .toList();
        _removingVideoId = null;
      });
      AppFlushbar.undo(
        context,
        'Removed "$title" from playlist',
        onUndo: () async {
          try {
            await YoutubePlaylistService.addVideoToPlaylist(
              playlistId: playlistId,
              videoId: videoId,
            );
            _itemIdsCachePlaylistId = null;
            if (mounted) unawaited(_loadSongs(forceRefresh: true));
          } catch (error) {
            Log.e('library', 'undo remove failed', error);
            if (mounted) AppFlushbar.error(context, "Couldn't undo: $error");
          }
        },
      );
    } catch (error) {
      Log.e('library', 'remove song from playlist failed', error);
      if (!mounted) return;
      setState(() => _removingVideoId = null);
      AppFlushbar.error(context, 'Failed to remove song: $error');
    }
  }

  void _registerQueueHandlersForSongs(List<Map<String, dynamic>> songs) {
    _playback.setQueueHandlers(
      playAtSourceIndex: (sourceIndex) async {
        if (sourceIndex < 0 || sourceIndex >= songs.length) return;

        final song = songs[sourceIndex];
        final videoId = (song['videoId'] as String?) ?? '';
        if (videoId.isEmpty) return;

        final title = (song['title'] as String?) ?? 'Unknown song';
        final artist = (song['artist'] as String?) ?? 'Unknown artist';
        final thumbnailUrl = (song['thumbnailUrl'] as String?) ?? '';
        final durationSeconds = (song['durationSeconds'] as int?) ?? 0;
        final coverBytes = await _downloadImageBytes(thumbnailUrl);

        _playback.setSongName(title);
        _playback.setArtist(artist);
        _playback.setArtistId(song['artistId'] as String?);
        _playback.setCurrentSongPath('yt:$videoId');
        _playback.setCoverImageBytes(coverBytes);

        if (durationSeconds > 0) {
          _playback.setDuration(Duration(seconds: durationSeconds));
        } else {
          _playback.setDuration(Duration.zero);
        }

        await _playback.playYouTubeVideoById(videoId);
        await _playback.applyVolume(_playback.currentSliderValue);
        _playback.markCurrentSourceIndex(sourceIndex);
      },
      prefetchQueueItem: (item) async {
        if (item is! Map<String, dynamic>) return;
        final videoId = (item['videoId'] as String?) ?? '';
        if (videoId.isEmpty) return;
        await _playback.prefetchYouTubeVideoById(videoId);
      },
    );
  }

  Future<void> _restoreSort() async {
    final saved = await PlaylistSortPrefs.load(_playlistId);
    if (saved == null || !mounted) return;
    final match = _PlaylistSort.values.where((option) => option.name == saved);
    if (match.isNotEmpty) setState(() => _sort = match.first);
  }

  void _selectSort(_PlaylistSort value) {
    setState(() => _sort = value);
    Log.i('library', 'playlist sort -> ${value.name}');
    PlaylistSortPrefs.save(
      _playlistId,
      value.name,
      isDefault: value == _PlaylistSort.custom,
    );
  }

  @override
  void initState() {
    super.initState();
    _restoreSort();
    _songSearchController = TextEditingController();
    _playback = context.read<PlaybackModel>();
    UnavailableSongs.instance.ensureLoaded();
    UnavailableSongs.instance.addListener(_onUnavailableChanged);
    _loadSongs().then((_) => _autoplayIfRequested());
    if (_isOwnedByUser) _loadFeaturedStatus();
  }

  Future<void> _loadFeaturedStatus() async {
    final user = FirebaseAuth.instance.currentUser;
    final playlistId = _playlistId;
    if (user == null || playlistId == null) return;
    try {
      final ids = await ProfileService.fetchProfilePlaylistIds(user.uid);
      if (!mounted) return;
      setState(() => _isFeaturedOnProfile = ids.contains(playlistId));
    } catch (error) {
      Log.w('library', 'load featured status failed', error);
    }
  }

  Future<void> _handleToggleFeatured() async {
    final playlistId = _playlistId;
    if (playlistId == null) return;
    final wasFeatured = _isFeaturedOnProfile;
    setState(() => _isFeaturedOnProfile = !wasFeatured);
    try {
      if (wasFeatured) {
        await ProfileService.removeProfilePlaylist(playlistId);
      } else {
        await ProfileService.addProfilePlaylist(playlistId);
      }
      if (!mounted) return;
      AppFlushbar.success(
        context,
        wasFeatured ? 'Removed from your profile' : 'Featured on your profile',
      );
    } catch (error) {
      Log.e('library', 'handle toggle featured failed', error);
      if (!mounted) return;
      setState(() => _isFeaturedOnProfile = wasFeatured);
      AppFlushbar.error(context, "Couldn't update your profile: $error");
    }
  }

  @override
  void dispose() {
    UnavailableSongs.instance.removeListener(_onUnavailableChanged);
    _songSearchController.dispose();
    super.dispose();
  }

  void _onUnavailableChanged() {
    if (mounted) setState(() {});
  }

  bool _availabilityChecked = false;

  Future<void> _checkAvailability() async {
    if (_availabilityChecked) return;
    final ids = _songs
        .map((s) => (s['videoId'] as String?) ?? '')
        .where((id) => id.isNotEmpty && !id.startsWith('drive:'))
        .toSet()
        .toList();
    if (ids.isEmpty) return;
    _availabilityChecked = true;
    try {
      final missing = await YoutubePlaylistService.findUnavailableVideos(ids);
      UnavailableSongs.instance.addAll(missing);
      UnavailableSongs.instance.removeAll(
        ids.where((id) => !missing.contains(id)),
      );
      Log.i(
        'library',
        'availability check: ${missing.length} of ${ids.length} songs unavailable',
      );
    } catch (error) {
      Log.w('library', 'availability check failed', error);
    }
  }

  List<Map<String, dynamic>> _unavailableSongs() => _songs
      .where((s) => UnavailableSongs.instance.contains(s['videoId'] as String?))
      .toList();

  Future<void> _removeSongsWithUndo(List<Map<String, dynamic>> songs) async {
    final playlistId = _playlistId;
    if (playlistId == null || songs.isEmpty) return;
    try {
      if (_itemIdsCachePlaylistId != playlistId) {
        _itemIdsCache = await YoutubePlaylistService.fetchPlaylistItemIds(
          playlistId,
        );
        _itemIdsCachePlaylistId = playlistId;
      }
      final removedIds = <String>{};
      for (final song in songs) {
        final videoId = (song['videoId'] as String?) ?? '';
        final itemId = _itemIdsCache?[videoId];
        if (videoId.isEmpty || itemId == null) continue;
        await YoutubePlaylistService.removeVideoFromPlaylist(itemId);
        _itemIdsCache?.remove(videoId);
        removedIds.add(videoId);
      }
      if (!mounted) return;
      setState(() {
        _songs = _songs
            .where((s) => !removedIds.contains((s['videoId'] as String?) ?? ''))
            .toList();
      });
      _exitSelectionMode();
      if (removedIds.isEmpty) return;
      AppFlushbar.undo(
        context,
        removedIds.length == 1
            ? 'Removed 1 song from the playlist'
            : 'Removed ${removedIds.length} songs from the playlist',
        onUndo: () async {
          try {
            for (final id in removedIds) {
              await YoutubePlaylistService.addVideoToPlaylist(
                playlistId: playlistId,
                videoId: id,
              );
            }
            _itemIdsCachePlaylistId = null;
            if (mounted) unawaited(_loadSongs(forceRefresh: true));
          } catch (error) {
            Log.e('library', 'undo remove failed', error);
            if (mounted) AppFlushbar.error(context, "Couldn't undo: $error");
          }
        },
      );
    } catch (error) {
      Log.e('library', 'removing songs failed', error);
      if (mounted) AppFlushbar.error(context, "Couldn't remove songs: $error");
    }
  }

  Future<void> _removeSelected() => _removeSongsWithUndo(
    _songs
        .where(
          (s) => _selectedVideoIds.contains((s['videoId'] as String?) ?? ''),
        )
        .toList(),
  );

  Future<void> _removeUnavailable() async {
    final broken = _unavailableSongs();
    if (broken.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove unavailable songs?'),
        content: Text(
          '${broken.length} song${broken.length == 1 ? '' : 's'} can no '
          'longer be played on YouTube and will be removed from '
          '"$_displayPlaylistTitle". You can undo this right after.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _removeSongsWithUndo(broken);
  }

  Future<void> _moveSelected() async {
    final selected = _songs
        .where(
          (s) => _selectedVideoIds.contains((s['videoId'] as String?) ?? ''),
        )
        .toList();
    if (selected.isEmpty) return;
    final added = await showAddSongsToPlaylistDialog(
      context,
      songs: selected,
      excludeYoutubePlaylistId: _playlistId,
    );
    if (added != true || !mounted) return;
    await _removeSongsWithUndo(selected);
  }

  @override
  void didUpdateWidget(covariant PlaylistInspectPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldPlaylistId = oldWidget.extra?['playlistId'] as String?;
    final newPlaylistId = _playlistId;
    if (oldPlaylistId != newPlaylistId) {
      _playback.clearPlaylistQueue();
      _songSearchController.clear();
      setState(() {
        _songSearchQuery = '';
        _selectionMode = false;
        _selectedVideoIds.clear();
        _isFeaturedOnProfile = false;
        _sort = _PlaylistSort.custom;
        _availabilityChecked = false;
      });
      _restoreSort();
      _loadSongs();
      if (_isOwnedByUser) _loadFeaturedStatus();
    }
  }

  Widget _buildPlaylistInspectContent() {
    final colorScheme = Theme.of(context).colorScheme;
    if (!_availabilityChecked && !_isLoadingSongs && _songs.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkAvailability());
    }
    if (_isLoadingSongs) {
      return const TrackListSkeleton(
        count: 10,
        scrollable: true,
        padding: EdgeInsets.all(16),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Text(
          _errorMessage!,
          style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 16),
        ),
      );
    }

    if (_songs.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: _handleBack,
                icon: Icon(Icons.arrow_back, color: colorScheme.onSurface),
              ),
              Expanded(
                child: Text(
                  _displayPlaylistTitle,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onSurface,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              _buildPinButton(),
              _buildFeatureButton(),
              _buildShareButton(),
              _buildEditButton(),
              _buildDeleteButton(),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: () => _loadSongs(forceRefresh: true),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Refresh'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorScheme.primaryContainer,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _buildMetadataRow(),
          const SizedBox(height: 16),
          Expanded(
            child: Center(
              child: Text(
                'No songs found in this playlist.',
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 16,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: _selectionMode
              ? [
                  IconButton(
                    onPressed: _exitSelectionMode,
                    icon: Icon(
                      Icons.close_rounded,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${_selectedVideoIds.length} selected',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    onPressed: _selectedVideoIds.isEmpty
                        ? null
                        : _addSelectedToPlaylist,
                    icon: Icon(
                      Icons.playlist_add_rounded,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  if (_isOwnedByUser && _hasRealPlaylistId) ...[
                    IconButton(
                      onPressed: _selectedVideoIds.isEmpty
                          ? null
                          : _moveSelected,
                      icon: Icon(
                        Icons.drive_file_move_outlined,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    IconButton(
                      onPressed: _selectedVideoIds.isEmpty
                          ? null
                          : _removeSelected,
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        color: colorScheme.error,
                      ),
                    ),
                  ],
                ]
              : [
                  IconButton(
                    onPressed: _handleBack,
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      _displayPlaylistTitle,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _buildPinButton(),
                  _buildFeatureButton(),
                  _buildShareButton(),
                  _buildEditButton(),
                  _buildDeleteButton(),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: () => _loadSongs(forceRefresh: true),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Refresh'),
                    style: ElevatedButton.styleFrom(
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
        ),
        const SizedBox(height: 8),
        _buildMetadataRow(),
        const SizedBox(height: 8),
        _buildControlButtons(),
        const SizedBox(height: 8),
        if (_isOwnedByUser &&
            _hasRealPlaylistId &&
            !_selectionMode &&
            _unavailableSongs().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: colorScheme.error),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${_unavailableSongs().length} song'
                      '${_unavailableSongs().length == 1 ? ' is' : 's are'} '
                      'no longer available on YouTube',
                      style: TextStyle(color: colorScheme.onSurface),
                    ),
                  ),
                  TextButton(
                    onPressed: _removeUnavailable,
                    child: const Text('Remove unavailable'),
                  ),
                ],
              ),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: TextField(
                controller: _songSearchController,
                onChanged: (value) {
                  setState(() {
                    _songSearchQuery = value;
                  });
                },
                style: TextStyle(color: colorScheme.onSurface),
                decoration: InputDecoration(
                  hintText: 'Search songs...',
                  hintStyle: TextStyle(
                    color: colorScheme.onSurface.withValues(alpha: 0.6),
                    fontSize: 14,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  suffixIcon: _songSearchQuery.isEmpty
                      ? null
                      : IconButton(
                          icon: Icon(
                            Icons.close_rounded,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          onPressed: () {
                            _songSearchController.clear();
                            setState(() {
                              _songSearchQuery = '';
                            });
                          },
                        ),
                  filled: true,
                  fillColor: colorScheme.onSurface.withValues(alpha: 0.26),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 0,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            NoSelectedMenuFill(
              child: PopupMenuButton<_PlaylistSort>(
                tooltip: '',
                initialValue: _sort,
                onSelected: _selectSort,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                icon: Icon(
                  _sort == _PlaylistSort.custom
                      ? Icons.sort_rounded
                      : Icons.filter_list_rounded,
                  color: _sort == _PlaylistSort.custom
                      ? colorScheme.onSurfaceVariant
                      : colorScheme.primary,
                ),
                itemBuilder: (context) => [
                  for (final option in _PlaylistSort.values)
                    AppMenuItem(
                      value: option,
                      selected: option == _sort,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: option == _sort
                            ? Icon(
                                Icons.check_rounded,
                                color: colorScheme.primary,
                              )
                            : const SizedBox(width: 24),
                        title: Text(option.label),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),
        Expanded(
          child: _filteredSongs.isEmpty
              ? Center(
                  child: Text(
                    'No songs match your search.',
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 16,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: EdgeInsets.only(
                    bottom: FloatingPlayerInset.of(context),
                  ),
                  itemCount: _filteredSongs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final song = _filteredSongs[index];
                    final sourceIndex = _sourceSongIndex(song);
                    if (sourceIndex < 0) {
                      return const SizedBox.shrink();
                    }
                    final title = (song['title'] as String?) ?? 'Unknown song';
                    final artist =
                        (song['artist'] as String?) ?? 'Unknown artist';
                    final artistId = (song['artistId'] as String?) ?? '';
                    final thumbnailUrl =
                        (song['thumbnailUrl'] as String?) ?? '';
                    final durationSeconds =
                        (song['durationSeconds'] as int?) ?? 0;
                    final songDurationLabel = _formatDuration(durationSeconds);
                    final videoId = (song['videoId'] as String?) ?? '';
                    final isLoadingThisSong =
                        videoId.isNotEmpty &&
                        _currentlyLoadingVideoId == videoId;

                    return Builder(
                      builder: (context) {
                        final isCurrentSong = context
                            .select<PlaybackModel, bool>(
                              (playback) =>
                                  playback.currentSongPath == 'yt:$videoId',
                            );
                        final downloads = context.watch<DownloadsProvider>();
                        final isDownloaded = downloads.isDownloaded(videoId);
                        final isDownloadingThisSong = downloads.isDownloading(
                          videoId,
                        );
                        final likedSongs = context.watch<LikedSongsProvider>();
                        final isLiked = likedSongs.isLiked(videoId);

                        return ContextMenuRegion<String>(
                          contextMenu: ContextMenu(
                            borderRadius: BorderRadius.circular(12),
                            entries: [
                              if (!_selectionMode)
                                MenuItem<String>(
                                  value: 'select',
                                  icon: const Icon(Icons.check_box_outlined),
                                  label: const Text('Select'),
                                ),
                              MenuItem<String>(
                                value: 'play_next',
                                icon: const Icon(Icons.playlist_play_rounded),
                                label: const Text('Play next'),
                              ),
                              MenuItem<String>(
                                value: 'add_to_queue',
                                icon: const Icon(Icons.queue_music_rounded),
                                label: const Text('Add to queue'),
                              ),
                              likeMenuItem(context, videoId),
                              MenuItem<String>(
                                value: 'add_to_playlist',
                                icon: const Icon(Icons.playlist_add_rounded),
                                label: const Text('Add to playlist'),
                              ),
                              MenuItem<String>(
                                value: isDownloaded
                                    ? 'remove_download'
                                    : 'download',
                                icon: Icon(
                                  isDownloaded
                                      ? Icons.download_done_rounded
                                      : Icons.download_rounded,
                                ),
                                label: Text(
                                  isDownloaded ? 'Remove download' : 'Download',
                                ),
                              ),
                              MenuItem<String>(
                                value: 'edit_trim',
                                icon: const Icon(Icons.content_cut_rounded),
                                label: const Text('Edit song'),
                              ),
                              MenuItem<String>(
                                value: 'share',
                                icon: const Icon(Icons.share_rounded),
                                label: const Text('Share'),
                              ),
                              if (_isOwnedByUser)
                                MenuItem<String>(
                                  value: 'remove_from_playlist',
                                  icon: const Icon(
                                    Icons.playlist_remove_rounded,
                                  ),
                                  label: const Text('Remove from playlist'),
                                ),
                            ],
                          ),
                          onItemSelected: (value) {
                            if (value == 'select') {
                              _enterSelectionMode(videoId);
                            } else if (value == 'play_next') {
                              _addYouTubeSongToQueue(song);
                            } else if (value == 'add_to_queue') {
                              _appendYouTubeSongToQueue(song);
                            } else if (value == kToggleLikeMenuValue) {
                              toggleLikeFromMenu(
                                context,
                                videoId: videoId,
                                title: title,
                                artist: artist,
                                artistId: artistId,
                                thumbnailUrl: thumbnailUrl,
                              );
                            } else if (value == 'add_to_playlist') {
                              if (_selectionMode &&
                                  _selectedVideoIds.isNotEmpty) {
                                _addSelectedToPlaylist();
                                return;
                              }
                              if (videoId.isEmpty) {
                                AppFlushbar.error(
                                  context,
                                  'This song cannot be added to a playlist.',
                                );
                                return;
                              }
                              showAddToPlaylistDialog(
                                context,
                                videoId: videoId,
                                songTitle: title,
                              );
                            } else if (value == 'download') {
                              if (videoId.isEmpty) return;
                              downloads.download(
                                videoId: videoId,
                                songName: title,
                                artistName: artist,
                                artistId: artistId,
                                durationSeconds: durationSeconds,
                              );
                            } else if (value == 'remove_download') {
                              downloads.remove(videoId);
                            } else if (value == 'edit_trim') {
                              if (videoId.isEmpty) {
                                AppFlushbar.error(
                                  context,
                                  'This song is unavailable.',
                                );
                                return;
                              }
                              showEditSongDialog(
                                context,
                                videoId: videoId,
                                title: title,
                                artist: artist,
                                thumbnailUrl: thumbnailUrl,
                                durationSeconds: durationSeconds,
                                playlistId: _playlistId,
                                playlistName: _displayPlaylistTitle,
                              );
                            } else if (value == 'remove_from_playlist') {
                              _removeSongFromPlaylist(videoId, title);
                            } else if (value == 'share') {
                              if (videoId.isEmpty) {
                                AppFlushbar.error(
                                  context,
                                  'This song is unavailable.',
                                );
                                return;
                              }
                              ShareLinkService.shareSong(context, videoId);
                            }
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              color: isCurrentSong
                                  ? colorScheme.surfaceContainerHigh
                                  : colorScheme.surface,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Material(
                              type: MaterialType.transparency,
                              child: ListTile(
                                leading: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_selectionMode) ...[
                                      Icon(
                                        _selectedVideoIds.contains(videoId)
                                            ? Icons.check_circle_rounded
                                            : Icons.circle_outlined,
                                        color:
                                            _selectedVideoIds.contains(videoId)
                                            ? colorScheme.primary
                                            : colorScheme.onSurfaceVariant,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                    thumbnailUrl.isNotEmpty
                                        ? ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                            child: CachedImage.network(
                                              thumbnailUrl,
                                              width: 56,
                                              height: 56,
                                              cacheWidth: 112,
                                              cacheHeight: 112,
                                              fit: BoxFit.cover,
                                              errorBuilder:
                                                  (
                                                    context,
                                                    error,
                                                    stackTrace,
                                                  ) => Icon(
                                                    Icons.music_note_rounded,
                                                    color:
                                                        colorScheme.onSurface,
                                                  ),
                                            ),
                                          )
                                        : Icon(
                                            Icons.music_note_rounded,
                                            color: colorScheme.onSurface,
                                          ),
                                  ],
                                ),
                                title: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color:
                                        UnavailableSongs.instance.contains(
                                          videoId,
                                        )
                                        ? colorScheme.onSurface.withValues(
                                            alpha: 0.45,
                                          )
                                        : colorScheme.onSurface,
                                  ),
                                ),
                                subtitle:
                                    UnavailableSongs.instance.contains(videoId)
                                    ? Text(
                                        'Not available on YouTube',
                                        style: TextStyle(
                                          color: colorScheme.error,
                                        ),
                                      )
                                    : (artistId.isNotEmpty &&
                                          widget.onOpenArtist != null)
                                    ? ArtistLine(
                                        videoId: videoId,
                                        artist: artist,
                                        title: title,
                                        onTap: () => widget.onOpenArtist!(
                                          artistId,
                                          artist,
                                        ),
                                        style: DefaultTextStyle.of(context)
                                            .style
                                            .copyWith(
                                              color:
                                                  colorScheme.onSurfaceVariant,
                                            ),
                                      )
                                    : ArtistLine(
                                        videoId: videoId,
                                        artist: artist,
                                        title: title,
                                        style: DefaultTextStyle.of(context)
                                            .style
                                            .copyWith(
                                              color:
                                                  colorScheme.onSurfaceVariant,
                                            ),
                                      ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      onPressed: videoId.isEmpty
                                          ? null
                                          : () => likedSongs.toggleLike({
                                              'videoId': videoId,
                                              'title': title,
                                              'artist': artist,
                                              'artistId': artistId,
                                              'thumbnailUrl': thumbnailUrl,
                                              'durationSeconds':
                                                  durationSeconds,
                                            }),
                                      icon: PopOnChange(
                                        trigger: isLiked,
                                        child: Icon(
                                          isLiked
                                              ? Icons.favorite_rounded
                                              : Icons.favorite_border_rounded,
                                          color: isLiked
                                              ? colorScheme.onSurface
                                              : colorScheme.onSurfaceVariant,
                                          size: 18,
                                        ),
                                      ),
                                      splashRadius: 18,
                                    ),
                                    const SizedBox(width: 4),
                                    isLoadingThisSong
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : isDownloadingThisSong
                                        ? IconButton(
                                            onPressed: () => downloads
                                                .cancelDownload(videoId),
                                            splashRadius: 14,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                              minWidth: 18,
                                              minHeight: 18,
                                            ),
                                            icon: SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: Stack(
                                                alignment: Alignment.center,
                                                children: [
                                                  const CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                  ),
                                                  Icon(
                                                    Icons.stop_rounded,
                                                    size: 10,
                                                    color: colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          )
                                        : Text(
                                            songDurationLabel,
                                            style: TextStyle(
                                              color:
                                                  colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                  ],
                                ),
                                onTap: _selectionMode
                                    ? () => _toggleSongSelection(videoId)
                                    : () => _playYouTubeSongAtIndex(
                                        sourceIndex,
                                        song,
                                      ),
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: _buildPlaylistInspectContent(),
    );
  }
}
