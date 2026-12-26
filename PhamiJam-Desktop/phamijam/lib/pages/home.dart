import 'dart:async';
import 'package:phamijam/widgets/like_menu_item.dart';
import 'package:phamijam/widgets/artwork_theme.dart';
import 'package:phamijam/widgets/motion.dart';
import 'package:phamijam/widgets/loading_skeletons.dart';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:phamijam/widgets/discover_page.dart';
import 'package:phamijam/widgets/floating_player_inset.dart';
import 'package:flutter/material.dart';
import 'package:phamijam/widgets/app_menu_item.dart';
import 'package:flutter/services.dart';
import 'package:flutter_context_menu/flutter_context_menu.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:phamijam/components/add_to_playlist_dialog.dart';
import 'package:phamijam/components/audio_player.dart';
import 'package:phamijam/components/edit_song_dialog.dart';
import 'package:phamijam/components/playback_interface.dart';
import 'package:phamijam/pages/friend_activity_page.dart';
import 'package:phamijam/pages/friend_profile_page.dart';
import 'package:phamijam/pages/friends_page.dart';
import 'package:phamijam/pages/fullscreen_video_page.dart';
import 'package:phamijam/pages/search_profiles_page.dart';
import 'package:phamijam/components/listen_along_banner.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/components/remote_session_banner.dart';
import 'package:phamijam/components/sidebar.dart';
import 'package:phamijam/components/sleep_timer_dialog.dart';
import 'package:phamijam/models/play_event.dart';
import 'package:phamijam/providers/edited_songs_provider.dart';
import 'package:phamijam/providers/friends_provider.dart';
import 'package:phamijam/providers/liked_songs_provider.dart';
import 'package:phamijam/providers/playlist_pin_provider.dart';
import 'package:phamijam/providers/profile_provider.dart';
import 'package:phamijam/providers/saved_playlists_provider.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/services/deep_link_service.dart';
import 'package:phamijam/services/download_service.dart';
import 'package:phamijam/services/drive_folder_service.dart';
import 'package:phamijam/services/google_auth_service.dart';
import 'package:phamijam/services/google_drive_auth_service.dart';
import 'package:phamijam/services/listening_history_service.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/windows_media_controls.dart';
import 'package:phamijam/services/listening_stats.dart';
import 'package:phamijam/services/wrapped_stats.dart';
import 'package:phamijam/services/friend_activity_service.dart';
import 'package:phamijam/models/friend_activity_item.dart';
import 'package:phamijam/pages/jamstats_page.dart';
import 'package:phamijam/services/youtube_clients.dart';
import 'package:phamijam/services/playlist_cover_service.dart';
import 'package:phamijam/services/recent_searches_prefs.dart';
import 'package:phamijam/services/presence_service.dart';
import 'package:phamijam/services/profile_service.dart';
import 'package:phamijam/services/share_link_service.dart';
import 'package:phamijam/services/youtube_data_service.dart';
import 'package:phamijam/services/youtube_playlist_service.dart';
import 'package:phamijam/widgets/converter.dart';
import 'package:phamijam/widgets/home_hero_cards.dart';
import 'package:phamijam/widgets/home_jump_back.dart';
import 'package:phamijam/widgets/home_playlist_card.dart';
import 'package:phamijam/widgets/keyboard_shortcuts.dart';
import 'package:phamijam/widgets/music_browse_pages.dart';
import 'package:phamijam/widgets/mixed_playlist_page.dart';
import 'package:phamijam/widgets/playlist_inspect.dart';
import 'package:phamijam/widgets/playlists.dart';
import 'package:phamijam/widgets/liked.dart';
import 'package:phamijam/widgets/profile.dart';
import 'package:phamijam/widgets/recent_artists_row.dart';
import 'package:phamijam/widgets/recent_track_card.dart';
import 'package:phamijam/widgets/settings.dart';
import 'package:phamijam/widgets/google_drive_page.dart';
import 'package:phamijam/widgets/now_playing_panel.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:provider/provider.dart';
import 'package:windows_taskbar/windows_taskbar.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt;
import 'package:ytmusicapi_dart/ytmusicapi_dart.dart';
import 'package:phamijam/widgets/quick_access_row.dart';
import 'package:phamijam/services/mixed_playlist_service.dart';
import 'package:phamijam/widgets/cached_image.dart';

class _YouTubeResolvedStreams {
  const _YouTubeResolvedStreams({
    required this.urls,
    required this.expiresAt,
    this.muxedMp4ByHeight = const <int, String>{},
    this.videoOnlyByHeight = const <int, String>{},
    this.bestAudioUrl,
  });

  final List<String> urls;
  final DateTime expiresAt;
  final Map<int, String> muxedMp4ByHeight;
  final Map<int, String> videoOnlyByHeight;
  final String? bestAudioUrl;
}

class Home extends StatefulWidget {
  const Home({super.key, this.pendingDeepLink});

  final DeepLinkTarget? pendingDeepLink;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  late final TextEditingController _searchController;
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'search');
  double _volumeBeforeMute = 50;
  List<String> _recentSearches = const [];
  late final PlaybackModel _playback;
  late final DownloadsProvider _downloads;
  late final SettingsProvider _settings;
  late final FriendsProvider _friends;
  late final VideoController _sidebarVideoController;
  Future<YTMusic>? _ytmusicFuture;
  YTMusic? _ytmusic;

  final yt.YoutubeExplode _youtubeExplode = yt.YoutubeExplode();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  String? userDisplayName;
  bool _avatarLoadFailed = false;
  String _selectedTab = 'home';
  Map<String, dynamic>? _selectedTabExtra;
  NowPlayingTab? _nowPlayingTab;
  DateTime? _resolveCooldownUntil;
  final Map<String, _YouTubeResolvedStreams> _resolvedStreamsCache =
      <String, _YouTubeResolvedStreams>{};
  final Map<String, Future<_YouTubeResolvedStreams>>
  _resolvingStreamsByVideoId = <String, Future<_YouTubeResolvedStreams>>{};
  List<PlayEvent> _recentlyPlayedTracks = <PlayEvent>[];
  Future<WrappedStats>? _homeWeekStats;
  Future<List<FriendActivityItem>>? _homeFriendsFeed;
  List<Map<String, dynamic>> _myPlaylists = <Map<String, dynamic>>[];
  bool _isLoadingHomeDashboard = false;
  bool _isStartingSongList = false;
  late final PlaylistPinProvider _pins;
  final Set<String> _lookedUpPins = {};
  bool _showingSkipSuggestion = false;
  String? _homeDashboardError;
  String? _currentlyLoadingRecentVideoId;
  bool? _taskbarHasTrack;
  bool? _taskbarIsPlaying;
  int _taskbarFailures = 0;
  Timer? _taskbarRetryTimer;
  static const int _taskbarFailuresBeforeWarning = 10;
  static const int _taskbarMaxRetries = 30;
  WindowsMediaControls? _mediaControls;
  Uint8List? _mediaCoverBytes;
  String? _mediaCoverPath;
  StreamSubscription<DeepLinkTarget>? _deepLinkSubscription;
  StreamSubscription<Map<String, String>>? _playlistCoverSubscription;
  StreamSubscription<List<Map<String, dynamic>>>? _homeMixedSubscription;
  List<Map<String, dynamic>> _homeMixedPlaylists = [];
  Map<String, String> _homeCoverOverrides = {};
  static const Duration _resolvedStreamsTtl = Duration(minutes: 20);
  static const Map<String, String> _youtubeHttpHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0 Safari/537.36',
    'Referer': 'https://www.youtube.com/',
  };

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleHomeKeyEvent);
    _playback = context.read<PlaybackModel>();
    _downloads = context.read<DownloadsProvider>();
    _downloads.resolveStreamUrls = (videoId) =>
        _resolvePlayableYouTubeStreamUrls(videoId, applyQuality: false);
    _sidebarVideoController = VideoController(player.mediaKitPlayer);
    _searchController = TextEditingController();
    RecentSearchesPrefs.load().then((items) {
      if (mounted) setState(() => _recentSearches = items);
    });
    _bindYouTubeEngineToPlayback();
    _playback.bindEditedSongsLookup(
      context.read<EditedSongsProvider>().trimFor,
    );
    _playback.bindAutoplay(
      isEnabled: () => context.read<SettingsProvider>().autoplayEnabled,
      ensureYtMusic: _ensureYtMusic,
    );
    _playback.bindCrossfade(
      isEnabled: () => context.read<SettingsProvider>().crossfadeEnabled,
      duration: () => context.read<SettingsProvider>().crossfadeDuration,
    );
    _settings = context.read<SettingsProvider>();
    _playback.setDiscordRichPresenceEnabled(
      _settings.discordRichPresenceEnabled,
    );
    _settings.addListener(_handleSettingsChanged);
    _checkCurrentUser();
    unawaited(_loadHomeDashboardData());
    _homeMixedSubscription = MixedPlaylistService.watchAll().listen((items) {
      if (mounted) setState(() => _homeMixedPlaylists = items);
    }, onError: (_) {});
    _playlistCoverSubscription = PlaylistCoverService.watchAll().listen(
      _applyPlaylistCoverOverrides,
    );
    final likedSongs = context.read<LikedSongsProvider>();
    final playlistPins = context.read<PlaylistPinProvider>();
    _pins = playlistPins;
    _pins.addListener(_handlePinsChanged);
    final editedSongs = context.read<EditedSongsProvider>();
    final savedPlaylists = context.read<SavedPlaylistsProvider>();
    final profile = context.read<ProfileProvider>();
    final settings = context.read<SettingsProvider>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(likedSongs.refresh());
      unawaited(playlistPins.refresh());
      unawaited(editedSongs.refresh());
      unawaited(savedPlaylists.refresh());
      unawaited(profile.refresh());
      unawaited(settings.refreshHiddenPlaylists());
      unawaited(settings.refreshShowActivityEnabled());
    });
    _friends = context.read<FriendsProvider>();
    _friends.start();
    _registerLogSnapshots();
    WidgetsBinding.instance.addObserver(this);
    PresenceService.startHeartbeat();
    final pendingDeepLink = widget.pendingDeepLink;
    if (pendingDeepLink != null && FirebaseAuth.instance.currentUser != null) {
      unawaited(_handleDeepLink(pendingDeepLink));
    }
    _deepLinkSubscription = DeepLinkService.incomingLinks.listen((target) {
      if (FirebaseAuth.instance.currentUser != null) {
        unawaited(_handleDeepLink(target));
      }
    });
    _playback.addListener(_handlePlaybackChanged);
    if (Platform.isWindows) {
      _playback.addListener(_updateTaskbarThumbnailToolbar);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _updateTaskbarThumbnailToolbar();
      });
      _mediaControls = WindowsMediaControls(
        onPlay: () async {
          if (!_playback.isPlaying) await _handlePlayPauseToggle();
        },
        onPause: () async {
          if (_playback.isPlaying) await _handlePlayPauseToggle();
        },
        onNext: () => _playback.playNext(),
        onPrevious: () => _playback.playPrevious(),
        onSeek: (position) => _playback.seekTo(position),
      )..start();
      _playback.addListener(_updateMediaControls);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _updateMediaControls();
      });
    }
  }

  void _updateMediaControls() {
    final controls = _mediaControls;
    if (controls == null) return;
    final path = _playback.currentSongPath ?? '';
    if (path.isEmpty) {
      controls.update(null);
      return;
    }

    final videoId =
        _playback.currentYouTubeVideoId ??
        (path.startsWith('yt:') ? path.substring(3) : null);
    var artwork = '';
    if (videoId != null && videoId.isNotEmpty) {
      artwork = 'https://i.ytimg.com/vi/$videoId/mqdefault.jpg';
    } else {
      final cover = _playback.coverImageBytes;
      if (cover != null && cover.isNotEmpty) {
        if (identical(cover, _mediaCoverBytes)) {
          artwork = _mediaCoverPath ?? '';
        } else {
          _mediaCoverBytes = cover;
          _mediaCoverPath = null;
          unawaited(
            WindowsMediaControls.coverFileFor(cover).then((coverPath) {
              if (identical(cover, _mediaCoverBytes)) {
                _mediaCoverPath = coverPath;
                _updateMediaControls();
              }
            }),
          );
        }
      }
    }

    controls.update(
      MediaControlsState(
        title: _playback.songName,
        artist: _playback.artistName,
        album: '',
        artwork: artwork,
        playing: _playback.isPlaying,
        canPrevious: true,
        canNext: true,
        position: _playback.progress,
        duration: _playback.duration ?? Duration.zero,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        PresenceService.startHeartbeat();
        break;
      case AppLifecycleState.detached:
        unawaited(PresenceService.goOffline());
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        break;
    }
  }

  void _handlePlaybackChanged() {
    final notice = _playback.playbackNotice;
    if (notice != null) {
      final isError = _playback.playbackNoticeIsError;
      _playback.consumePlaybackNotice();
      if (mounted) {
        if (isError) {
          AppFlushbar.error(context, notice);
        } else {
          AppFlushbar.info(context, notice);
        }
      }
    }
    final song = _playback.suggestedRemovalSong;
    final playlistId = _playback.suggestedRemovalPlaylistId;
    if (song == null || playlistId == null || _showingSkipSuggestion) return;
    if (!context.read<SettingsProvider>().suggestRemovingSkippedSongs) {
      _playback.dismissSkipSuggestion();
      return;
    }
    _showingSkipSuggestion = true;
    _showSkipSuggestionDialog(
      song,
      playlistId,
      _playback.suggestedRemovalPlaylistTitle ?? 'this playlist',
    ).whenComplete(() {
      _showingSkipSuggestion = false;
    });
  }

  void _updateTaskbarThumbnailToolbar() {
    final hasTrack = (_playback.currentSongPath ?? '').isNotEmpty;
    final isPlaying = _playback.isPlaying;
    if (_taskbarHasTrack == hasTrack && _taskbarIsPlaying == isPlaying) {
      return;
    }
    _taskbarHasTrack = hasTrack;
    _taskbarIsPlaying = isPlaying;

    void retryLater(Object error) {
      _taskbarHasTrack = null;
      _taskbarIsPlaying = null;
      _taskbarFailures++;
      if (_taskbarFailures == _taskbarFailuresBeforeWarning) {
        Log.w('taskbar', 'thumbnail toolbar still unavailable', error);
      }
      if (_taskbarFailures < _taskbarMaxRetries) {
        _taskbarRetryTimer?.cancel();
        _taskbarRetryTimer = Timer(const Duration(seconds: 1), () {
          if (mounted) _updateTaskbarThumbnailToolbar();
        });
      }
    }

    void markReady(_) {
      _taskbarFailures = 0;
    }

    if (!hasTrack) {
      unawaited(
        WindowsTaskbar.resetThumbnailToolbar()
            .then(markReady)
            .catchError(retryLater),
      );
      return;
    }

    unawaited(
      WindowsTaskbar.setThumbnailToolbar([
        ThumbnailToolbarButton(
          ThumbnailToolbarAssetIcon('assets/icons/taskbar/previous.ico'),
          'Previous',
          () => _playback.playPrevious(),
        ),
        ThumbnailToolbarButton(
          ThumbnailToolbarAssetIcon(
            isPlaying
                ? 'assets/icons/taskbar/pause.ico'
                : 'assets/icons/taskbar/play.ico',
          ),
          isPlaying ? 'Pause' : 'Play',
          () => _handlePlayPauseToggle(),
        ),
        ThumbnailToolbarButton(
          ThumbnailToolbarAssetIcon('assets/icons/taskbar/next.ico'),
          'Next',
          () => _playback.playNext(),
        ),
      ]).then(markReady).catchError(retryLater),
    );
  }

  Future<void> _showSkipSuggestionDialog(
    Map<String, dynamic> song,
    String playlistId,
    String playlistTitle,
  ) async {
    final title = (song['title'] as String?) ?? 'This song';
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Skipping this a lot?'),
        content: Text(
          'You\'ve skipped "$title" early several times in "$playlistTitle". '
          'Remove it from the playlist?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    await _playback.dismissSkipSuggestion();
    if (remove != true || !mounted) return;

    final videoId = (song['videoId'] as String?) ?? '';
    if (videoId.isEmpty) return;
    try {
      final itemIds = await YoutubePlaylistService.fetchPlaylistItemIds(
        playlistId,
      );
      final itemId = itemIds[videoId];
      if (itemId == null) {
        throw Exception('This song is no longer in the playlist.');
      }
      await YoutubePlaylistService.removeVideoFromPlaylist(itemId);
      if (mounted) AppFlushbar.success(context, 'Removed "$title"');
    } catch (error) {
      if (mounted) {
        AppFlushbar.error(context, "Couldn't remove track: $error");
      }
    }
  }

  void _applyPlaylistCoverOverrides(Map<String, String> overrides) {
    _homeCoverOverrides = overrides;
    if (!mounted) return;
    if (_myPlaylists.isEmpty) {
      setState(() {});
      return;
    }
    setState(() {
      for (final playlist in _myPlaylists) {
        final playlistId = playlist['playlistId'] as String?;
        if (playlistId == null) continue;
        final customCoverUrl = overrides[playlistId];
        playlist['customCoverUrl'] = customCoverUrl;
        playlist['thumbnailUrl'] =
            customCoverUrl ??
            playlist['originalThumbnailUrl'] ??
            playlist['thumbnailUrl'];
      }
    });
  }

  Future<void> _loadHomeDashboardData({bool forceRefresh = false}) async {
    if (!mounted) return;
    setState(() {
      _isLoadingHomeDashboard = true;
      _homeDashboardError = null;
    });

    try {
      final results = await Future.wait([
        ListeningHistoryService.recentEvents(limit: 100),
        YoutubePlaylistService.fetchMyPlaylists(),
      ]);
      final events = results[0] as List<PlayEvent>;
      final playlists = results[1] as List<Map<String, dynamic>>;

      final seen = <String>{};
      final recent = <PlayEvent>[];
      for (final event in events) {
        if (!seen.add(event.videoId)) continue;
        recent.add(event);
        if (recent.length >= 15) break;
      }

      if (!mounted) return;
      setState(() {
        _recentlyPlayedTracks = recent;
        _myPlaylists = playlists;
        _homeWeekStats = ListeningStats.lastSevenDays();
        if (forceRefresh) _homeFriendsFeed = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _homeDashboardError = '$error';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingHomeDashboard = false;
        });
      }
    }
  }

  Future<void> _playRecentlyPlayedTrack(int index) async {
    if (index < 0 || index >= _recentlyPlayedTracks.length) return;
    if (_currentlyLoadingRecentVideoId != null) return;
    final event = _recentlyPlayedTracks[index];
    if (event.videoId.isEmpty) return;

    setState(() => _currentlyLoadingRecentVideoId = event.videoId);
    try {
      await _playYouTubeSelection(
        videoId: event.videoId,
        title: event.title,
        artist: event.artist,
        thumbnailUrl: event.thumbnailUrl,
        artistId: event.channelId ?? '',
      );
      _playback.setPlaylistQueue([
        for (final e in _recentlyPlayedTracks) _playEventToSongMap(e),
      ], startIndex: index);
      _registerRecentlyPlayedQueueHandlers();
    } finally {
      if (mounted) setState(() => _currentlyLoadingRecentVideoId = null);
    }
  }

  Map<String, dynamic> _playEventToSongMap(PlayEvent event) => {
    'videoId': event.videoId,
    'title': event.title,
    'artist': event.artist,
    'artistId': event.channelId,
    'thumbnailUrl': event.thumbnailUrl,
    'durationSeconds': 0,
  };

  void _handleRecentTrackMenuSelection(String value, PlayEvent event) {
    if (event.videoId.isEmpty) {
      AppFlushbar.error(context, 'This song is unavailable.');
      return;
    }
    switch (value) {
      case 'play_next':
        _playback.addToQueue(_playEventToSongMap(event));
        AppFlushbar.info(context, '"${event.title}" will play next.');
      case 'add_to_queue':
        _playback.appendToQueue(_playEventToSongMap(event));
        AppFlushbar.info(context, '"${event.title}" added to queue.');
      case kToggleLikeMenuValue:
        toggleLikeFromMenu(
          context,
          videoId: event.videoId,
          title: event.title,
          artist: event.artist,
          artistId: event.channelId,
          thumbnailUrl: _playEventToSongMap(event)['thumbnailUrl'] as String?,
        );
      case 'add_to_playlist':
        showAddToPlaylistDialog(
          context,
          videoId: event.videoId,
          songTitle: event.title,
        );
      case 'download':
        _downloads.download(
          videoId: event.videoId,
          songName: event.title,
          artistName: event.artist,
          artistId: event.channelId,
        );
      case 'remove_download':
        _downloads.remove(event.videoId);
      case 'edit_trim':
        showEditSongDialog(
          context,
          videoId: event.videoId,
          title: event.title,
          artist: event.artist,
          thumbnailUrl: event.thumbnailUrl,
        );
      case 'share':
        ShareLinkService.shareSong(context, event.videoId);
    }
  }

  void _handleVideoPreviewMenuSelection(String value) {
    final videoId = _playback.currentYouTubeVideoId;
    if (videoId == null || videoId.isEmpty) {
      AppFlushbar.error(context, 'This song is unavailable.');
      return;
    }
    final title = _playback.songName;
    final artist = _playback.artistName;
    switch (value) {
      case 'toggle_like':
        context.read<LikedSongsProvider>().toggleLike({
          'videoId': videoId,
          'title': title,
          'artist': artist,
          'artistId': _playback.currentArtistId,
          'thumbnailUrl': 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        });
      case 'add_to_playlist':
        showAddToPlaylistDialog(context, videoId: videoId, songTitle: title);
      case 'download':
        _downloads.download(
          videoId: videoId,
          songName: title,
          artistName: artist,
          artistId: _playback.currentArtistId,
        );
      case 'remove_download':
        _downloads.remove(videoId);
      case 'edit_trim':
        showEditSongDialog(
          context,
          videoId: videoId,
          title: title,
          artist: artist,
          thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        );
      case 'share':
        ShareLinkService.shareSong(context, videoId);
    }
  }

  void _registerRecentlyPlayedQueueHandlers() {
    _registerSongQueueHandlers([
      for (final e in _recentlyPlayedTracks) _playEventToSongMap(e),
    ]);
  }

  Future<void> _playSongList(
    List<Map<String, dynamic>> songs,
    int index,
  ) async {
    if (index < 0 || index >= songs.length || _isStartingSongList) return;
    final song = songs[index];
    _isStartingSongList = true;
    try {
      await _playYouTubeSelection(
        videoId: (song['videoId'] as String?) ?? '',
        title: (song['title'] as String?) ?? '',
        artist: (song['artist'] as String?) ?? '',
        thumbnailUrl: (song['thumbnailUrl'] as String?) ?? '',
        artistId: (song['artistId'] as String?) ?? '',
      );
      _playback.setPlaylistQueue(songs, startIndex: index);
      _registerSongQueueHandlers(songs);
    } finally {
      _isStartingSongList = false;
    }
  }

  void _registerSongQueueHandlers(List<Map<String, dynamic>> songs) {
    _playback.setQueueHandlers(
      playAtSourceIndex: (sourceIndex) async {
        if (sourceIndex < 0 || sourceIndex >= songs.length) return;
        final song = songs[sourceIndex];
        final videoId = (song['videoId'] as String?) ?? '';
        if (videoId.isEmpty) return;
        await _playYouTubeSelection(
          videoId: videoId,
          title: (song['title'] as String?) ?? 'Unknown song',
          artist: (song['artist'] as String?) ?? 'Unknown artist',
          thumbnailUrl: (song['thumbnailUrl'] as String?) ?? '',
          artistId: (song['artistId'] as String?) ?? '',
        );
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

  Future<Uint8List?> _downloadImageBytes(String imageUrl) async {
    if (imageUrl.isEmpty) return null;
    try {
      final response = await http.get(Uri.parse(imageUrl));
      if (response.statusCode == 200) {
        return response.bodyBytes;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _playYouTubeSelection({
    required String videoId,
    required String title,
    required String artist,
    String thumbnailUrl = '',
    String artistId = '',
    bool detachFromQueue = false,
  }) async {
    if (videoId.isEmpty) return;

    final cover = await _downloadImageBytes(thumbnailUrl);
    _playback.setSongName(title.isEmpty ? 'Unknown song' : title);
    _playback.setArtist(artist.isEmpty ? 'Unknown artist' : artist);
    _playback.setArtistId(artistId.isEmpty ? null : artistId);
    _playback.setCurrentSongPath('yt:$videoId');
    _playback.setCoverImageBytes(cover);
    await _playback.playYouTubeVideoById(videoId);
    await _playback.applyVolume(_playback.currentSliderValue);

    if (detachFromQueue) {
      _playback.setPlaylistQueue([
        {
          'videoId': videoId,
          'title': title,
          'artist': artist,
          'artistId': artistId,
          'thumbnailUrl': thumbnailUrl,
        },
      ], startIndex: 0);
    }
  }

  Future<void> _playLocalSelection({
    required String songPath,
    required String title,
    required String artist,
    Uint8List? coverImageBytes,
  }) async {
    if (songPath.isEmpty) return;

    await _playback.switchToLocalEngine();
    _playback.setDuration(Duration.zero);
    await player.setFilePath(songPath);
    await player.seek(Duration.zero);
    await player.play();

    _playback.setArtist(artist);
    _playback.setArtistId(null);
    _playback.setSongName(title);
    _playback.setCurrentSongPath(songPath);
    _playback.setCoverImageBytes(coverImageBytes);
    _playback.setIsPlaying(true);
    _playback.setIsMuted(_playback.currentSliderValue == 0);
  }

  Future<void> _handlePlayPauseToggle() async {
    if (_playback.needsResumeLoad) {
      if (_playback.hasRestorableQueue) {
        try {
          await _playback.resumeRestoredQueue();
        } catch (error) {
          if (mounted) {
            AppFlushbar.error(context, "Couldn't resume the last played song.");
          }
        }
      } else {
        await _resumeRestoredSong();
      }
      return;
    }
    _playback.togglePlayPause();
  }

  bool _isTextInputFocused() {
    final element = FocusManager.instance.primaryFocus?.context;
    if (element == null) return false;
    var found = false;
    element.visitAncestorElements((ancestor) {
      if (ancestor.widget is EditableText) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  bool _handleHomeKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    if (_nowPlayingTab != null &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        !_isTextInputFocused()) {
      setState(() => _nowPlayingTab = null);
      return true;
    }
    final shortcut = matchShortcut(event);
    if (shortcut == null) return false;
    if (_isTextInputFocused() && shortcut.action != ShortcutAction.search) {
      return false;
    }
    _runShortcut(shortcut.action);
    return true;
  }

  void _runShortcut(ShortcutAction action) {
    final hasTrack = (_playback.currentSongPath ?? '').isNotEmpty;
    switch (action) {
      case ShortcutAction.playPause:
        unawaited(_handlePlayPauseToggle());
      case ShortcutAction.next:
        unawaited(_playback.playNext());
      case ShortcutAction.previous:
        unawaited(_playback.playPrevious());
      case ShortcutAction.seekForward:
        _seekBy(const Duration(seconds: 5));
      case ShortcutAction.seekBack:
        _seekBy(const Duration(seconds: -5));
      case ShortcutAction.shuffle:
        _playback.toggleShuffle();
      case ShortcutAction.repeat:
        _playback.cycleRepeatMode();
      case ShortcutAction.volumeUp:
        _changeVolumeBy(5);
      case ShortcutAction.volumeDown:
        _changeVolumeBy(-5);
      case ShortcutAction.mute:
        final current = _playback.currentSliderValue;
        if (current > 0) {
          _volumeBeforeMute = current;
          unawaited(_playback.applyVolume(0));
        } else {
          unawaited(
            _playback.applyVolume(
              _volumeBeforeMute > 0 ? _volumeBeforeMute : 50,
            ),
          );
        }
      case ShortcutAction.like:
        if ((_playback.currentYouTubeVideoId ?? '').isNotEmpty) {
          final wasLiked = context.read<LikedSongsProvider>().isLiked(
            _playback.currentYouTubeVideoId!,
          );
          _handleVideoPreviewMenuSelection('toggle_like');
          AppFlushbar.info(
            context,
            wasLiked ? 'Removed from Liked Songs' : 'Added to Liked Songs',
          );
        }
      case ShortcutAction.fullscreenVideo:
        if (hasTrack && (_playback.currentYouTubeVideoId ?? '').isNotEmpty) {
          _openFullscreenVideo();
        }
      case ShortcutAction.search:
        _searchFocusNode.requestFocus();
        _searchController.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _searchController.text.length,
        );
      case ShortcutAction.showShortcuts:
        unawaited(showKeyboardShortcutsDialog(context));
      case ShortcutAction.leaveFullscreen:
        break;
    }
  }

  void _seekBy(Duration offset) {
    if ((_playback.currentSongPath ?? '').isEmpty) return;
    final duration = _playback.duration ?? Duration.zero;
    var target = _playback.progress + offset;
    if (target < Duration.zero) target = Duration.zero;
    if (duration > Duration.zero && target > duration) target = duration;
    unawaited(_playback.seekTo(target));
  }

  void _changeVolumeBy(double delta) {
    final next = (_playback.currentSliderValue + delta).clamp(0.0, 100.0);
    unawaited(_playback.applyVolume(next.toDouble()));
  }

  Future<void> _openFullscreenVideo() {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            FullscreenVideoPage(loadAvailableHeights: _availableVideoHeights),
        fullscreenDialog: true,
      ),
    );
  }

  void _registerLogSnapshots() {
    final log = LogService.instance;
    final settings = context.read<SettingsProvider>();
    final downloads = context.read<DownloadsProvider>();
    log.registerSnapshot(
      'Player',
      () => [
        'song: "${_playback.songName}" by ${_playback.artistName} '
            '[${_playback.currentSongPath ?? 'none'}]',
        'playing: ${_playback.isPlaying}, engine: ${_playback.engine.name}',
        'position: ${_playback.progress.inSeconds}s / '
            '${_playback.duration?.inSeconds ?? 0}s',
        'queue: ${_playback.queue.length} upcoming',
        'shuffle: ${_playback.isShuffled}, repeat: ${_playback.repeatMode.name}',
        'sleep timer: ${_playback.hasSleepTimer ? 'on' : 'off'}',
        'listen along: ${_playback.isListeningAlong}, '
            'remote controlling: ${_playback.isRemoteControlling}',
        'current tab: $_selectedTab',
      ].join('\n'),
    );
    log.registerSnapshot(
      'Settings',
      () => [
        'search engine: ${settings.searchEngine.name}',
        'autoplay: ${settings.autoplayEnabled}',
        'crossfade: ${settings.crossfadeEnabled} (${settings.crossfadeDurationMs} ms)',
        'artwork colors: ${settings.artworkColors}',
        'Discord rich presence: ${settings.discordRichPresenceEnabled}',
        'show activity: ${settings.showActivityEnabled}',
        'suggest removing skipped: ${settings.suggestRemovingSkippedSongs}',
      ].join('\n'),
    );
    log.registerSnapshot(
      'Downloads',
      () => '${downloads.totalTracks} items, ${downloads.totalSizeBytes} bytes',
    );
  }

  Future<void> _resumeRestoredSong() async {
    final path = _playback.currentSongPath;
    if (path == null || path.isEmpty) return;
    Log.i('player', 'resuming last played song from home');

    try {
      if (path.startsWith('yt:')) {
        final videoId = path.substring(3);
        await _playYouTubeSelection(
          videoId: videoId,
          title: _playback.songName,
          artist: _playback.artistName,
          artistId: _playback.currentArtistId ?? '',
          thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        );
        return;
      }

      await _playLocalSelection(
        songPath: path,
        title: _playback.songName,
        artist: _playback.artistName,
        coverImageBytes: _playback.coverImageBytes,
      );
    } catch (error, stackTrace) {
      Log.e('player', 'resuming last played song failed', error, stackTrace);
      if (!mounted) return;
      AppFlushbar.error(context, "Couldn't resume the last played song.");
    }
  }

  Future<YTMusic> _ensureYtMusic() {
    _ytmusicFuture ??= YTMusic.create()
        .then((ytmusic) {
          _ytmusic = ytmusic;
          return ytmusic;
        })
        .catchError((Object error) {
          Log.e('search', 'could not start YouTube Music client', error);
          throw error;
        });
    return _ytmusicFuture!;
  }

  Future<void> _submitSearch() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;
    Log.i('search', 'search submitted (query length ${query.length})');
    unawaited(
      RecentSearchesPrefs.record(query).then((items) {
        if (mounted && items.isNotEmpty) {
          setState(() => _recentSearches = items);
        }
      }),
    );

    await _ensureYtMusic();
    if (!mounted) return;
    setState(() {
      _selectedTab = 'music_search';
      _selectedTabExtra = {'query': query};
    });
  }

  List<String> _applyQualityPreference(_YouTubeResolvedStreams resolved) {
    final preferred = _playback.preferredVideoHeight;
    if (preferred == null || resolved.muxedMp4ByHeight.isEmpty) {
      return resolved.urls;
    }
    final heights = resolved.muxedMp4ByHeight.keys.toList()..sort();
    final below = heights.where((h) => h <= preferred);
    final chosen = below.isNotEmpty ? below.last : heights.first;
    final chosenUrl = resolved.muxedMp4ByHeight[chosen]!;
    return [chosenUrl, ...resolved.urls.where((u) => u != chosenUrl)];
  }

  Future<List<int>> _availableVideoHeights(String videoId) async {
    await _resolvePlayableYouTubeStreamUrls(videoId, applyQuality: false);
    final cached = _resolvedStreamsCache[videoId];
    if (cached == null) return const <int>[];
    return {
      ...cached.muxedMp4ByHeight.keys,
      ...cached.videoOnlyByHeight.keys,
    }.toList()..sort((a, b) => b.compareTo(a));
  }

  static const _autoVideoHeight = 480;

  String? _pickVideoOnlyUrl(_YouTubeResolvedStreams resolved) {
    if (resolved.videoOnlyByHeight.isEmpty || resolved.bestAudioUrl == null) {
      return null;
    }
    final preferred = _playback.preferredVideoHeight;
    if (resolved.muxedMp4ByHeight.isNotEmpty &&
        (preferred == null ||
            resolved.muxedMp4ByHeight.containsKey(preferred))) {
      return null;
    }
    final target = preferred ?? _autoVideoHeight;
    final heights = resolved.videoOnlyByHeight.keys.toList()..sort();
    final below = heights.where((h) => h <= target);
    final chosen = below.isNotEmpty ? below.last : heights.first;
    return resolved.videoOnlyByHeight[chosen];
  }

  static int _videoCodecRank(yt.VideoOnlyStreamInfo stream) {
    final codec = stream.videoCodec.toLowerCase();
    final isMp4 = stream.container.name.toLowerCase() == 'mp4';
    if (codec.startsWith('avc1') && isMp4) return 0;
    if (isMp4 && !codec.startsWith('av01')) return 1;
    if (!codec.startsWith('av01') && !codec.startsWith('vp09')) return 2;
    if (codec.startsWith('vp09')) return 3;
    return 4;
  }

  Future<List<String>> _resolvePlayableYouTubeStreamUrls(
    String videoId, {
    bool applyQuality = true,
  }) async {
    final resolved = await _resolveYouTubeStreams(videoId);
    return applyQuality ? _applyQualityPreference(resolved) : resolved.urls;
  }

  Future<_YouTubeResolvedStreams> _resolveYouTubeStreams(String videoId) async {
    final now = DateTime.now();
    final cached = _resolvedStreamsCache[videoId];
    if (cached != null &&
        cached.expiresAt.isAfter(now) &&
        cached.urls.isNotEmpty) {
      return cached;
    }

    final inFlight = _resolvingStreamsByVideoId[videoId];
    if (inFlight != null) {
      return inFlight;
    }

    final resolveFuture = (() async {
      final resolveWatch = Stopwatch()..start();
      yt.StreamManifest manifest;
      try {
        manifest = await _youtubeExplode.videos.streamsClient.getManifest(
          videoId,
          ytClients: [YoutubeClients.visionOs],
          requireWatchPage: true,
        );
      } catch (error) {
        Log.e(
          'resolver',
          'manifest fetch failed for $videoId after '
              '${resolveWatch.elapsedMilliseconds} ms',
          error,
        );
        if (error.toString().contains('RequestLimitExceeded')) {
          final alreadyCooling =
              _resolveCooldownUntil != null &&
              DateTime.now().isBefore(_resolveCooldownUntil!);
          _resolveCooldownUntil = DateTime.now().add(
            const Duration(seconds: 60),
          );
          if (!alreadyCooling && mounted) {
            AppFlushbar.info(
              context,
              'YouTube is limiting requests right now. Songs may load slowly '
              'for a minute.',
            );
          }
          Log.w(
            'resolver',
            'YouTube is rate limiting us, pausing background look-ups for 60 s',
          );
        }
        rethrow;
      }

      final candidates = <String>[];

      bool isHeAac(yt.AudioOnlyStreamInfo stream) {
        final codec = stream.audioCodec.toLowerCase();
        return codec.contains('mp4a.40.5') || codec.contains('mp4a.40.29');
      }

      final safeAudio = manifest.audioOnly.where((s) => !isHeAac(s)).toList();
      final audioOnly = safeAudio.isNotEmpty
          ? safeAudio
          : manifest.audioOnly.toList();
      final mp4AudioOnly = audioOnly.where(
        (stream) => stream.container.name.toLowerCase() == 'mp4',
      );
      final otherAudioOnly = audioOnly.where(
        (stream) => stream.container.name.toLowerCase() != 'mp4',
      );
      final mp4Muxed = manifest.muxed.where(
        (stream) => stream.container.name.toLowerCase() == 'mp4',
      );
      final otherMuxed = manifest.muxed.where(
        (stream) => stream.container.name.toLowerCase() != 'mp4',
      );

      if (mp4Muxed.isNotEmpty) {
        candidates.add(mp4Muxed.withHighestBitrate().url.toString());
      }
      if (mp4AudioOnly.isNotEmpty) {
        candidates.add(mp4AudioOnly.withHighestBitrate().url.toString());
      }
      if (otherMuxed.isNotEmpty) {
        candidates.add(otherMuxed.withHighestBitrate().url.toString());
      }
      if (otherAudioOnly.isNotEmpty) {
        candidates.add(otherAudioOnly.withHighestBitrate().url.toString());
      }

      for (final stream in mp4Muxed) {
        candidates.add(stream.url.toString());
      }
      for (final stream in mp4AudioOnly) {
        candidates.add(stream.url.toString());
      }
      for (final stream in otherMuxed) {
        candidates.add(stream.url.toString());
      }
      for (final stream in otherAudioOnly) {
        candidates.add(stream.url.toString());
      }

      final deduped = <String>[];
      for (final candidate in candidates) {
        if (!deduped.contains(candidate)) {
          deduped.add(candidate);
        }
      }

      if (deduped.isEmpty) {
        Log.e('resolver', 'no playable streams in manifest for $videoId');
        throw Exception('No playable streams found for this video.');
      }
      Log.i(
        'resolver',
        'resolved $videoId in ${resolveWatch.elapsedMilliseconds} ms '
            '(${deduped.length} candidates)',
      );

      final muxedMp4ByHeight = <int, String>{};
      for (final stream in mp4Muxed) {
        final height = stream.videoResolution.height;
        final existing = muxedMp4ByHeight[height];
        if (existing == null) {
          muxedMp4ByHeight[height] = stream.url.toString();
        }
      }

      final bestVideoByHeight = <int, yt.VideoOnlyStreamInfo>{};
      for (final stream in manifest.videoOnly) {
        final height = stream.videoResolution.height;
        if (height <= 0 || height > 1080) continue;
        final existing = bestVideoByHeight[height];
        if (existing == null) {
          bestVideoByHeight[height] = stream;
          continue;
        }
        final byRank = _videoCodecRank(
          stream,
        ).compareTo(_videoCodecRank(existing));
        if (byRank < 0 ||
            (byRank == 0 &&
                stream.bitrate.bitsPerSecond >
                    existing.bitrate.bitsPerSecond)) {
          bestVideoByHeight[height] = stream;
        }
      }

      final bestAudio = mp4AudioOnly.isNotEmpty
          ? mp4AudioOnly.withHighestBitrate()
          : (otherAudioOnly.isNotEmpty
                ? otherAudioOnly.withHighestBitrate()
                : null);

      final resolved = _YouTubeResolvedStreams(
        urls: deduped,
        expiresAt: DateTime.now().add(_resolvedStreamsTtl),
        muxedMp4ByHeight: muxedMp4ByHeight,
        videoOnlyByHeight: {
          for (final entry in bestVideoByHeight.entries)
            entry.key: entry.value.url.toString(),
        },
        bestAudioUrl: bestAudio?.url.toString(),
      );
      _resolvedStreamsCache[videoId] = resolved;

      return resolved;
    })();

    _resolvingStreamsByVideoId[videoId] = resolveFuture;

    try {
      return await resolveFuture;
    } finally {
      _resolvingStreamsByVideoId.remove(videoId);
    }
  }

  Future<void> _prefetchYouTubeStreamUrls(String videoId) async {
    if (videoId.isEmpty) return;
    final cooldown = _resolveCooldownUntil;
    if (cooldown != null && DateTime.now().isBefore(cooldown)) return;
    await _resolvePlayableYouTubeStreamUrls(videoId);
  }

  Future<void> _openDownloadedFile(
    String path, {
    AppAudioPlayer? target,
    Duration? startAt,
    bool autoPlay = true,
    bool silent = false,
  }) async {
    final effectiveTarget = target ?? player;
    final isMain = target == null;
    final start = startAt ?? (isMain ? _playback.trimStart : null);
    await effectiveTarget.setFilePath(
      path,
      start: start != null && start > Duration.zero ? start : null,
    );
    if (isMain && !silent) {
      final effectivePercent = _playback.effectiveVolumePercent;
      await effectiveTarget.setVolume(effectivePercent / 100);
      _playback.setIsMuted(_playback.currentSliderValue == 0);
    } else {
      await effectiveTarget.setVolume(0);
    }
    if (!autoPlay) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await effectiveTarget.play();
  }

  Future<void> _openYouTubeStream(
    String streamUrl, {
    Map<String, String>? headers,
    String? externalAudioUrl,
    AppAudioPlayer? target,
    Duration? startAt,
    bool autoPlay = true,
    bool silent = false,
  }) async {
    final effectiveTarget = target ?? player;
    final isMain = target == null;
    final start = startAt ?? (isMain ? _playback.trimStart : null);
    await effectiveTarget.setUrl(
      streamUrl,
      headers: headers,
      start: start != null && start > Duration.zero ? start : null,
      externalAudioUrl: externalAudioUrl,
    );

    if (isMain && !silent) {
      final effectivePercent = _playback.effectiveVolumePercent;
      await effectiveTarget.setVolume(effectivePercent / 100);
      _playback.setIsMuted(_playback.currentSliderValue == 0);
    } else {
      await effectiveTarget.setVolume(0);
    }
    if (!autoPlay) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await effectiveTarget.play();
  }

  void _bindYouTubeEngineToPlayback() {
    _playback.bindYouTubeCallbacks(
      loadVideoById:
          (
            videoId, {
            AppAudioPlayer? target,
            Duration? startAt,
            bool autoPlay = true,
            bool silent = false,
          }) async {
            final effectiveTarget = target ?? player;
            if (target == null && autoPlay) {
              try {
                await player.pause();
              } catch (_) {}
              try {
                await player.stop();
              } catch (_) {}
            }

            final localPath = _downloads.localPathFor(videoId);
            if (localPath != null) {
              Log.i('audio', 'playing downloaded file for $videoId');
              await _openDownloadedFile(
                localPath,
                target: target,
                startAt: startAt,
                autoPlay: autoPlay,
                silent: silent,
              );
              return;
            }

            if (target == null) {
              final resolved = await _resolveYouTubeStreams(videoId);
              final videoUrl = _pickVideoOnlyUrl(resolved);
              final audioUrl = resolved.bestAudioUrl;
              if (videoUrl != null && audioUrl != null) {
                try {
                  await _openYouTubeStream(
                    videoUrl,
                    headers: _youtubeHttpHeaders,
                    externalAudioUrl: audioUrl,
                    startAt: startAt,
                    autoPlay: autoPlay,
                    silent: silent,
                  );
                  Log.i(
                    'audio',
                    'opened video with separate audio for $videoId',
                  );
                  return;
                } catch (error) {
                  Log.w(
                    'audio',
                    'video with separate audio failed for $videoId, '
                        'falling back to audio only',
                    error,
                  );
                  try {
                    await player.stop();
                  } catch (_) {}
                }
              }
            }

            final streamUrls = await _resolvePlayableYouTubeStreamUrls(videoId);
            Object? lastError;
            var candidateNumber = 0;

            for (final streamUrl in streamUrls) {
              candidateNumber++;
              try {
                await _openYouTubeStream(
                  streamUrl,
                  headers: _youtubeHttpHeaders,
                  target: target,
                  startAt: startAt,
                  autoPlay: autoPlay,
                  silent: silent,
                );
                Log.i(
                  'audio',
                  'candidate $candidateNumber/${streamUrls.length} opened for '
                      '$videoId (with headers)',
                );
                return;
              } catch (error) {
                lastError = error;
                Log.w(
                  'audio',
                  'candidate $candidateNumber/${streamUrls.length} failed with '
                      'headers for $videoId',
                  error,
                );
                try {
                  await effectiveTarget.stop();
                } catch (_) {}
              }

              try {
                await _openYouTubeStream(
                  streamUrl,
                  target: target,
                  startAt: startAt,
                  autoPlay: autoPlay,
                  silent: silent,
                );
                Log.i(
                  'audio',
                  'candidate $candidateNumber/${streamUrls.length} opened for '
                      '$videoId (without headers)',
                );
                return;
              } catch (error) {
                lastError = error;
                Log.w(
                  'audio',
                  'candidate $candidateNumber/${streamUrls.length} failed '
                      'without headers for $videoId',
                  error,
                );
                try {
                  await effectiveTarget.stop();
                } catch (_) {}
              }
            }

            Log.e(
              'audio',
              'all ${streamUrls.length} stream candidates failed for $videoId',
              lastError,
            );
            throw Exception(
              'Failed to open any playable stream for this video. $lastError',
            );
          },
      prefetchVideoById: _prefetchYouTubeStreamUrls,
      play: player.play,
      pause: player.pause,
      seek: player.seek,
      setVolume: (sliderValue) async {
        await player.setVolume(sliderValue.clamp(0, 100).toDouble() / 100);
      },
    );
  }

  Future<void> _onSidebarTabSelected(
    String tab, {
    Map<String, dynamic>? extra,
  }) async {
    if (!mounted) return;
    Log.i('nav', 'tab: $_selectedTab -> $tab');
    setState(() {
      _selectedTab = tab;
      _selectedTabExtra = extra;
    });
  }

  Future<void> _handleDeepLink(DeepLinkTarget target) async {
    Log.i('deeplink', 'opening ${target.type.name} link');
    try {
      if (target.type == DeepLinkType.song) {
        final video = await YoutubeDataService.fetchVideoById(target.id);
        if (video == null || !mounted) return;
        await _playYouTubeSelection(
          videoId: target.id,
          title: video['title'] as String? ?? '',
          artist: video['artist'] as String? ?? '',
          thumbnailUrl: video['thumbnailUrl'] as String? ?? '',
          artistId: video['artistId'] as String? ?? '',
          detachFromQueue: true,
        );
        return;
      }

      if (target.type == DeepLinkType.profile) {
        final resolvedUid = await ProfileService.resolveProfileLinkId(
          target.id,
        );
        if (!mounted) return;
        final ownUid = FirebaseAuth.instance.currentUser?.uid;
        _onSidebarTabSelected(
          resolvedUid == ownUid ? 'profile' : 'friend_profile',
          extra: resolvedUid == ownUid ? null : {'uid': resolvedUid},
        );
        return;
      }

      if (target.type == DeepLinkType.listenAlong) {
        final resolvedUid = await ProfileService.resolveProfileLinkId(
          target.id,
        );
        if (!mounted || resolvedUid.isEmpty) return;
        final ownUid = FirebaseAuth.instance.currentUser?.uid;
        if (resolvedUid == ownUid) return;
        if (!_friends.isFriend(resolvedUid)) {
          _onSidebarTabSelected('friend_profile', extra: {'uid': resolvedUid});
          AppFlushbar.error(
            context,
            'Add them as a friend first to listen along.',
          );
          return;
        }
        final profile = await ProfileService.fetchProfile(resolvedUid);
        if (!mounted) return;
        final displayName =
            (profile.displayNameOverride?.trim().isNotEmpty ?? false)
            ? profile.displayNameOverride!.trim()
            : 'PhamiJam User';
        await _playback.startListenAlong(
          resolvedUid,
          friendDisplayName: displayName,
        );
        if (!mounted) return;
        AppFlushbar.success(context, 'Listening along with $displayName');
        return;
      }

      final playlist = await YoutubePlaylistService.fetchPlaylistMetadata(
        target.id,
      );
      if (playlist == null || !mounted) return;
      _onSidebarTabSelected(
        'playlist_inspect',
        extra: {
          'playlistId': target.id,
          'playlistTitle': playlist['title'],
          'thumbnailUrl': playlist['thumbnailUrl'],
        },
      );
    } catch (error, stackTrace) {
      Log.e('deeplink', 'opening shared link failed', error, stackTrace);
      if (mounted) {
        AppFlushbar.error(context, "Couldn't open the shared link.");
      }
    }
  }

  Widget _buildHomeSectionTitle(String title, {VoidCallback? onSeeAll}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (onSeeAll != null)
            TextButton(
              onPressed: onSeeAll,
              style: TextButton.styleFrom(
                foregroundColor: colorScheme.onSurfaceVariant,
              ),
              child: const Text('See all'),
            ),
        ],
      ),
    );
  }

  Widget _buildRecentArtistsSection() {
    if (_recentlyPlayedTracks.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHomeSectionTitle('Recently Played Artists'),
        RecentArtistsRow(
          events: _recentlyPlayedTracks,
          maxArtists: _recentlyPlayedTracks.length,
          onOpenArtist: (channelId, artistName) {
            _onSidebarTabSelected(
              'artist_details',
              extra: {
                'artistId': channelId,
                'artistName': artistName,
                'backTab': 'home',
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildYourPlaylistsSection() {
    final colorScheme = Theme.of(context).colorScheme;
    final pins = context.watch<PlaylistPinProvider>();
    final settings = context.watch<SettingsProvider>();
    final visibleMyPlaylists = _myPlaylists
        .where(
          (p) => !settings.isPlaylistHidden((p['playlistId'] as String?) ?? ''),
        )
        .toList();
    final playlists = visibleMyPlaylists
        .where((p) => !pins.isPinned((p['playlistId'] as String?) ?? ''))
        .toList();
    final mixedCards = <Map<String, dynamic>>[
      for (final m in _homeMixedPlaylists)
        if (!pins.isPinned('mixed-${m['id']}'))
          () {
            final tracks = ((m['tracks'] as List?) ?? const [])
                .whereType<Map>();
            final custom = _homeCoverOverrides['mixed-${m['id']}'];
            return <String, dynamic>{
              'mixedId': m['id'],
              'title': m['title'],
              'itemCount': tracks.length,
              'thumbnailUrl': (custom != null && custom.isNotEmpty)
                  ? custom
                  : tracks
                        .map((t) => (t['thumbnailUrl'] as String?) ?? '')
                        .firstWhere((u) => u.isNotEmpty, orElse: () => ''),
            };
          }(),
    ];
    final entries = <Map<String, dynamic>>[...playlists, ...mixedCards];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHomeSectionTitle(
          'Your Playlists',
          onSeeAll: () => _onSidebarTabSelected('playlists'),
        ),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              pins.pinnedOrder.isEmpty
                  ? 'No playlists yet.'
                  : 'All your playlists are pinned above.',
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          )
        else
          SizedBox(
            height: 240,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: entries.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, index) {
                final playlist = entries[index];
                final mixedId = playlist['mixedId'] as String?;
                if (mixedId != null) {
                  return HomePlaylistCard(
                    playlist: playlist,
                    isPinned: false,
                    onTogglePin: () => pins.togglePin('mixed-$mixedId'),
                    onTap: () => _onSidebarTabSelected(
                      'mixed_playlist',
                      extra: {'playlistId': mixedId},
                    ),
                  );
                }
                final playlistId = playlist['playlistId'] as String?;
                return HomePlaylistCard(
                  playlist: playlist,
                  isPinned: playlistId != null && pins.isPinned(playlistId),
                  onTogglePin: playlistId == null
                      ? null
                      : () => pins.togglePin(playlistId),
                  onEdited: playlistId == null
                      ? null
                      : (title, description, privacyStatus) {
                          setState(() {
                            playlist['title'] = title;
                            playlist['description'] = description;
                            playlist['privacyStatus'] = privacyStatus;
                          });
                        },
                  onCoverChanged: playlistId == null
                      ? null
                      : (customCoverUrl) {
                          setState(() {
                            playlist['customCoverUrl'] = customCoverUrl;
                            playlist['thumbnailUrl'] =
                                customCoverUrl ??
                                playlist['originalThumbnailUrl'] ??
                                playlist['thumbnailUrl'];
                          });
                        },
                  onDeleted: playlistId == null
                      ? null
                      : () {
                          setState(() {
                            _myPlaylists.removeWhere(
                              (p) => (p['playlistId'] as String?) == playlistId,
                            );
                          });
                        },
                  onTap: () => _onSidebarTabSelected(
                    'playlist_inspect',
                    extra: {
                      'playlistId': playlist['playlistId'],
                      'playlistTitle': playlist['title'],
                    },
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  void _openYoutubePlaylist(Map<String, dynamic> playlist) {
    _onSidebarTabSelected(
      'playlist_inspect',
      extra: {
        'playlistId': playlist['playlistId'],
        'playlistTitle': playlist['title'],
      },
    );
  }

  void _openMixedPlaylist(String id) {
    _onSidebarTabSelected('mixed_playlist', extra: {'playlistId': id});
  }

  Future<void> _handlePinsChanged() async {
    if (_isLoadingHomeDashboard || !_pins.hasLoadedOnce) return;
    final unknown = _pins.pinnedOrder
        .where(
          (key) =>
              !key.startsWith('mixed-') &&
              !_myPlaylists.any((p) => p['playlistId'] == key),
        )
        .toSet();
    if (unknown.difference(_lookedUpPins).isEmpty) return;
    _lookedUpPins.addAll(unknown);
    try {
      final playlists = await YoutubePlaylistService.fetchMyPlaylists();
      if (mounted) setState(() => _myPlaylists = playlists);
    } catch (error) {
      Log.w('home', 'loading newly pinned playlists failed', error);
    }
  }

  Widget _buildQuickAccessSection() {
    final pins = context.watch<PlaylistPinProvider>();
    final settings = context.watch<SettingsProvider>();
    final hasPinned = pins.pinnedOrder.any((key) {
      if (key.startsWith('mixed-')) {
        return _homeMixedPlaylists.any((p) => p['id'] == key.substring(6));
      }
      return _myPlaylists.any(
        (p) =>
            p['playlistId'] == key &&
            !settings.isPlaylistHidden((p['playlistId'] as String?) ?? ''),
      );
    });
    if (!hasPinned) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHomeSectionTitle('Quick access'),
        QuickAccessRow(
          youtubePlaylists: _myPlaylists,
          mixedPlaylists: _homeMixedPlaylists,
          coverOverrides: _homeCoverOverrides,
          onOpenYoutube: _openYoutubePlaylist,
          onOpenMixed: _openMixedPlaylist,
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildJumpBackInSection() {
    if (_recentlyPlayedTracks.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHomeSectionTitle('Recently Played'),
        SizedBox(
          height: 210,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _recentlyPlayedTracks.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final event = _recentlyPlayedTracks[index];
              return Builder(
                builder: (context) {
                  final likedSongs = context.watch<LikedSongsProvider>();
                  final downloads = context.watch<DownloadsProvider>();
                  final isCurrentSong = context.select<PlaybackModel, bool>(
                    (playback) =>
                        playback.currentSongPath == 'yt:${event.videoId}',
                  );
                  final isDownloaded = downloads.isDownloaded(event.videoId);
                  return RecentTrackCard(
                    event: event,
                    isActive: isCurrentSong,
                    onTap: () => _playRecentlyPlayedTrack(index),
                    menuEntries: [
                      (
                        value: 'play_next',
                        icon: Icons.playlist_play_rounded,
                        label: 'Play next',
                      ),
                      (
                        value: 'add_to_queue',
                        icon: Icons.queue_music_rounded,
                        label: 'Add to queue',
                      ),
                      likedSongs.isLiked(event.videoId)
                          ? (
                              value: kToggleLikeMenuValue,
                              icon: Icons.favorite_rounded,
                              label: 'Remove from Liked Songs',
                            )
                          : (
                              value: kToggleLikeMenuValue,
                              icon: Icons.favorite_border_rounded,
                              label: 'Add to Liked Songs',
                            ),
                      (
                        value: 'add_to_playlist',
                        icon: Icons.playlist_add_rounded,
                        label: 'Add to playlist',
                      ),
                      (
                        value: isDownloaded ? 'remove_download' : 'download',
                        icon: isDownloaded
                            ? Icons.download_done_rounded
                            : Icons.download_rounded,
                        label: isDownloaded ? 'Remove download' : 'Download',
                      ),
                      (
                        value: 'edit_trim',
                        icon: Icons.content_cut_rounded,
                        label: 'Edit song',
                      ),
                      (
                        value: 'share',
                        icon: Icons.share_rounded,
                        label: 'Share',
                      ),
                    ],
                    onMenuSelected: (value) =>
                        _handleRecentTrackMenuSelection(value, event),
                    isLiked: likedSongs.isLiked(event.videoId),
                    onToggleLike: () =>
                        likedSongs.toggleLike(_playEventToSongMap(event)),
                    isDownloaded: isDownloaded,
                    onToggleDownload: () {
                      if (isDownloaded) {
                        downloads.remove(event.videoId);
                      } else {
                        downloads.download(
                          videoId: event.videoId,
                          songName: event.title,
                          artistName: event.artist,
                          artistId: event.channelId,
                        );
                      }
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    final part = hour < 5
        ? 'Good night'
        : hour < 12
        ? 'Good morning'
        : hour < 18
        ? 'Good afternoon'
        : 'Good evening';
    return userDisplayName == null ? part : '$part, $userDisplayName';
  }

  Future<List<FriendActivityItem>> get _friendsFeed {
    final existing = _homeFriendsFeed;
    if (existing != null) return existing;
    if (!_friends.hasLoadedOnce) return Future.value(const []);
    return _homeFriendsFeed = FriendActivityService.fetchFeed(_friends.friends)
        .catchError((Object error) {
          Log.w('home', 'friend activity for home failed', error);
          return const <FriendActivityItem>[];
        });
  }

  void _openJamstats() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const JamstatsPage()));
  }

  JumpBackPlaylist? _jumpBackPlaylistFor(String? key) {
    if (key == null || key.isEmpty) return null;
    if (key.startsWith('mixed-')) {
      final id = key.substring(6);
      for (final m in _homeMixedPlaylists) {
        if (m['id'] != id) continue;
        final tracks = ((m['tracks'] as List?) ?? const []).whereType<Map>();
        final custom = _homeCoverOverrides[key];
        return JumpBackPlaylist(
          key: key,
          title: (m['title'] as String?) ?? 'Mixed playlist',
          songCount: tracks.length,
          coverUrl: (custom != null && custom.isNotEmpty)
              ? custom
              : tracks
                    .map((t) => (t['thumbnailUrl'] as String?) ?? '')
                    .firstWhere((u) => u.isNotEmpty, orElse: () => ''),
        );
      }
      return null;
    }
    for (final p in _myPlaylists) {
      if (p['playlistId'] != key) continue;
      return JumpBackPlaylist(
        key: key,
        title: (p['title'] as String?) ?? 'Playlist',
        songCount: (p['itemCount'] as num?)?.toInt() ?? 0,
        coverUrl:
            (p['customCoverUrl'] as String?) ??
            (p['thumbnailUrl'] as String?) ??
            '',
      );
    }
    return null;
  }

  void _openJumpBackPlaylist(
    JumpBackPlaylist playlist, {
    bool autoplay = false,
  }) {
    if (playlist.key.startsWith('mixed-')) {
      _onSidebarTabSelected(
        'mixed_playlist',
        extra: {
          'playlistId': playlist.key.substring(6),
          if (autoplay) 'autoplay': true,
        },
      );
      return;
    }
    _onSidebarTabSelected(
      'playlist_inspect',
      extra: {
        'playlistId': playlist.key,
        'playlistTitle': playlist.title,
        if (autoplay) 'autoplay': true,
      },
    );
  }

  Widget _buildJumpBackCard() {
    final key = context.select<PlaybackModel, String?>(
      (p) => p.lastPlaylistKey,
    );
    final playlist = _jumpBackPlaylistFor(key);
    if (playlist == null) return const SizedBox.shrink();
    return JumpBackCard(
      playlist: playlist,
      onOpen: () => _openJumpBackPlaylist(playlist),
      onStart: () => _openJumpBackPlaylist(playlist, autoplay: true),
      onPlayPause: _handlePlayPauseToggle,
    );
  }

  Widget _buildJumpBackInRow() {
    context.select<FriendsProvider, bool>((f) => f.hasLoadedOnce);
    return FutureBuilder<List<FriendActivityItem>>(
      future: _friendsFeed,
      builder: (context, snapshot) {
        final hasFriends = (snapshot.data ?? const []).isNotEmpty;
        final jumpBackIn = _buildJumpBackInSection();
        if (!hasFriends) return jumpBackIn;
        final panel = FriendsListeningPanel(
          feed: _friendsFeed,
          onOpenFriend: (uid) =>
              _onSidebarTabSelected('friend_profile', extra: {'uid': uid}),
          onSeeAll: () => _onSidebarTabSelected('friend_activity'),
        );
        return LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 860) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [jumpBackIn, const SizedBox(height: 24), panel],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: jumpBackIn),
                const SizedBox(width: 20),
                SizedBox(width: 340, child: panel),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildHomeDashboard() {
    final colorScheme = Theme.of(context).colorScheme;
    final isEmpty = _recentlyPlayedTracks.isEmpty && _myPlaylists.isEmpty;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        24 + FloatingPlayerInset.of(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _greeting,
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '',
                onPressed: _isLoadingHomeDashboard
                    ? null
                    : () => _loadHomeDashboardData(forceRefresh: true),
                icon: Icon(Icons.refresh_rounded, color: colorScheme.onSurface),
              ),
            ],
          ),
          const SizedBox(height: 22),
          if (_isLoadingHomeDashboard && isEmpty) ...[
            _buildHomeSectionTitle('Your Playlists'),
            const PlaylistCardsSkeleton(count: 8),
            const SizedBox(height: 24),
            _buildHomeSectionTitle('Recently Played'),
            const PlaylistCardsSkeleton(count: 8, height: 210),
          ] else if (_homeDashboardError != null && isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Failed to load your home page: $_homeDashboardError',
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
            )
          else ...[
            HomeStatsStrip(
              stats: _homeWeekStats,
              onTap: _openJamstats,
            ).appear(context),
            _buildJumpBackCard().appear(context, index: 1),
            _buildRecentArtistsSection().appear(context, index: 2),
            if (_recentlyPlayedTracks.isNotEmpty) const SizedBox(height: 24),
            _buildQuickAccessSection().appear(context, index: 3),
            _buildYourPlaylistsSection().appear(context, index: 4),
            const SizedBox(height: 24),
            _buildJumpBackInRow().appear(context, index: 5),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchEngineToggle(SearchEngine searchEngine) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SegmentedButton<SearchEngine>(
          segments: const [
            ButtonSegment(
              value: SearchEngine.youtubeMusic,
              label: Text('YouTube Music'),
              icon: Icon(Icons.music_note_rounded),
            ),
            ButtonSegment(
              value: SearchEngine.youtube,
              label: Text('YouTube'),
              icon: Icon(Icons.smart_display_rounded),
            ),
          ],
          selected: {searchEngine},
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            backgroundColor: colorScheme.onSurface.withValues(alpha: 0.12),
            foregroundColor: colorScheme.onSurfaceVariant,
            selectedBackgroundColor: colorScheme.primary,
            selectedForegroundColor: colorScheme.onPrimary,
          ),
          onSelectionChanged: (selection) =>
              context.read<SettingsProvider>().setSearchEngine(selection.first),
        ),
      ),
    );
  }

  Widget _buildMainContent() {
    final searchEngine = context.watch<SettingsProvider>().searchEngine;

    if (_selectedTab == 'music_search') {
      final query = (_selectedTabExtra?['query'] as String?) ?? '';
      if (query.trim().isEmpty) {
        return _buildHomeDashboard();
      }

      final resultsPage = searchEngine == SearchEngine.youtube
          ? YoutubeSearchResultsPage(
              query: query,
              onBack: () => _onSidebarTabSelected('home'),
              onPlaySong:
                  ({
                    required String videoId,
                    required String title,
                    required String artist,
                    String thumbnailUrl = '',
                    String artistId = '',
                  }) async {
                    await _playYouTubeSelection(
                      videoId: videoId,
                      title: title,
                      artist: artist,
                      thumbnailUrl: thumbnailUrl,
                      artistId: artistId,
                      detachFromQueue: true,
                    );
                  },
              onOpenArtist: (artistId, artistName) {
                _onSidebarTabSelected(
                  'artist_details',
                  extra: {
                    'artistId': artistId,
                    'artistName': artistName,
                    'backTab': 'music_search',
                    'backExtra': {'query': query},
                  },
                );
              },
            )
          : MusicSearchResultsPage(
              query: query,
              ytmusicFuture: _ensureYtMusic(),
              onBack: () => _onSidebarTabSelected('home'),
              onPlaySong:
                  ({
                    required String videoId,
                    required String title,
                    required String artist,
                    String thumbnailUrl = '',
                    String artistId = '',
                  }) async {
                    await _playYouTubeSelection(
                      videoId: videoId,
                      title: title,
                      artist: artist,
                      thumbnailUrl: thumbnailUrl,
                      artistId: artistId,
                      detachFromQueue: true,
                    );
                  },
              onOpenArtist: (artistId, artistName) {
                _onSidebarTabSelected(
                  'artist_details',
                  extra: {
                    'artistId': artistId,
                    'artistName': artistName,
                    'backTab': 'music_search',
                    'backExtra': {'query': query},
                  },
                );
              },
              onOpenAlbum: (albumId, albumTitle, artistId, artistName) {
                _onSidebarTabSelected(
                  'album_details',
                  extra: {
                    'albumId': albumId,
                    'albumTitle': albumTitle,
                    'artistId': artistId,
                    'artistName': artistName,
                    'backTab': 'music_search',
                    'backExtra': {'query': query},
                  },
                );
              },
            );

      return Column(
        children: [
          _buildSearchEngineToggle(searchEngine),
          Expanded(child: resultsPage),
        ],
      );
    }

    if (_selectedTab == 'artist_details') {
      final artistId = (_selectedTabExtra?['artistId'] as String?) ?? '';
      final artistName =
          (_selectedTabExtra?['artistName'] as String?) ?? 'Artist';
      final backTab = (_selectedTabExtra?['backTab'] as String?) ?? 'home';
      final backExtra =
          _selectedTabExtra?['backExtra'] as Map<String, dynamic>?;

      if (artistId.isEmpty) {
        return _buildHomeDashboard();
      }

      if (searchEngine == SearchEngine.youtube) {
        return ArtworkScope(
          child: YoutubeChannelDetailsPage(
            channelId: artistId,
            channelName: artistName,
            onBack: () => _onSidebarTabSelected(backTab, extra: backExtra),
            onPlaySong:
                ({
                  required String videoId,
                  required String title,
                  required String artist,
                  String thumbnailUrl = '',
                  String artistId = '',
                }) async {
                  await _playYouTubeSelection(
                    videoId: videoId,
                    title: title,
                    artist: artist,
                    thumbnailUrl: thumbnailUrl,
                    artistId: artistId,
                    detachFromQueue: true,
                  );
                },
          ),
        );
      }

      return ArtworkScope(
        child: ArtistDetailsPage(
          artistId: artistId,
          artistName: artistName,
          ytmusicFuture: _ensureYtMusic(),
          onBack: () => _onSidebarTabSelected(backTab, extra: backExtra),
          onPlaySong:
              ({
                required String videoId,
                required String title,
                required String artist,
                String thumbnailUrl = '',
                String artistId = '',
              }) async {
                await _playYouTubeSelection(
                  videoId: videoId,
                  title: title,
                  artist: artist,
                  thumbnailUrl: thumbnailUrl,
                  artistId: artistId,
                  detachFromQueue: true,
                );
              },
          onOpenAlbum: (albumId, albumTitle, nextArtistId, nextArtistName) {
            _onSidebarTabSelected(
              'album_details',
              extra: {
                'albumId': albumId,
                'albumTitle': albumTitle,
                'artistId': nextArtistId,
                'artistName': nextArtistName,
                'backTab': 'artist_details',
                'backExtra': {
                  'artistId': artistId,
                  'artistName': artistName,
                  'backTab': backTab,
                  'backExtra': backExtra,
                },
              },
            );
          },
          onOpenArtist: (nextArtistId, nextArtistName) {
            _onSidebarTabSelected(
              'artist_details',
              extra: {
                'artistId': nextArtistId,
                'artistName': nextArtistName,
                'backTab': 'artist_details',
                'backExtra': {
                  'artistId': artistId,
                  'artistName': artistName,
                  'backTab': backTab,
                  'backExtra': backExtra,
                },
              },
            );
          },
        ),
      );
    }

    if (_selectedTab == 'album_details') {
      final albumId = (_selectedTabExtra?['albumId'] as String?) ?? '';
      final albumTitle =
          (_selectedTabExtra?['albumTitle'] as String?) ?? 'Album';
      final artistId = (_selectedTabExtra?['artistId'] as String?) ?? '';
      final artistName =
          (_selectedTabExtra?['artistName'] as String?) ?? 'Artist';
      final backTab = (_selectedTabExtra?['backTab'] as String?) ?? 'home';
      final backExtra =
          _selectedTabExtra?['backExtra'] as Map<String, dynamic>?;

      if (albumId.isEmpty) {
        return _buildHomeDashboard();
      }

      return ArtworkScope(
        child: AlbumDetailsPage(
          albumId: albumId,
          albumTitle: albumTitle,
          artistId: artistId,
          artistName: artistName,
          ytmusicFuture: _ensureYtMusic(),
          onBack: () {
            if (backTab == 'artist_details') {
              _onSidebarTabSelected('artist_details', extra: backExtra);
              return;
            }
            if (backTab == 'music_search') {
              _onSidebarTabSelected('music_search', extra: backExtra);
              return;
            }
            if (backTab == 'album_details' && backExtra != null) {
              _onSidebarTabSelected('album_details', extra: backExtra);
              return;
            }
            _onSidebarTabSelected('home');
          },
          onPlaySong:
              ({
                required String videoId,
                required String title,
                required String artist,
                String thumbnailUrl = '',
                String artistId = '',
              }) async {
                unawaited(
                  _playYouTubeSelection(
                    videoId: videoId,
                    title: title,
                    artist: artist,
                    thumbnailUrl: thumbnailUrl,
                    artistId: artistId,
                    detachFromQueue: true,
                  ),
                );
              },
          onOpenArtist: (nextArtistId, nextArtistName) {
            _onSidebarTabSelected(
              'artist_details',
              extra: {
                'artistId': nextArtistId,
                'artistName': nextArtistName,
                'backTab': 'album_details',
                'backExtra': {
                  'albumId': albumId,
                  'albumTitle': albumTitle,
                  'artistId': artistId,
                  'artistName': artistName,
                  'backTab': backTab,
                  'backExtra': backExtra,
                },
              },
            );
          },
          onOpenAlbum:
              (nextAlbumId, nextAlbumTitle, nextArtistId, nextArtistName) {
                _onSidebarTabSelected(
                  'album_details',
                  extra: {
                    'albumId': nextAlbumId,
                    'albumTitle': nextAlbumTitle,
                    'artistId': nextArtistId,
                    'artistName': nextArtistName,
                    'backTab': 'album_details',
                    'backExtra': {
                      'albumId': albumId,
                      'albumTitle': albumTitle,
                      'artistId': artistId,
                      'artistName': artistName,
                      'backTab': backTab,
                      'backExtra': backExtra,
                    },
                  },
                );
              },
        ),
      );
    }

    if (_selectedTab == 'playlists') {
      return PlaylistsPage(onTabSelected: _onSidebarTabSelected);
    }

    if (_selectedTab == 'liked') {
      return LikedPage(
        onOpenArtist: (artistId, artistName) {
          _onSidebarTabSelected(
            'artist_details',
            extra: {
              'artistId': artistId,
              'artistName': artistName,
              'backTab': 'liked',
            },
          );
        },
      );
    }

    if (_selectedTab == 'discover') {
      return DiscoverPage(
        onPlaySongs: _playSongList,
        onOpenPlaylist: _openMixedPlaylist,
      );
    }

    if (_selectedTab == 'google_drive') {
      return const GoogleDrivePage();
    }

    if (_selectedTab == 'converter') {
      return ConverterPage(
        onBack: () => _onSidebarTabSelected('playlists'),
        onOpenPlaylist: _openMixedPlaylist,
      );
    }

    if (_selectedTab == 'settings') {
      return SettingsPage(
        onAccountDeleted: () =>
            _performLogout(message: 'Your account was deleted.'),
      );
    }

    if (_selectedTab == 'profile') {
      return ProfilePage(onTabSelected: _onSidebarTabSelected);
    }

    if (_selectedTab == 'friends') {
      return FriendsPage(onTabSelected: _onSidebarTabSelected);
    }

    if (_selectedTab == 'friend_profile') {
      final uid = (_selectedTabExtra?['uid'] as String?) ?? '';
      return FriendProfilePage(uid: uid, onTabSelected: _onSidebarTabSelected);
    }

    if (_selectedTab == 'mixed_playlist') {
      final playlistId = (_selectedTabExtra?['playlistId'] as String?) ?? '';
      final autoplay = _selectedTabExtra?.remove('autoplay') == true;
      return MixedPlaylistPage(
        key: ValueKey('mixed-$playlistId'),
        playlistId: playlistId,
        autoplay: autoplay,
        onBack: () => _onSidebarTabSelected('playlists'),
      );
    }

    if (_selectedTab == 'friend_activity') {
      return FriendActivityPage(onTabSelected: _onSidebarTabSelected);
    }

    if (_selectedTab == 'search_profiles') {
      return SearchProfilesPage(onTabSelected: _onSidebarTabSelected);
    }

    if (_selectedTab == 'playlist_inspect') {
      return PlaylistInspectPage(
        extra: _selectedTabExtra,
        onBack: () => _onSidebarTabSelected('playlists'),
        onOpenArtist: (artistId, artistName) {
          _onSidebarTabSelected(
            'artist_details',
            extra: {
              'artistId': artistId,
              'artistName': artistName,
              'backTab': 'playlist_inspect',
              'backExtra': _selectedTabExtra,
            },
          );
        },
      );
    }

    return _buildHomeDashboard();
  }

  @override
  void dispose() {
    _taskbarRetryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(PresenceService.goOffline());
    _deepLinkSubscription?.cancel();
    _playlistCoverSubscription?.cancel();
    _homeMixedSubscription?.cancel();
    _playback.removeListener(_handlePlaybackChanged);
    if (Platform.isWindows) {
      _playback.removeListener(_updateTaskbarThumbnailToolbar);
      unawaited(WindowsTaskbar.resetThumbnailToolbar().catchError((_) {}));
      _playback.removeListener(_updateMediaControls);
      _mediaControls?.dispose();
    }
    _settings.removeListener(_handleSettingsChanged);
    _pins.removeListener(_handlePinsChanged);
    _youtubeExplode.close();
    _ytmusic?.close();
    _searchController.dispose();
    HardwareKeyboard.instance.removeHandler(_handleHomeKeyEvent);
    _searchFocusNode.dispose();
    _friends.stop();
    super.dispose();
  }

  void _handleSettingsChanged() {
    _playback.setDiscordRichPresenceEnabled(
      _settings.discordRichPresenceEnabled,
    );
  }

  Future<void> _checkCurrentUser() async {
    final user = _auth.currentUser;
    if (user != null && mounted) {
      setState(() {
        userDisplayName = user.displayName ?? user.email;
        _avatarLoadFailed = false;
      });
    }
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          "You'll need to sign in again to sync your playlists and library.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _performLogout();
  }

  Future<void> _performLogout({
    String message = 'Logged out successfully.',
  }) async {
    _friends.stop();
    unawaited(PresenceService.goOffline());
    try {
      await _playback.switchToLocalEngine().timeout(const Duration(seconds: 5));
      await player.stop().timeout(const Duration(seconds: 5));
    } catch (_) {}
    _playback.setIsPlaying(false);
    _playback.setProgress(Duration.zero);
    _playback.setDuration(Duration.zero);
    _playback.setCurrentSongPath(null);
    _playback.clearPlaylistQueue();
    _playback.forgetLastPlaylist();

    try {
      await GoogleAuthService.signOut().timeout(const Duration(seconds: 5));
    } catch (_) {}
    try {
      await GoogleDriveAuthService.signOut().timeout(
        const Duration(seconds: 5),
      );
    } catch (_) {}
    try {
      await DriveFolderService.clearFolderId().timeout(
        const Duration(seconds: 5),
      );
    } catch (_) {}

    try {
      await _auth.signOut();
      PlaylistsPage.resetCache();
      if (!mounted) return;
      try {
        AppFlushbar.success(context, message);
      } catch (_) {}
    } catch (error) {
      if (!mounted) return;
      try {
        AppFlushbar.error(context, 'Failed to log out: $error');
      } catch (_) {}
    }
  }

  void _toggleNowPlayingPanel(NowPlayingTab tab) {
    setState(() {
      _nowPlayingTab = _nowPlayingTab == tab ? null : tab;
    });
  }

  Widget _buildNowPlayingPanel() {
    final tab = _nowPlayingTab;
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => SlideTransition(
        position: Tween(
          begin: const Offset(1.1, 0),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
      child: tab == null
          ? const SizedBox.shrink()
          : NowPlayingPanel(
              key: const ValueKey('now-playing-panel'),
              tab: tab,
              onTabChanged: (next) => setState(() => _nowPlayingTab = next),
              onClose: () => setState(() => _nowPlayingTab = null),
            ),
    );
  }

  static const double _contentPlayerInset =
      kFloatingPlayerHeight + kFloatingPlayerMargin + 8;
  static const double _minWidthBesidePanel = 1240;

  Widget _buildFloatingPlayer() {
    return Consumer<PlaybackModel>(
      builder: (context, playback, child) {
        final remote = playback.isRemoteControlling
            ? playback.remoteSession
            : null;
        final remoteTrack = remote?.currentTrack;
        final artistId = remote != null
            ? (remoteTrack?['artistId'] as String?)
            : playback.currentArtistId;

        final songPath = playback.currentSongPath ?? '';
        final currentVideoId = remote != null
            ? (remoteTrack?['videoId'] as String?)
            : (songPath.startsWith('yt:') ? songPath.substring(3) : null);

        final artworkColors = context.select<SettingsProvider, bool>(
          (s) => s.artworkColors,
        );
        final coverUrl = artworkColors && (currentVideoId ?? '').isNotEmpty
            ? 'https://i.ytimg.com/vi/$currentVideoId/mqdefault.jpg'
            : null;

        return ArtworkTheme(
          imageUrl: coverUrl,
          child: PlaybackInterface(
            tinted: coverUrl != null,
            videoId: currentVideoId,
            artist: remote != null
                ? (remoteTrack?['artistName'] as String? ?? '')
                : playback.artistName,
            songName: remote != null
                ? (remoteTrack?['songName'] as String? ?? '')
                : playback.songName,
            progress: remote?.position ?? playback.progress,
            isPlaying: remote?.isPlaying ?? playback.isPlaying,
            isMuted: playback.isMuted,
            currentSliderValue: remote != null
                ? (remote.volume * 100).clamp(0, 100).toDouble()
                : playback.currentSliderValue,
            onSeek: (duration) => playback.seekTo(duration),
            onPlayPauseToggle: _handlePlayPauseToggle,
            isShuffled: remote?.shuffle ?? playback.isShuffled,
            repeatMode: remote != null
                ? PlayerRepeatMode.values.firstWhere(
                    (mode) => mode.name == remote.repeatMode,
                    orElse: () => PlayerRepeatMode.off,
                  )
                : playback.repeatMode,
            onPrevious: playback.playPrevious,
            onForward: playback.playNext,
            onVolumeChange: (value) => playback.applyVolume(value),
            duration: remote != null
                ? Duration(
                    seconds: remoteTrack?['durationSeconds'] as int? ?? 0,
                  )
                : playback.duration,
            onShuffle: playback.toggleShuffle,
            onUnshuffle: playback.toggleShuffle,
            onCycleRepeat: playback.cycleRepeatMode,
            queue: remote != null ? remote.queue : playback.queue,
            onQueuePressed: () => _toggleNowPlayingPanel(NowPlayingTab.queue),
            isQueueOpen: _nowPlayingTab == NowPlayingTab.queue,
            isLyricsOpen: _nowPlayingTab == NowPlayingTab.lyrics,
            onLyricsPressed:
                (remote != null ||
                    (playback.currentYouTubeVideoId ?? '').isEmpty)
                ? null
                : () => _toggleNowPlayingPanel(NowPlayingTab.lyrics),
            onArtistTap: (artistId == null || artistId.isEmpty)
                ? null
                : () => _onSidebarTabSelected(
                    'artist_details',
                    extra: {
                      'artistId': artistId,
                      'artistName': remote != null
                          ? (remoteTrack?['artistName'] as String? ?? '')
                          : playback.artistName,
                      'backTab': _selectedTab,
                      'backExtra': _selectedTabExtra,
                    },
                  ),
            onSleepTimerPressed: remote != null
                ? null
                : () => showSleepTimerDialog(context),
            onSharePressed:
                (remote != null ||
                    (playback.currentYouTubeVideoId ?? '').isEmpty)
                ? null
                : () => ShareLinkService.shareSong(
                    context,
                    playback.currentYouTubeVideoId!,
                  ),
            onSharePlaylistPressed:
                (remote != null ||
                    playback.sourcePlaylistId == null ||
                    playback.isSourcePlaylistPrivate)
                ? null
                : () => ShareLinkService.sharePlaylist(
                    context,
                    playback.sourcePlaylistId!,
                  ),
            hasSleepTimer: playback.hasSleepTimer,
            sleepTimerEndsAt: playback.sleepTimerEndsAt,
            remoteDeviceName: remote?.deviceName,
            playbackModesEnabled: remote == null,
            repeatCountTotal: remote == null ? playback.repeatCountTotal : null,
            repeatCountCurrent: playback.repeatCountCurrent,
            onRepeatCount: playback.repeatCurrentTrack,
            onCancelRepeatCount: playback.cancelRepeatCount,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: Focus(
        autofocus: true,
        child: Row(
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: Sidebar(
                onTabSelected: (tab) => tab == 'jamstats'
                    ? _openJamstats()
                    : _onSidebarTabSelected(tab),
                pinnedPlaylists: watchPinnedPlaylists(
                  context,
                  youtubePlaylists: _myPlaylists,
                  mixedPlaylists: _homeMixedPlaylists,
                  coverOverrides: _homeCoverOverrides,
                  onOpenYoutube: _openYoutubePlaylist,
                  onOpenMixed: _openMixedPlaylist,
                ),
                videoCover: Consumer<DownloadsProvider>(
                  builder: (context, downloads, child) {
                    final isDownloaded = downloads.isDownloaded(
                      _playback.currentYouTubeVideoId ?? '',
                    );
                    final isLiked = context.watch<LikedSongsProvider>().isLiked(
                      _playback.currentYouTubeVideoId ?? '',
                    );
                    final hideVideo = context
                        .watch<PlaybackModel>()
                        .isSidebarVideoHidden;
                    return ContextMenuRegion<String>(
                      contextMenu: ContextMenu(
                        borderRadius: BorderRadius.circular(12),
                        entries: [
                          MenuItem<String>(
                            value: 'toggle_like',
                            icon: Icon(
                              isLiked
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                            ),
                            label: Text(
                              isLiked
                                  ? 'Remove from Liked Songs'
                                  : 'Add to Liked Songs',
                            ),
                          ),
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
                        ],
                      ),
                      onItemSelected: (value) {
                        if (value != null) {
                          _handleVideoPreviewMenuSelection(value);
                        }
                      },
                      child: hideVideo
                          ? _VideoPreviewFallbackThumb(
                              videoId: _playback.currentYouTubeVideoId ?? '',
                            )
                          : child,
                    );
                  },
                  child: Video(
                    controller: _sidebarVideoController,
                    controls: NoVideoControls,
                  ),
                ),
                onOpenFullscreenVideo: _openFullscreenVideo,
              ),
            ),
            Padding(padding: EdgeInsets.all(10)),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: FloatingPlayerInset(
                      inset: _contentPlayerInset,
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: EdgeInsets.all(10),
                                  child: Row(
                                    children: [
                                      IconButton(
                                        onPressed: () {
                                          setState(() {
                                            _selectedTab = 'home';
                                          });
                                        },
                                        icon: Icon(
                                          Icons.home_rounded,
                                          color: colorScheme.onSurface,
                                        ),
                                      ),
                                      SizedBox(width: 10),
                                      Expanded(
                                        child: SizedBox(
                                          height: 45,
                                          child: TextField(
                                            controller: _searchController,
                                            focusNode: _searchFocusNode,
                                            textInputAction:
                                                TextInputAction.search,
                                            onSubmitted: (_) => _submitSearch(),
                                            decoration: InputDecoration(
                                              hintText:
                                                  'Search songs, artists or albums',
                                              hintStyle: TextStyle(
                                                color: colorScheme.onSurface
                                                    .withValues(alpha: 0.78),
                                                fontSize: 15,
                                              ),
                                              filled: true,
                                              fillColor: colorScheme.onSurface
                                                  .withValues(alpha: 0.08),
                                              contentPadding:
                                                  EdgeInsets.symmetric(
                                                    horizontal: 18,
                                                    vertical: 14,
                                                  ),
                                              border: OutlineInputBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                                borderSide: BorderSide(
                                                  color: colorScheme.onSurface,
                                                  width: 1.0,
                                                ),
                                              ),
                                              enabledBorder: OutlineInputBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                                borderSide: BorderSide(
                                                  color: colorScheme
                                                      .onSurfaceVariant,
                                                  width: 1.0,
                                                ),
                                              ),
                                              suffixIcon: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  ListenableBuilder(
                                                    listenable:
                                                        _searchFocusNode,
                                                    builder: (context, _) =>
                                                        _searchFocusNode
                                                            .hasFocus
                                                        ? const SizedBox.shrink()
                                                        : const _SearchKeyHint(),
                                                  ),
                                                  if (_recentSearches
                                                      .isNotEmpty)
                                                    PopupMenuButton<String>(
                                                      tooltip: '',
                                                      icon: Icon(
                                                        Icons.history_rounded,
                                                        color: colorScheme
                                                            .onSurfaceVariant,
                                                      ),
                                                      onSelected: (value) async {
                                                        if (value ==
                                                            '__clear__') {
                                                          await RecentSearchesPrefs.clear();
                                                          if (mounted) {
                                                            setState(
                                                              () =>
                                                                  _recentSearches =
                                                                      const [],
                                                            );
                                                          }
                                                          return;
                                                        }
                                                        _searchController.text =
                                                            value;
                                                        _searchController
                                                                .selection =
                                                            TextSelection.collapsed(
                                                              offset:
                                                                  value.length,
                                                            );
                                                        _submitSearch();
                                                      },
                                                      itemBuilder: (context) => [
                                                        for (final item
                                                            in _recentSearches)
                                                          AppMenuItem<String>(
                                                            value: item,
                                                            child: Row(
                                                              children: [
                                                                const Icon(
                                                                  Icons
                                                                      .history_rounded,
                                                                  size: 18,
                                                                ),
                                                                const SizedBox(
                                                                  width: 10,
                                                                ),
                                                                Flexible(
                                                                  child: Text(
                                                                    item,
                                                                    overflow:
                                                                        TextOverflow
                                                                            .ellipsis,
                                                                  ),
                                                                ),
                                                              ],
                                                            ),
                                                          ),
                                                        const PopupMenuDivider(),
                                                        const AppMenuItem<
                                                          String
                                                        >(
                                                          value: '__clear__',
                                                          child: Text(
                                                            'Clear history',
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  IconButton(
                                                    icon: Icon(
                                                      Icons.search_rounded,
                                                      color:
                                                          colorScheme.onSurface,
                                                    ),
                                                    onPressed: _submitSearch,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      SizedBox(width: 10),
                                      IconButton(
                                        onPressed: () {
                                          setState(() {
                                            _selectedTab = 'settings';
                                          });
                                        },
                                        icon: Icon(
                                          Icons.settings_rounded,
                                          color: colorScheme.onSurface,
                                        ),
                                      ),
                                      SizedBox(width: 10),
                                      Consumer<FriendsProvider>(
                                        builder: (context, friendsProvider, _) {
                                          final icon = Icon(
                                            Icons.people_alt_rounded,
                                            color: colorScheme.onSurface,
                                          );
                                          return IconButton(
                                            onPressed: () => setState(() {
                                              _selectedTab = 'friends';
                                            }),
                                            icon:
                                                friendsProvider
                                                    .received
                                                    .isNotEmpty
                                                ? Badge(child: icon)
                                                : icon,
                                          );
                                        },
                                      ),
                                      SizedBox(width: 10),
                                      IconButton(
                                        onPressed: () => setState(() {
                                          _selectedTab = 'profile';
                                        }),
                                        icon: Builder(
                                          builder: (context) {
                                            final photoUrl =
                                                _auth.currentUser?.photoURL;
                                            final showPhoto =
                                                photoUrl != null &&
                                                photoUrl.isNotEmpty &&
                                                !_avatarLoadFailed;
                                            return CircleAvatar(
                                              radius: 20,
                                              backgroundImage: showPhoto
                                                  ? CachedImage.provider(
                                                      photoUrl,
                                                    )
                                                  : null,
                                              onBackgroundImageError: showPhoto
                                                  ? (error, stackTrace) {
                                                      if (!mounted) return;
                                                      setState(
                                                        () =>
                                                            _avatarLoadFailed =
                                                                true,
                                                      );
                                                    }
                                                  : null,
                                              child: showPhoto
                                                  ? null
                                                  : Icon(
                                                      Icons.person_rounded,
                                                      color:
                                                          colorScheme.onSurface,
                                                    ),
                                            );
                                          },
                                        ),
                                      ),
                                      SizedBox(width: 10),
                                      IconButton(
                                        onPressed: _logout,
                                        icon: Icon(
                                          Icons.logout_rounded,
                                          color: colorScheme.onSurface,
                                        ),
                                      ),
                                      SizedBox(width: 10),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const RemoteSessionBanner(),
                          const ListenAlongBanner(),
                          Expanded(
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  right:
                                      _nowPlayingTab != null &&
                                          MediaQuery.sizeOf(context).width >=
                                              _minWidthBesidePanel
                                      ? kNowPlayingPanelWidth + 10
                                      : 0,
                                  child: Padding(
                                    padding: EdgeInsets.all(10),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color:
                                            colorScheme.surfaceContainerLowest,
                                        borderRadius: BorderRadius.all(
                                          Radius.circular(10),
                                        ),
                                      ),
                                      child: _buildMainContent(),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 10,
                                  right: 10,
                                  bottom: _contentPlayerInset + 4,
                                  width: kNowPlayingPanelWidth,
                                  child: _buildNowPlayingPanel(),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 24,
                    right: 24,
                    bottom: kFloatingPlayerMargin,
                    child: _buildFloatingPlayer(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoPreviewFallbackThumb extends StatelessWidget {
  const _VideoPreviewFallbackThumb({required this.videoId});

  final String videoId;

  @override
  Widget build(BuildContext context) {
    if (videoId.isEmpty) {
      return const ColoredBox(color: Colors.black);
    }
    return ColoredBox(
      color: Colors.black,
      child: CachedImage.network(
        'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) =>
            const ColoredBox(color: Colors.black),
      ),
    );
  }
}

class _SearchKeyHint extends StatelessWidget {
  const _SearchKeyHint();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(right: 4),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border(
          top: BorderSide(
            color: colors.onSurfaceVariant.withValues(alpha: 0.5),
          ),
          left: BorderSide(
            color: colors.onSurfaceVariant.withValues(alpha: 0.5),
          ),
          right: BorderSide(
            color: colors.onSurfaceVariant.withValues(alpha: 0.5),
          ),
          bottom: BorderSide(
            color: colors.onSurfaceVariant.withValues(alpha: 0.5),
            width: 2.5,
          ),
        ),
      ),
      child: Text(
        'Ctrl F',
        style: TextStyle(color: colors.onSurfaceVariant, fontSize: 11.5),
      ),
    );
  }
}
