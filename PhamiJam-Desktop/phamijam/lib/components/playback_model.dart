import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'package:dart_discord_presence/dart_discord_presence.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:phamijam/components/audio_player.dart';
import 'package:phamijam/components/crossfade_controller.dart';
import 'package:phamijam/models/edited_song_trim.dart';
import 'package:phamijam/services/drive_audio_cache.dart';
import 'package:phamijam/services/drive_duration_cache_service.dart';
import 'package:phamijam/services/google_drive_service.dart'
    show GoogleDriveService, driveTrackIdPrefix;
import 'package:phamijam/services/listen_along_service.dart';
import 'package:phamijam/services/listening_history_service.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/playback_session_sync_service.dart';
import 'package:phamijam/services/playback_state_service.dart';
import 'package:phamijam/services/autoplay_service.dart';
import 'package:phamijam/services/share_link_service.dart';
import 'package:phamijam/services/skip_tracking_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ytmusicapi_dart/ytmusicapi_dart.dart';
import 'package:phamijam/services/unavailable_songs_service.dart';
import 'package:phamijam/services/artist_name.dart';

enum PlaybackEngine { local, youtube }

enum PlayerRepeatMode { off, all, one }

class PlaybackModel extends ChangeNotifier {
  static const int _queueAheadCount = 4;
  static const int _queueDisplayAheadCount = 20;
  static const Duration _discordPresenceDebounce = Duration(milliseconds: 50);
  static const String _prefsSongNameKey = 'phamijam.last_song_name';
  static const String _prefsArtistNameKey = 'phamijam.last_artist_name';
  static const String _prefsArtistIdKey = 'phamijam.last_artist_id';
  static const String _prefsSongPathKey = 'phamijam.last_song_path';
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<AppPlayerState>? _playerStateSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  StreamSubscription<bool>? _completedSubscription;
  Timer? _discordPresenceTimer;
  bool _isBoundToPlayer = false;
  bool _completionHandledForCurrentTrack = false;

  String? _crossfadeAttemptKey;
  final Set<String> _unplayableVideoIds = {};
  bool _lastLoadFailed = false;
  int _consecutiveLoadFailures = 0;

  static bool _looksUnplayable(Object error) {
    final text = error.toString();
    return text.contains('VideoUnplayableException') ||
        text.contains('VideoUnavailableException') ||
        text.contains('is unplayable') ||
        text.contains('is unavailable');
  }

  String? playbackNotice;
  bool playbackNoticeIsError = false;

  void _postNotice(String message, {bool isError = false}) {
    playbackNotice = message;
    playbackNoticeIsError = isError;
    notifyListeners();
  }

  void consumePlaybackNotice() {
    playbackNotice = null;
    playbackNoticeIsError = false;
  }

  String _titleAtOrderIndex(int orderIndex) {
    if (orderIndex < 0 || orderIndex >= _playOrder.length) return 'This song';
    final sourceIndex = _playOrder[orderIndex];
    if (sourceIndex < 0 || sourceIndex >= _playlistItems.length) {
      return 'This song';
    }
    final item = _playlistItems[sourceIndex];
    if (item is! Map) return 'This song';
    final title = (item['songName'] ?? item['title'] ?? '').toString();
    return title.isEmpty ? 'This song' : title;
  }

  bool _isKnownUnplayable(int orderIndex) {
    if (orderIndex < 0 || orderIndex >= _playOrder.length) return false;
    final sourceIndex = _playOrder[orderIndex];
    if (sourceIndex < 0 || sourceIndex >= _playlistItems.length) return false;
    final item = _playlistItems[sourceIndex];
    if (item is! Map) return false;
    final videoId = (item['videoId'] as String?) ?? '';
    return videoId.isNotEmpty &&
        (_unplayableVideoIds.contains(videoId) ||
            UnavailableSongs.instance.contains(videoId));
  }

  bool _isSwitchingTrack = false;
  bool _wasPlaying = false;
  PlaybackEngine _engine = PlaybackEngine.local;
  DiscordRPC? _discordRpc;
  bool _discordRpcReady = false;
  bool _discordRichPresenceEnabled = false;
  String? _lastDiscordPresenceSignature;
  Future<void>? _discordReconnectFuture;

  Future<void> Function(
    String videoId, {
    AppAudioPlayer? target,
    Duration? startAt,
    bool autoPlay,
    bool silent,
  })?
  _youtubeLoadVideoById;
  Future<void> Function(String videoId)? _youtubePrefetchVideoById;
  final CrossfadeController _crossfade = CrossfadeController();
  bool Function()? _crossfadeEnabledLookup;
  Duration Function()? _crossfadeDurationLookup;
  Future<void> Function()? _youtubePlay;
  Future<void> Function()? _youtubePause;
  Future<void> Function(Duration position)? _youtubeSeek;
  Future<void> Function(double sliderValue)? _youtubeSetVolume;
  Future<void> _engineTransition = Future<void>.value();
  Future<void> Function(int sourceIndex)? _onPlaySourceIndexRequested;
  Future<void> Function(dynamic item)? _onPrefetchQueueItem;
  EditedSongTrim? Function(String videoId, [String? playlistId])? _trimLookup;
  Duration? _trimStart;
  Duration? _trimEnd;

  String _artistName = 'Unknown Artist';
  String get artistName => _artistName;
  set artistName(String value) => _artistName = cleanArtistName(value);
  String? currentArtistId;
  String songName = 'Unknown Song';
  String? currentSongPath;
  Uint8List? coverImageBytes;
  String? currentYouTubeVideoId;
  Duration progress = Duration.zero;
  Duration? duration;
  bool isPlaying = false;
  bool isMuted = false;
  bool isShuffled = false;
  PlayerRepeatMode repeatMode = PlayerRepeatMode.off;
  int? _repeatCountTotal;
  int _repeatCountPlayed = 0;
  String? _repeatCountSongPath;
  PlayerRepeatMode _repeatModeAfterCount = PlayerRepeatMode.off;
  int? get repeatCountTotal =>
      currentSongPath != null && currentSongPath == _repeatCountSongPath
      ? _repeatCountTotal
      : null;
  int get repeatCountCurrent => _repeatCountPlayed + 1;

  void repeatCurrentTrack(int times) {
    final path = currentSongPath;
    if (_isRemoteControlling || path == null || path.isEmpty || times < 2) {
      return;
    }
    _exitListenAlongIfActive();
    if (_repeatCountTotal == null) {
      _repeatModeAfterCount = repeatMode == PlayerRepeatMode.one
          ? PlayerRepeatMode.off
          : repeatMode;
    }
    _repeatCountTotal = times;
    _repeatCountPlayed = 0;
    _repeatCountSongPath = path;
    repeatMode = PlayerRepeatMode.one;
    _crossfade.cancel();
    Log.i(
      'player',
      'repeat current song $times times, then ${_repeatModeAfterCount.name}',
    );
    notifyListeners();
    _persistQueueState();
  }

  void cancelRepeatCount() {
    if (_repeatCountTotal == null) return;
    _endRepeatCount('cancelled');
    notifyListeners();
    _persistQueueState();
  }

  void _endRepeatCount(String reason) {
    if (_repeatCountTotal == null) return;
    Log.i('player', 'counted repeat ended ($reason)');
    _repeatCountTotal = null;
    _repeatCountPlayed = 0;
    _repeatCountSongPath = null;
    if (repeatMode == PlayerRepeatMode.one) repeatMode = _repeatModeAfterCount;
  }

  double currentSliderValue = 20.0;
  bool isSeeking = false;
  Duration seekPreview = Duration.zero;
  List<dynamic> queue = [];
  bool needsResumeLoad = false;
  bool _sidebarVideoHidden = false;
  bool get isSidebarVideoHidden => _sidebarVideoHidden;

  void hideSidebarVideo() {
    if (_sidebarVideoHidden) return;
    _sidebarVideoHidden = true;
    notifyListeners();
  }

  void showSidebarVideo() {
    if (!_sidebarVideoHidden) return;
    _sidebarVideoHidden = false;
    notifyListeners();
  }

  List<dynamic> _playlistItems = [];
  List<int> _playOrder = [];
  int _currentOrderIndex = -1;
  String? _sourcePlaylistId;
  String? _sourcePlaylistTitle;
  String? _sourcePlaylistPrivacyStatus;
  String? get sourcePlaylistId => _sourcePlaylistId;
  String? _queuePlaylistKey;
  String? _lastPlaylistKey;
  String? get queuePlaylistKey => _queuePlaylistKey;
  String? get lastPlaylistKey => _lastPlaylistKey;

  void rememberQueuePlaylist(String key) {
    _queuePlaylistKey = key;
    if (_lastPlaylistKey != key) {
      _lastPlaylistKey = key;
      unawaited(PlaybackStateService.saveLastPlaylistKey(key));
    }
    notifyListeners();
    _persistQueueState();
  }

  void forgetLastPlaylist() {
    _queuePlaylistKey = null;
    _lastPlaylistKey = null;
    notifyListeners();
  }

  Future<void> _restoreLastPlaylistKey() async {
    final key = await PlaybackStateService.loadLastPlaylistKey();
    if (key == null || _lastPlaylistKey != null) return;
    _lastPlaylistKey = key;
    notifyListeners();
  }

  bool get isSourcePlaylistPrivate => _sourcePlaylistPrivacyStatus == 'private';
  Map<String, dynamic>? suggestedRemovalSong;
  String? suggestedRemovalPlaylistId;
  String? suggestedRemovalPlaylistTitle;
  RemoteSession? _remoteSession;
  bool _isRemoteControlling = false;
  String? _dismissedRemoteKey;
  StreamSubscription<RemoteSession?>? _remoteSessionSub;
  StreamSubscription<List<RemoteCommand>>? _incomingCommandsSub;
  Timer? _sessionHeartbeat;
  Timer? _positionAutosaveTimer;
  Duration? _restoredResumePosition;
  Timer? _sleepTimer;
  DateTime? _sleepTimerEndsAt;
  bool _pauseAtTrackEndScheduled = false;

  String? _listenAlongFriendUid;
  String? _listenAlongFriendName;
  StreamSubscription<FriendNowPlaying?>? _listenAlongSub;
  String? _listenAlongLastAppliedVideoId;
  Timer? _nowPlayingHeartbeat;

  PlaybackModel() {
    unawaited(_restoreVolume());
    unawaited(_restoreLastPlayedState());
    unawaited(_restoreLastPlaylistKey());
    _remoteSessionSub = PlaybackSessionSyncService.watchOtherSession().listen((
      session,
    ) {
      _remoteSession = session;
      if (_isRemoteControlling && session == null) {
        _isRemoteControlling = false;
      }
      notifyListeners();
    });
    _incomingCommandsSub = PlaybackSessionSyncService.watchIncomingCommands()
        .listen(_handleIncomingCommands);
    _sessionHeartbeat = Timer.periodic(const Duration(seconds: 45), (_) {
      if (!_isRemoteControlling && isPlaying) _pushSessionIfHosting();
    });
    _positionAutosaveTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (isPlaying) _persistQueueState();
    });
    _nowPlayingHeartbeat = Timer.periodic(const Duration(seconds: 12), (_) {
      _pushNowPlayingIfActive();
    });
  }

  bool get hasRestorableQueue => needsResumeLoad && _playOrder.isNotEmpty;

  bool get isListeningAlong => _listenAlongFriendUid != null;
  String? get listenAlongFriendUid => _listenAlongFriendUid;
  String? get listenAlongFriendName => _listenAlongFriendName;

  Future<void> startListenAlong(
    String friendUid, {
    required String friendDisplayName,
  }) async {
    if (friendUid.isEmpty) return;
    Log.i('listenalong', 'start listening along with friend');
    _exitRemoteControl();
    _crossfade.cancel();
    await _listenAlongSub?.cancel();
    unawaited(ListenAlongService.clearNowPlaying());

    _listenAlongFriendUid = friendUid;
    _listenAlongFriendName = friendDisplayName;
    _listenAlongLastAppliedVideoId = null;
    notifyListeners();

    _listenAlongSub = ListenAlongService.watchFriendNowPlaying(
      friendUid,
    ).listen(_applyFriendNowPlaying);
  }

  void stopListenAlong() {
    if (_listenAlongFriendUid == null) return;
    Log.i('listenalong', 'stop listening along');
    unawaited(_listenAlongSub?.cancel());
    _listenAlongSub = null;
    _listenAlongFriendUid = null;
    _listenAlongFriendName = null;
    _listenAlongLastAppliedVideoId = null;
    notifyListeners();
  }

  void _exitListenAlongIfActive() {
    if (_listenAlongFriendUid == null) return;
    stopListenAlong();
  }

  void _applyListenAlongQueue(
    List<Map<String, dynamic>> items,
    int startIndex,
  ) {
    if (items.isEmpty || startIndex < 0 || startIndex >= items.length) return;
    _sourcePlaylistId = null;
    _sourcePlaylistTitle = null;
    _sourcePlaylistPrivacyStatus = null;
    _playlistItems = List<dynamic>.from(items);
    _playOrder = List<int>.generate(items.length, (i) => i);
    _currentOrderIndex = startIndex;
    _refreshQueueWindow();
    unawaited(_prefetchAhead());
    notifyListeners();
    _persistQueueState();
  }

  Future<void> _applyFriendNowPlaying(FriendNowPlaying? data) async {
    if (_listenAlongFriendUid == null) return;
    final currentTrack = data?.currentTrack;
    if (currentTrack == null) {
      if (_listenAlongLastAppliedVideoId != null && isPlaying) {
        await _localTogglePlayPause();
      }
      return;
    }
    final videoId = currentTrack['videoId'] as String? ?? '';
    if (videoId.isEmpty) return;

    final estimatedPosition = data!.isPlaying
        ? data.position + DateTime.now().difference(data.updatedAt)
        : data.position;
    final target = estimatedPosition < Duration.zero
        ? Duration.zero
        : estimatedPosition;

    final isNewTrack = videoId != _listenAlongLastAppliedVideoId;
    _applyListenAlongQueue(data.queue, data.queueIndex);

    if (isNewTrack) {
      _listenAlongLastAppliedVideoId = videoId;
      _applyDisplayMetadata(currentTrack);
      setCurrentSongPath('yt:$videoId');
      await playYouTubeVideoById(
        videoId,
        startAt: target,
        overrideTrim: true,
        trimStartOverride: data.trimStart,
        trimEndOverride: data.trimEnd,
      );
      unawaited(_fetchAndApplyYouTubeThumbnail(videoId));
      _forceDiscordPresenceRefreshAfterTrackChange();
    } else {
      final drift = (target - progress).abs();
      if (drift > const Duration(seconds: 3)) {
        if (_engine == PlaybackEngine.youtube) {
          await _youtubeSeek?.call(target);
        } else {
          await player.seek(target);
        }
        setProgress(target);
        _scheduleDiscordPresenceSync();
      }
    }

    if (_listenAlongFriendUid == null) return;
    if (data.isPlaying != isPlaying) {
      await _localTogglePlayPause();
    }
  }

  void _pushNowPlayingIfActive() {
    if (_listenAlongFriendUid != null || _isRemoteControlling) return;
    if (_currentOrderIndex < 0 || _currentOrderIndex >= _playOrder.length) {
      return;
    }
    final unfiltered = <Map<String, dynamic>>[
      for (final sourceIndex in _playOrder)
        if (_playlistItems[sourceIndex] is Map<String, dynamic>)
          _playlistItems[sourceIndex] as Map<String, dynamic>,
    ];
    if (_currentOrderIndex >= unfiltered.length) return;
    final currentItem = unfiltered[_currentOrderIndex];
    final currentVideoId = currentItem['videoId'] as String?;
    if (currentVideoId == null || currentVideoId.isEmpty) return;

    final syncable = <Map<String, dynamic>>[];
    var syncableIndex = -1;
    for (var i = 0; i < unfiltered.length; i++) {
      final videoId = unfiltered[i]['videoId'] as String?;
      if (videoId == null || videoId.isEmpty) continue;
      if (i == _currentOrderIndex) syncableIndex = syncable.length;
      syncable.add(unfiltered[i]);
    }
    if (syncableIndex < 0) return;

    unawaited(
      ListenAlongService.pushNowPlaying(
        queue: syncable,
        queueIndex: syncableIndex,
        position: displayedProgress,
        isPlaying: isPlaying,
        trimStart: _trimStart,
        trimEnd: _trimEnd,
      ),
    );
  }

  RemoteSession? get remoteSession => _remoteSession;
  bool get isRemoteControlling => _isRemoteControlling;
  bool get shouldShowRemoteBanner {
    if (_isRemoteControlling) return false;
    final session = _remoteSession;
    if (session == null || !session.isLive) return false;
    final key = session.currentTrack?['videoId'] as String?;
    return key != null && key != _dismissedRemoteKey;
  }

  void dismissRemoteBanner() {
    _dismissedRemoteKey = _remoteSession?.currentTrack?['videoId'] as String?;
    notifyListeners();
  }

  Future<void> enterRemoteControl() async {
    if (_remoteSession == null) return;
    Log.i('remote', 'now controlling another device');
    _crossfade.cancel();
    if (isPlaying) await _localTogglePlayPause();
    _isRemoteControlling = true;
    notifyListeners();
  }

  void _exitRemoteControl() {
    if (!_isRemoteControlling) return;
    Log.i('remote', 'stopped controlling another device');
    _isRemoteControlling = false;
    notifyListeners();
  }

  Future<void> resumeRemoteSessionLocally() async {
    final session = _remoteSession;
    final track = session?.currentTrack;
    if (session == null || track == null) return;
    Log.i('remote', 'taking over the other device session locally');
    _isRemoteControlling = false;
    isShuffled = session.shuffle;
    repeatMode = PlayerRepeatMode.values.firstWhere(
      (mode) => mode.name == session.repeatMode,
      orElse: () => PlayerRepeatMode.off,
    );
    setPlaylistQueue(session.queue, startIndex: session.queueIndex);
    await playQueueIndex(0);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await seekTo(session.position);
  }

  void _pushSessionIfHosting() {
    if (_isRemoteControlling) return;
    if (_currentOrderIndex < 0 || _currentOrderIndex >= _playOrder.length) {
      return;
    }
    final unfiltered = <Map<String, dynamic>>[
      for (final sourceIndex in _playOrder)
        if (_playlistItems[sourceIndex] is Map<String, dynamic>)
          _playlistItems[sourceIndex] as Map<String, dynamic>,
    ];
    if (_currentOrderIndex >= unfiltered.length) return;
    final currentItem = unfiltered[_currentOrderIndex];
    final currentVideoId = currentItem['videoId'] as String?;
    if (currentVideoId == null || currentVideoId.isEmpty) {
      return;
    }

    final syncable = <Map<String, dynamic>>[];
    var syncableIndex = -1;
    for (var i = 0; i < unfiltered.length; i++) {
      final videoId = unfiltered[i]['videoId'] as String?;
      if (videoId == null || videoId.isEmpty) continue;
      if (i == _currentOrderIndex) syncableIndex = syncable.length;
      syncable.add(unfiltered[i]);
    }
    if (syncableIndex < 0) return;

    PlaybackSessionSyncService.pushSession(
      queue: syncable,
      queueIndex: syncableIndex,
      position: displayedProgress,
      isPlaying: isPlaying,
      volume: effectiveVolumePercent / 100,
      shuffle: isShuffled,
      repeatMode: repeatMode.name,
    );
  }

  Future<void> _applyRemotePlayTrack(Map<String, dynamic> track) async {
    final videoId = track['videoId'] as String? ?? '';
    if (videoId.isEmpty) return;
    final title = (track['songName'] as String?) ?? 'Unknown song';
    final artist = (track['artistName'] as String?) ?? 'Unknown artist';
    final artistId = track['artistId'] as String?;
    setSongName(title);
    setArtist(artist);
    setArtistId(artistId);
    setCurrentSongPath('yt:$videoId');
    setPlaylistQueue([
      {
        'videoId': videoId,
        'title': title,
        'artist': artist,
        'artistId': artistId,
      },
    ], startIndex: 0);
    await playYouTubeVideoById(videoId);
    await applyVolume(currentSliderValue);
    unawaited(_fetchAndApplyYouTubeThumbnail(videoId));
    _pushSessionIfHosting();
    _pushNowPlayingIfActive();
  }

  Future<void> _handleIncomingCommands(List<RemoteCommand> commands) async {
    if (commands.isNotEmpty) _crossfade.cancel();
    for (final command in commands) {
      Log.i(
        'remote',
        'received command ${command.type.name} from other device',
      );
      await PlaybackSessionSyncService.ackCommand(command.id);
      switch (command.type) {
        case RemoteCommandType.play:
          if (!isPlaying) await _localTogglePlayPause();
          break;
        case RemoteCommandType.pause:
          if (isPlaying) await _localTogglePlayPause();
          break;
        case RemoteCommandType.next:
          await _localPlayNext();
          break;
        case RemoteCommandType.previous:
          await _localPlayPrevious();
          break;
        case RemoteCommandType.setVolume:
          final value = command.value;
          if (value != null) await _localApplyVolume(value * 100);
          break;
        case RemoteCommandType.playTrack:
          final track = command.track;
          if (track != null) await _applyRemotePlayTrack(track);
          break;
      }
    }
  }

  Future<void> _restoreVolume() async {
    final saved = await PlaybackStateService.loadVolume();
    if (saved == null) return;
    currentSliderValue = saved.clamp(0, 100).toDouble();
    isMuted = currentSliderValue == 0;
    notifyListeners();
    try {
      await player.setVolume(currentSliderValue / 100);
    } catch (_) {}
  }

  Future<void> _fetchAndApplyYouTubeThumbnail(String videoId) async {
    if (videoId.isEmpty) return;
    try {
      final response = await http.get(
        Uri.parse('https://i.ytimg.com/vi/$videoId/hqdefault.jpg'),
      );
      if (response.statusCode == 200) {
        coverImageBytes = response.bodyBytes;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _restoreLastPlayedState() async {
    final savedQueue = await PlaybackStateService.loadQueue();
    if (savedQueue != null) {
      _playlistItems = savedQueue.playlistItems;
      _playOrder = savedQueue.playOrder;
      _currentOrderIndex = savedQueue.currentOrderIndex;
      _queuePlaylistKey = savedQueue.playlistKey;
      isShuffled = savedQueue.shuffle;
      repeatMode = PlayerRepeatMode.values.firstWhere(
        (mode) => mode.name == savedQueue.repeatMode,
        orElse: () => PlayerRepeatMode.off,
      );
      _refreshQueueWindow();

      final sourceIndex = _playOrder[_currentOrderIndex];
      final item = _playlistItems[sourceIndex];
      String? restoredVideoId;
      if (item is Map<String, dynamic>) {
        final restoredSongName = (item['songName'] ?? item['title']) as String?;
        final restoredArtistName =
            (item['artistName'] ?? item['artist']) as String?;
        if (restoredSongName != null && restoredSongName.isNotEmpty) {
          songName = restoredSongName;
        }
        if (restoredArtistName != null && restoredArtistName.isNotEmpty) {
          artistName = restoredArtistName;
        }
        currentArtistId = item['artistId'] as String?;

        final durationSeconds = item['durationSeconds'] as int?;
        if (durationSeconds != null && durationSeconds > 0) {
          duration = Duration(seconds: durationSeconds);
        }

        final videoId = (item['videoId'] as String?) ?? '';
        final path = (item['path'] as String?) ?? '';
        if (videoId.startsWith(driveTrackIdPrefix)) {
          currentSongPath = videoId;
        } else if (videoId.isNotEmpty) {
          currentSongPath = 'yt:$videoId';
          restoredVideoId = videoId;
        } else if (path.isNotEmpty) {
          currentSongPath = path;
        }
      }

      needsResumeLoad = true;
      _restoredResumePosition = savedQueue.position;
      Log.i(
        'player',
        'restored saved queue: ${_playlistItems.length} songs, position '
            '${_currentOrderIndex + 1}, current "$songName", '
            'shuffle=$isShuffled, repeat=${repeatMode.name}',
      );
      notifyListeners();

      if (restoredVideoId != null) {
        await _fetchAndApplyYouTubeThumbnail(restoredVideoId);
      }
      return;
    }

    await _restoreLastPlayedSong();
  }

  Future<void> _restoreLastPlayedSong() async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(_prefsSongPathKey);
    if (path == null || path.isEmpty) return;

    songName = prefs.getString(_prefsSongNameKey) ?? songName;
    artistName = prefs.getString(_prefsArtistNameKey) ?? artistName;
    final restoredArtistId = prefs.getString(_prefsArtistIdKey);
    currentArtistId = (restoredArtistId == null || restoredArtistId.isEmpty)
        ? null
        : restoredArtistId;
    currentSongPath = path;
    needsResumeLoad = true;
    notifyListeners();

    if (path.startsWith('yt:')) {
      final videoId = path.substring(3).trim();
      if (videoId.isEmpty) return;
      await _fetchAndApplyYouTubeThumbnail(videoId);
    }
  }

  Future<void> _persistLastPlayedSong() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsSongNameKey, songName);
      await prefs.setString(_prefsArtistNameKey, artistName);
      await prefs.setString(_prefsArtistIdKey, currentArtistId ?? '');
      await prefs.setString(_prefsSongPathKey, currentSongPath ?? '');
    } catch (error) {
      Log.w('player', 'could not save last played song', error);
    }
  }

  void _persistQueueState() {
    if (_playlistItems.isEmpty ||
        _playOrder.isEmpty ||
        _currentOrderIndex < 0 ||
        _currentOrderIndex >= _playOrder.length) {
      unawaited(PlaybackStateService.clearQueue());
      return;
    }
    unawaited(
      PlaybackStateService.saveQueue(
        playlistItems: _playlistItems,
        playOrder: _playOrder,
        currentOrderIndex: _currentOrderIndex,
        shuffle: isShuffled,
        repeatMode: repeatMode.name,
        position: displayedProgress,
        playlistKey: _queuePlaylistKey,
      ),
    );
  }

  Future<void> resumeRestoredQueue() async {
    if (!hasRestorableQueue) return;
    needsResumeLoad = false;
    final resumePosition = _restoredResumePosition;
    _restoredResumePosition = null;
    Log.i(
      'player',
      'resuming saved queue at ${resumePosition?.inSeconds ?? 0}s: "$songName"',
    );

    await _playBySourceIndex(_playOrder[_currentOrderIndex]);
    _forceDiscordPresenceRefreshAfterTrackChange();
    unawaited(_prefetchAhead());

    if (resumePosition != null && resumePosition > Duration.zero) {
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 400), () {
          return seekTo(resumePosition);
        }),
      );
    }
  }

  Duration get displayedProgress => isSeeking ? seekPreview : progress;
  PlaybackEngine get engine => _engine;

  String? _activePlayId;
  String _activePlayTitle = '';
  String _activePlayArtist = '';
  String _activePlayThumb = '';
  String? _activePlayArtistId;
  DateTime? _activePlayStartedAt;
  int _activePlayMaxProgressMs = 0;
  int _activePlayDurationMs = 0;

  void _finalizeActivePlay() {
    final id = _activePlayId;
    final startedAt = _activePlayStartedAt;
    final listenedMs = max(_activePlayMaxProgressMs, progress.inMilliseconds);
    final durationMs = _activePlayDurationMs;
    final title = _activePlayTitle;
    final artist = _activePlayArtist;
    final thumb = _activePlayThumb;
    final channelId = _activePlayArtistId;
    _activePlayId = null;
    _activePlayStartedAt = null;
    _activePlayMaxProgressMs = 0;
    _activePlayDurationMs = 0;
    _activePlayArtistId = null;
    if (id == null || startedAt == null) return;
    unawaited(
      ListeningHistoryService.logPlay(
        trackId: id,
        title: title,
        artist: artist,
        thumbnailUrl: thumb,
        channelId: channelId,
        trackDuration: Duration(milliseconds: durationMs),
        startedAt: startedAt,
        listened: Duration(milliseconds: listenedMs),
      ),
    );
  }

  void _beginActivePlay(String path) {
    final isYouTube = path.startsWith('yt:');
    final videoId = isYouTube ? path.substring(3) : '';
    _activePlayId = isYouTube ? videoId : path;
    _activePlayTitle = songName;
    _activePlayArtist = artistName;
    _activePlayThumb = isYouTube
        ? 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg'
        : '';
    _activePlayArtistId = currentArtistId;
    _activePlayStartedAt = DateTime.now();
    _activePlayMaxProgressMs = 0;
    _activePlayDurationMs = duration?.inMilliseconds ?? 0;
  }

  void _trackActiveProgress(Duration position) {
    if (_activePlayId == null) return;
    final ms = position.inMilliseconds;
    if (ms > _activePlayMaxProgressMs) _activePlayMaxProgressMs = ms;
  }

  void _trackActiveDuration(Duration? value) {
    if (_activePlayId == null || value == null) return;
    final ms = value.inMilliseconds;
    if (ms > _activePlayDurationMs) _activePlayDurationMs = ms;
  }

  double get effectiveVolumePercent =>
      currentSliderValue.clamp(0, 100).toDouble();

  bool get _hasDiscordPresenceTarget {
    return currentSongPath != null && currentSongPath!.trim().isNotEmpty;
  }

  double _sliderToOutputVolumePercent(double sliderValue) {
    return sliderValue.clamp(0, 100).toDouble();
  }

  void bindYouTubeCallbacks({
    required Future<void> Function(
      String videoId, {
      AppAudioPlayer? target,
      Duration? startAt,
      bool autoPlay,
      bool silent,
    })
    loadVideoById,
    required Future<void> Function(String videoId) prefetchVideoById,
    required Future<void> Function() play,
    required Future<void> Function() pause,
    required Future<void> Function(Duration position) seek,
    required Future<void> Function(double sliderValue) setVolume,
  }) {
    _youtubeLoadVideoById = loadVideoById;
    _youtubePrefetchVideoById = prefetchVideoById;
    _youtubePlay = play;
    _youtubePause = pause;
    _youtubeSeek = seek;
    _youtubeSetVolume = setVolume;
  }

  Future<void> prefetchYouTubeVideoById(String videoId) async {
    if (videoId.isEmpty || videoId.startsWith(driveTrackIdPrefix)) return;
    try {
      await _youtubePrefetchVideoById?.call(videoId);
    } catch (_) {}
  }

  bool _isNearTrackEnd() {
    final total = _trimEnd ?? duration;
    if (total == null || total <= Duration.zero) return false;

    final current = progress;
    if (current <= Duration.zero) return false;

    final remaining = total - current;
    return remaining <= const Duration(milliseconds: 800);
  }

  void _checkTrimEndReached() {
    if (_isSwitchingTrack) return;
    final end = _trimEnd;
    if (end == null || _completionHandledForCurrentTrack) return;
    if (progress < end - const Duration(milliseconds: 500)) return;
    unawaited(_triggerTrackCompletedIfNeeded());
  }

  static const Duration _crossfadeLeadIn = Duration(milliseconds: 2500);

  void _checkCrossfadeTrigger() {
    if (_isSwitchingTrack) return;
    if (_crossfade.isActive) return;
    if (_completionHandledForCurrentTrack) return;
    if (!isPlaying) return;
    if (_isRemoteControlling) return;
    if (_listenAlongFriendUid != null) return;
    if (repeatMode == PlayerRepeatMode.one) return;
    if (_pauseAtTrackEndScheduled) return;
    if (_crossfadeEnabledLookup?.call() != true) return;

    final crossfadeDuration = _crossfadeDurationLookup?.call();
    if (crossfadeDuration == null || crossfadeDuration <= Duration.zero) {
      return;
    }

    final total = _trimEnd ?? duration;
    if (total == null || total <= Duration.zero) return;
    if (total <= crossfadeDuration + _crossfadeLeadIn) return;

    final current = progress;
    if (current <= Duration.zero) return;
    final remaining = total - current;
    if (remaining > crossfadeDuration + _crossfadeLeadIn) return;

    final nextOrderIndex = _normalizeOrderIndex(
      _currentOrderIndex + 1,
      wrapAround: repeatMode == PlayerRepeatMode.all,
    );
    if (nextOrderIndex == null) return;
    final nextSourceIndex = _playOrder[nextOrderIndex];
    if (nextSourceIndex < 0 || nextSourceIndex >= _playlistItems.length) {
      return;
    }
    final nextItem = _playlistItems[nextSourceIndex];
    if (nextItem is! Map<String, dynamic>) return;
    final nextVideoId = (nextItem['videoId'] as String?) ?? '';
    final nextPath = (nextItem['path'] as String?) ?? '';
    if (nextVideoId.isEmpty && nextPath.isEmpty) return;

    final attemptKey =
        '${currentSongPath ?? ''}>${nextVideoId.isNotEmpty ? nextVideoId : nextPath}';
    if (_crossfadeAttemptKey == attemptKey) return;
    if (nextVideoId.isNotEmpty &&
        (_unplayableVideoIds.contains(nextVideoId) ||
            UnavailableSongs.instance.contains(nextVideoId))) {
      return;
    }
    _crossfadeAttemptKey = attemptKey;

    Log.i(
      'crossfade',
      'trigger fired: remaining=$remaining duration=$crossfadeDuration '
          'next=${nextVideoId.isNotEmpty ? nextVideoId : 'local file'}',
    );
    _recordOutgoingTrackCompleted();
    unawaited(
      _beginCrossfade(
        nextOrderIndex: nextOrderIndex,
        nextItem: nextItem,
        nextVideoId: nextVideoId,
        nextPath: nextPath,
        crossfadeDuration: crossfadeDuration,
      ),
    );
  }

  void _recordOutgoingTrackCompleted() {
    final playlistId = _sourcePlaylistId;
    if (playlistId == null ||
        _currentOrderIndex < 0 ||
        _currentOrderIndex >= _playOrder.length) {
      return;
    }
    final sourceIndex = _playOrder[_currentOrderIndex];
    if (sourceIndex < 0 || sourceIndex >= _playlistItems.length) return;
    final item = _playlistItems[sourceIndex];
    if (item is! Map<String, dynamic>) return;
    final videoId = (item['videoId'] as String?) ?? '';
    if (videoId.isEmpty) return;
    unawaited(SkipTrackingService.recordCompleted(playlistId, videoId));
  }

  Future<void> _beginCrossfade({
    required int nextOrderIndex,
    required Map<String, dynamic> nextItem,
    required String nextVideoId,
    required String nextPath,
    required Duration crossfadeDuration,
  }) async {
    final targetVolume = effectiveVolumePercent;
    final outgoingTotal = _trimEnd ?? duration;
    final outgoingRemaining =
        (outgoingTotal == null || outgoingTotal <= Duration.zero)
        ? Duration.zero
        : (outgoingTotal - progress > Duration.zero
              ? outgoingTotal - progress
              : Duration.zero);
    final triggerWatch = Stopwatch()..start();
    final previousSongName = songName;
    final previousArtistName = artistName;
    final previousArtistId = currentArtistId;
    final previousDuration = duration;
    final previousProgress = progress;
    final previousVideoId = currentYouTubeVideoId;
    final previousSongPath = currentSongPath;
    final nextIsDrive = nextVideoId.startsWith(driveTrackIdPrefix);
    var drivePath = '';

    _applyDisplayMetadata(nextItem);
    if (nextIsDrive) {
      currentYouTubeVideoId = null;
      currentSongPath = nextVideoId;
    } else if (nextVideoId.isNotEmpty) {
      currentYouTubeVideoId = nextVideoId;
      currentSongPath = 'yt:$nextVideoId';
    } else if (nextPath.isNotEmpty) {
      currentYouTubeVideoId = null;
      currentSongPath = nextPath;
    }
    notifyListeners();
    hideSidebarVideo();

    var handoffCompleted = false;
    try {
      await _crossfade.begin(
        crossfadeDuration: crossfadeDuration,
        targetVolume: targetVolume,
        remainingOnMain: () {
          final left = outgoingRemaining - triggerWatch.elapsed;
          return left > Duration.zero ? left : Duration.zero;
        },
        onProgress: setProgress,
        load: (fadePlayer) async {
          if (nextIsDrive) {
            final file = await DriveAudioCache.fetch(
              nextVideoId.substring(driveTrackIdPrefix.length),
            );
            drivePath = file.path;
            await fadePlayer.setFilePath(drivePath);
          } else if (nextVideoId.isNotEmpty) {
            final trim = _trimLookup?.call(nextVideoId, _sourcePlaylistId);
            final start = trim != null
                ? Duration(milliseconds: trim.startMs)
                : null;
            try {
              await _youtubeLoadVideoById?.call(
                nextVideoId,
                target: fadePlayer,
                startAt: start,
              );
            } catch (error) {
              if (_looksUnplayable(error)) {
                _unplayableVideoIds.add(nextVideoId);
                UnavailableSongs.instance.add(nextVideoId);
                Log.w(
                  'player',
                  '$nextVideoId is not available on YouTube, will skip it',
                );
              }
              rethrow;
            }
            if (start != null && start > Duration.zero) {
              try {
                await fadePlayer.seek(start);
              } catch (_) {}
            }
          } else {
            await fadePlayer.setFilePath(nextPath);
          }
        },
        setMainVolume: (volume) async {
          try {
            await player.setVolume(volume / 100);
          } catch (_) {}
        },
        prepareMain: (startHint) async {
          final previousDuration = player.currentDuration;
          if (nextIsDrive) {
            await player.setFilePath(drivePath, start: startHint);
            await player.setVolume(0);
          } else if (nextVideoId.isNotEmpty) {
            await _youtubeLoadVideoById?.call(
              nextVideoId,
              startAt: startHint,
              autoPlay: false,
              silent: true,
            );
          } else {
            await player.setFilePath(nextPath, start: startHint);
            await player.setVolume(0);
          }
          await player.waitUntilLoaded(previousDuration);
        },
        startMain: (position) async {
          handoffCompleted = true;
          _crossfadeAttemptKey = null;
          _isSwitchingTrack = true;
          try {
            if (nextIsDrive) {
              _trimStart = null;
              _trimEnd = null;
              _engine = PlaybackEngine.local;
              currentYouTubeVideoId = null;
            } else if (nextVideoId.isNotEmpty) {
              final trim = _trimLookup?.call(nextVideoId, _sourcePlaylistId);
              _trimStart = trim != null
                  ? Duration(milliseconds: trim.startMs)
                  : null;
              _trimEnd = trim != null
                  ? Duration(milliseconds: trim.endMs)
                  : null;
              _engine = PlaybackEngine.youtube;
              currentYouTubeVideoId = nextVideoId;
            } else {
              _trimStart = null;
              _trimEnd = null;
              _engine = PlaybackEngine.local;
              currentYouTubeVideoId = null;
            }
            _currentOrderIndex = nextOrderIndex;
            _refreshQueueWindow();
            await player.seek(position);
            await player.play();
            setCurrentSongPath(
              nextIsDrive
                  ? nextVideoId
                  : (nextVideoId.isNotEmpty ? 'yt:$nextVideoId' : nextPath),
            );
            if (nextIsDrive) {
              setCoverImageBytes(null);
            } else if (nextVideoId.isEmpty) {
              setCoverImageBytes(nextItem['coverImageBytes'] as Uint8List?);
            }
            setIsPlaying(true);
            setProgress(position);
            notifyListeners();
            _forceDiscordPresenceRefreshAfterTrackChange();
            unawaited(_prefetchAhead());
            _pushSessionIfHosting();
            _pushNowPlayingIfActive();
          } finally {
            _isSwitchingTrack = false;
          }
        },
        onComplete: (startAt) async {
          handoffCompleted = true;
          _currentOrderIndex = nextOrderIndex;
          _refreshQueueWindow();
          notifyListeners();
          await _playBySourceIndexDirect(
            _playOrder[nextOrderIndex],
            startAt: startAt,
          );
          _forceDiscordPresenceRefreshAfterTrackChange();
          unawaited(_prefetchAhead());
          _pushSessionIfHosting();
          _pushNowPlayingIfActive();
        },
      );
    } catch (error, stackTrace) {
      Log.e('crossfade', 'crossfade failed', error, stackTrace);
      rethrow;
    } finally {
      Log.i(
        'crossfade',
        handoffCompleted
            ? 'crossfade finished'
            : 'crossfade aborted, restoring',
      );
      if (!handoffCompleted) {
        songName = previousSongName;
        artistName = previousArtistName;
        currentArtistId = previousArtistId;
        setDuration(previousDuration ?? Duration.zero);
        setProgress(previousProgress);
        currentYouTubeVideoId = previousVideoId;
        currentSongPath = previousSongPath;
        notifyListeners();
        unawaited(_triggerTrackCompletedIfNeeded());
      }
      showSidebarVideo();
    }
  }

  Future<void> _triggerTrackCompletedIfNeeded() async {
    if (_completionHandledForCurrentTrack) return;
    if (_crossfade.isActive) return;
    if (!_isNearTrackEnd()) return;

    _completionHandledForCurrentTrack = true;
    Log.i('player', 'track ended: "$songName"');

    if (_pauseAtTrackEndScheduled) {
      Log.i('player', 'sleep timer (end of track) paused playback');
      _pauseAtTrackEndScheduled = false;
      _exitListenAlongIfActive();
      if (isPlaying) await _localTogglePlayPause();
      return;
    }

    if (_listenAlongFriendUid != null) return;
    final playlistId = _sourcePlaylistId;
    if (playlistId != null &&
        _currentOrderIndex >= 0 &&
        _currentOrderIndex < _playOrder.length) {
      final sourceIndex = _playOrder[_currentOrderIndex];
      if (sourceIndex >= 0 && sourceIndex < _playlistItems.length) {
        final item = _playlistItems[sourceIndex];
        if (item is Map<String, dynamic>) {
          final videoId = (item['videoId'] as String?) ?? '';
          if (videoId.isNotEmpty) {
            unawaited(SkipTrackingService.recordCompleted(playlistId, videoId));
          }
        }
      }
    }
    if (_repeatCountTotal != null) {
      _repeatCountPlayed++;
      final done =
          _repeatCountPlayed >= _repeatCountTotal! ||
          currentSongPath != _repeatCountSongPath;
      if (done) {
        _endRepeatCount('finished $_repeatCountPlayed plays');
        _persistQueueState();
      } else {
        Log.i(
          'player',
          'counted repeat: play ${_repeatCountPlayed + 1} of '
              '$_repeatCountTotal',
        );
      }
      notifyListeners();
    }
    if (repeatMode == PlayerRepeatMode.one) {
      Log.i('player', 'repeat one: replaying current track');
      await _restartCurrentTrack();
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 150), () {
          return _syncDiscordPresence(force: true);
        }),
      );
      return;
    }
    await _localPlayNext();
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 150), () {
        return _syncDiscordPresence(force: true);
      }),
    );
  }

  void _forceDiscordPresenceRefreshAfterTrackChange() {
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 150), () {
        return _syncDiscordPresence(force: true);
      }),
    );
  }

  Future<void> _restartCurrentTrack() async {
    final path = currentSongPath;
    _finalizeActivePlay();
    if (path != null && path.trim().isNotEmpty) _beginActivePlay(path);
    final restartPosition = _trimStart ?? Duration.zero;
    setProgress(restartPosition);
    if (_engine == PlaybackEngine.youtube) {
      await _youtubeSeek?.call(restartPosition);
      await _youtubePlay?.call();
      _completionHandledForCurrentTrack = false;
      return;
    }

    await player.seek(restartPosition);
    await player.play();
    _completionHandledForCurrentTrack = false;
  }

  Future<void> switchToLocalEngine() async {
    _engineTransition = _engineTransition.catchError((_) {}).then((_) async {
      if (_engine == PlaybackEngine.youtube) {
        await _youtubePause?.call();
      }
      _engine = PlaybackEngine.local;
      currentYouTubeVideoId = null;
      notifyListeners();
    });
    await _engineTransition;
  }

  void _useYouTubeEngine(String videoId) {
    _engine = PlaybackEngine.youtube;
    currentYouTubeVideoId = videoId;
    notifyListeners();
  }

  int? preferredVideoHeight;

  Future<void> setPreferredVideoHeight(int? height) async {
    if (preferredVideoHeight == height) return;
    preferredVideoHeight = height;
    notifyListeners();

    final videoId = currentYouTubeVideoId;
    if (_engine != PlaybackEngine.youtube ||
        videoId == null ||
        videoId.isEmpty) {
      return;
    }
    final wasPlaying = isPlaying;
    final resumeAt = progress;
    await playYouTubeVideoById(videoId, startAt: resumeAt);
    if (!wasPlaying) {
      try {
        await _youtubePause?.call();
      } catch (_) {}
    }
  }

  Future<void> playYouTubeVideoById(
    String videoId, {
    Duration? startAt,
    bool overrideTrim = false,
    Duration? trimStartOverride,
    Duration? trimEndOverride,
  }) async {
    if (_isRemoteControlling) {
      await PlaybackSessionSyncService.sendCommand(
        RemoteCommandType.playTrack,
        track: {
          'videoId': videoId,
          'songName': songName,
          'artistName': artistName,
          'artistId': currentArtistId,
        },
      );
      return;
    }

    if (overrideTrim) {
      _trimStart = trimStartOverride;
      _trimEnd = trimEndOverride;
    } else {
      final trim = _trimLookup?.call(videoId, _sourcePlaylistId);
      _trimStart = trim != null ? Duration(milliseconds: trim.startMs) : null;
      _trimEnd = trim != null ? Duration(milliseconds: trim.endMs) : null;
    }
    _isSwitchingTrack = true;
    final loadWatch = Stopwatch()..start();
    Log.i(
      'player',
      'loading "$songName" [$videoId] start=${(startAt ?? _trimStart)?.inSeconds ?? 0}s'
          '${_trimStart != null ? ' trim=${_trimStart!.inSeconds}-${_trimEnd?.inSeconds}s' : ''}',
    );

    _engineTransition = _engineTransition.catchError((_) {}).then((_) async {
      try {
        setDuration(Duration.zero);
        setProgress(Duration.zero);
        currentYouTubeVideoId = videoId;
        notifyListeners();

        try {
          await player.pause();
        } catch (_) {}
        try {
          await player.stop();
        } catch (_) {}
        try {
          await player.seek(Duration.zero);
        } catch (_) {}

        final effectiveStart = startAt ?? _trimStart;
        _lastLoadFailed = false;
        try {
          await _youtubeLoadVideoById?.call(videoId, startAt: effectiveStart);
          Log.i(
            'player',
            'loaded [$videoId] in ${loadWatch.elapsedMilliseconds} ms '
                '(duration ${duration?.inSeconds ?? 0}s)',
          );
        } catch (error, stackTrace) {
          Log.e(
            'player',
            'load FAILED for [$videoId] after ${loadWatch.elapsedMilliseconds} ms',
            error,
            stackTrace,
          );
          _lastLoadFailed = true;
          if (_looksUnplayable(error)) {
            _unplayableVideoIds.add(videoId);
            UnavailableSongs.instance.add(videoId);
          }
        }
        if (effectiveStart != null && effectiveStart > Duration.zero) {
          try {
            await player.seek(effectiveStart);
          } catch (_) {}
        }
        _useYouTubeEngine(videoId);

        if (effectiveStart != null && effectiveStart > Duration.zero) {
          setProgress(effectiveStart);
        }
      } finally {
        _isSwitchingTrack = false;
      }
    });
    await _engineTransition;
  }

  void syncFromYouTube({
    Duration? position,
    Duration? totalDuration,
    bool? playing,
  }) {
    if (_engine != PlaybackEngine.youtube) return;

    var shouldNotify = false;

    if (position != null && !isSeeking && progress != position) {
      progress = position;
      _trackActiveProgress(position);
      shouldNotify = true;
    }

    if (totalDuration != null && duration != totalDuration) {
      duration = totalDuration;
      _trackActiveDuration(totalDuration);
      shouldNotify = true;
    }

    if (playing != null && isPlaying != playing) {
      isPlaying = playing;
      shouldNotify = true;
    }

    if (shouldNotify) {
      notifyListeners();
    }
  }

  void bindToPlayer() {
    if (_isBoundToPlayer) return;

    _positionSubscription = player
        .createPositionStream(
          minPeriod: const Duration(milliseconds: 16),
          maxPeriod: const Duration(milliseconds: 40),
        )
        .listen((position) {
          if (_isSwitchingTrack) return;
          if (_crossfade.isActive) return;
          setProgress(position);
          _checkTrimEndReached();
          _checkCrossfadeTrigger();
        });

    _playerStateSubscription = player.playerStateStream.listen((state) async {
      final wasPlaying = _wasPlaying;
      _wasPlaying = state.playing;
      if (wasPlaying != state.playing) {
        Log.i(
          'player',
          '${state.playing ? 'playing' : 'paused/stopped'}: "$songName" '
              'at ${progress.inSeconds}s (engine ${_engine.name})',
        );
      }
      if (!_crossfade.isActive) setIsPlaying(state.playing);

      if (wasPlaying && !state.playing) {
        await _triggerTrackCompletedIfNeeded();
      }
    });

    _durationSubscription = player.durationStream.listen((newDuration) {
      setDuration(newDuration);
      _maybeCacheDriveDuration(newDuration);
    });

    _completedSubscription = player.completedStream.listen((completed) async {
      if (!completed) {
        return;
      }
      await _triggerTrackCompletedIfNeeded();
    });

    player.setVolume(effectiveVolumePercent / 100);
    _isBoundToPlayer = true;
    unawaited(_initializeDiscordPresence());
  }

  Future<void> _initializeDiscordPresence({bool forceReconnect = false}) async {
    if (!_discordRichPresenceEnabled) return;
    if (!DiscordRPC.isAvailable) return;

    final applicationId = dotenv.env['DISCORD_APPLICATION_ID']?.trim();
    if (applicationId == null || applicationId.isEmpty) {
      return;
    }

    if (!forceReconnect &&
        _discordRpcReady &&
        _discordRpc?.isConnected == true) {
      return;
    }

    if (forceReconnect) {
      _discordPresenceTimer?.cancel();
      _discordRpcReady = false;
      final previousRpc = _discordRpc;
      _discordRpc = null;
      if (previousRpc != null) {
        try {
          await previousRpc.dispose();
        } catch (_) {}
      }
    }

    final discordRpc = DiscordRPC();
    try {
      await discordRpc.initialize(applicationId);
      _discordRpc = discordRpc;
      _discordRpcReady = true;
      final connectedUser = discordRpc.connectedUser;
      if (connectedUser != null) {
        debugPrint(
          'Connected to Discord as ${connectedUser.globalName ?? connectedUser.username}',
        );
      } else {
        Log.i('discord', 'connected to Discord presence');
      }
      await _syncDiscordPresence(force: true);
    } catch (error) {
      Log.w('discord', 'presence initialization failed', error);
      await discordRpc.dispose();
    }
  }

  void _scheduleDiscordPresenceSync({bool allowReconnect = false}) {
    if (!_discordRichPresenceEnabled) return;
    final discordRpc = _discordRpc;
    final isConnected = discordRpc?.isConnected == true;

    if (!isConnected) {
      if (allowReconnect && _hasDiscordPresenceTarget) {
        Log.w('discord', 'disconnected, retrying on track switch');
        _discordReconnectFuture ??=
            _initializeDiscordPresence(forceReconnect: true).whenComplete(() {
              _discordReconnectFuture = null;
            });
      }
      return;
    }

    _discordPresenceTimer?.cancel();
    _discordPresenceTimer = Timer(_discordPresenceDebounce, () {
      unawaited(_syncDiscordPresence());
    });
  }

  String? _buildThumbnailUrl() {
    final path = currentSongPath?.trim() ?? '';
    if (path.startsWith('yt:')) {
      final videoId = path.substring(3).trim();
      if (videoId.isNotEmpty) {
        return 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
      }
    }
    return null;
  }

  DiscordTimestamps? _buildProgressTimestamps() {
    final totalDuration = duration;
    final currentPosition = displayedProgress;
    if (totalDuration == null || totalDuration <= Duration.zero) return null;
    if (currentPosition < Duration.zero || currentPosition > totalDuration) {
      return null;
    }

    final now = DateTime.now();
    return DiscordTimestamps.range(
      now.subtract(currentPosition),
      now.add(totalDuration - currentPosition),
    );
  }

  List<DiscordButton>? _buildDiscordListenAlongButton() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return null;
    return [
      DiscordButton(
        label: 'Listen Along',
        url: ShareLinkService.buildListenAlongUrl(uid).toString(),
      ),
    ];
  }

  DiscordPresence _buildDiscordPresence() {
    final title = songName.trim().isEmpty ? 'Unknown Song' : songName.trim();
    final artist = artistName.trim().isEmpty
        ? 'Unknown Artist'
        : artistName.trim();
    final thumbnailUrl = _buildThumbnailUrl();
    final fallbackImageKey = dotenv.env['DISCORD_LARGE_IMAGE_KEY']?.trim();
    final fallbackImageUrl = dotenv.env['DISCORD_LARGE_IMAGE_URL']?.trim();

    DiscordAsset? largeAsset;
    if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) {
      largeAsset = DiscordAsset.fromUrl(thumbnailUrl);
    } else if (fallbackImageUrl != null && fallbackImageUrl.isNotEmpty) {
      largeAsset = DiscordAsset.fromUrl(fallbackImageUrl);
    } else if (fallbackImageKey != null && fallbackImageKey.isNotEmpty) {
      largeAsset = DiscordAsset.fromKey(fallbackImageKey);
    }

    return DiscordPresence(
      type: DiscordActivityType.listening,
      details: title,
      state: isPlaying ? artist : '$artist (Paused)',
      timestamps: isPlaying ? _buildProgressTimestamps() : null,
      largeAsset: largeAsset,
      statusDisplayType: DiscordStatusDisplayType.details,
      buttons: _buildDiscordListenAlongButton(),
    );
  }

  String _presenceSignature(DiscordPresence presence) {
    final timestamps = presence.timestamps;
    final largeAsset = presence.largeAsset;
    return [
      presence.type.value.toString(),
      presence.details ?? '',
      presence.state ?? '',
      timestamps?.start?.toString() ?? '',
      timestamps?.end?.toString() ?? '',
      largeAsset?.url ?? largeAsset?.key ?? '',
    ].join('|');
  }

  Future<void> _syncDiscordPresence({bool force = false}) async {
    final reconnectFuture = _discordReconnectFuture;
    if (reconnectFuture != null) {
      await reconnectFuture;
    }

    final discordRpc = _discordRpc;
    if (discordRpc == null ||
        !_discordRpcReady ||
        discordRpc.isConnected != true) {
      return;
    }

    if (!_hasDiscordPresenceTarget) {
      _lastDiscordPresenceSignature = null;
      try {
        await discordRpc.clearPresence();
      } catch (_) {}
      return;
    }

    final presence = _buildDiscordPresence();
    final signature = _presenceSignature(presence);
    if (!force && signature == _lastDiscordPresenceSignature) {
      return;
    }

    try {
      if (presence.timestamps == null) {
        await discordRpc.clearPresence();
      }
      await discordRpc.setPresence(presence);
      _lastDiscordPresenceSignature = signature;
    } catch (error) {
      Log.w('discord', 'presence update failed', error);
      if (error.toString().contains('Not connected to Discord')) {
        _discordRpcReady = false;
        _discordReconnectFuture ??=
            _initializeDiscordPresence(forceReconnect: true).whenComplete(() {
              _discordReconnectFuture = null;
            });
      }
    }
  }

  void setQueueHandlers({
    required Future<void> Function(int sourceIndex) playAtSourceIndex,
    Future<void> Function(dynamic item)? prefetchQueueItem,
  }) {
    _onPlaySourceIndexRequested = playAtSourceIndex;
    _onPrefetchQueueItem = prefetchQueueItem;
  }

  void bindEditedSongsLookup(
    EditedSongTrim? Function(String videoId, [String? playlistId]) lookup,
  ) {
    _trimLookup = lookup;
  }

  bool Function()? _autoplayEnabledLookup;
  Future<YTMusic> Function()? _ensureYtMusicLookup;
  String? _autoplayAttemptedSeedVideoId;

  void setDiscordRichPresenceEnabled(bool enabled) {
    if (enabled == _discordRichPresenceEnabled) return;
    _discordRichPresenceEnabled = enabled;
    if (enabled) {
      unawaited(_initializeDiscordPresence(forceReconnect: true));
      return;
    }

    _discordPresenceTimer?.cancel();
    _discordReconnectFuture = null;
    _lastDiscordPresenceSignature = null;
    final rpc = _discordRpc;
    _discordRpc = null;
    _discordRpcReady = false;
    if (rpc != null) {
      unawaited(_disconnectDiscordRpc(rpc));
    }
  }

  Future<void> _disconnectDiscordRpc(DiscordRPC rpc) async {
    try {
      await rpc.clearPresence();
    } catch (_) {}
    try {
      await rpc.dispose();
    } catch (_) {}
  }

  void bindAutoplay({
    required bool Function() isEnabled,
    required Future<YTMusic> Function() ensureYtMusic,
  }) {
    _autoplayEnabledLookup = isEnabled;
    _ensureYtMusicLookup = ensureYtMusic;
  }

  void bindCrossfade({
    required bool Function() isEnabled,
    required Duration Function() duration,
  }) {
    _crossfadeEnabledLookup = isEnabled;
    _crossfadeDurationLookup = duration;
  }

  Future<bool> _tryAppendAutoplayContinuation() async {
    if (_autoplayEnabledLookup?.call() != true) return false;
    if (_currentOrderIndex < 0 || _currentOrderIndex >= _playOrder.length) {
      return false;
    }
    String? seedVideoId;
    for (var i = _currentOrderIndex; i >= 0 && seedVideoId == null; i--) {
      final sourceIndex = _playOrder[i];
      if (sourceIndex < 0 || sourceIndex >= _playlistItems.length) continue;
      final item = _playlistItems[sourceIndex];
      if (item is! Map<String, dynamic>) continue;
      final id = item['videoId'] as String?;
      if (id == null || id.isEmpty || id.startsWith(driveTrackIdPrefix)) {
        continue;
      }
      seedVideoId = id;
    }
    if (seedVideoId == null) {
      Log.i('autoplay', 'no YouTube song in the queue to continue from');
      return false;
    }
    if (_autoplayAttemptedSeedVideoId == seedVideoId) return false;
    _autoplayAttemptedSeedVideoId = seedVideoId;

    final ensureYtMusic = _ensureYtMusicLookup;
    if (ensureYtMusic == null) return false;
    try {
      final ytmusic = await ensureYtMusic();
      final excludeIds = _playlistItems
          .whereType<Map>()
          .map((m) => m['videoId'] as String?)
          .whereType<String>()
          .toSet();
      final continuation = await AutoplayService.fetchAutoplayContinuation(
        ytmusic,
        seedVideoId,
        excludeVideoIds: excludeIds,
      );
      Log.i(
        'autoplay',
        'fetched ${continuation.length} songs after $seedVideoId',
      );
      if (continuation.isEmpty) return false;
      for (final track in continuation) {
        appendToQueue(track);
      }
      return true;
    } catch (error) {
      Log.e('autoplay', 'continuation failed', error);
      return false;
    }
  }

  Duration? get trimStart => _trimStart;
  Duration? get trimEnd => _trimEnd;
  bool get hasActiveTrim => _trimEnd != null;

  DateTime? get sleepTimerEndsAt => _sleepTimerEndsAt;
  bool get isSleepTimerEndOfTrackScheduled => _pauseAtTrackEndScheduled;
  bool get hasSleepTimer =>
      _sleepTimerEndsAt != null || _pauseAtTrackEndScheduled;

  void startSleepTimer(Duration duration) {
    _sleepTimer?.cancel();
    _pauseAtTrackEndScheduled = false;
    _sleepTimerEndsAt = DateTime.now().add(duration);
    Log.i('player', 'sleep timer set for ${duration.inMinutes} min');
    _sleepTimer = Timer(duration, () {
      Log.i('player', 'sleep timer fired, pausing');
      _sleepTimer = null;
      _sleepTimerEndsAt = null;
      _exitListenAlongIfActive();
      if (isPlaying) unawaited(_localTogglePlayPause());
      notifyListeners();
    });
    notifyListeners();
  }

  void startSleepTimerEndOfTrack() {
    Log.i('player', 'sleep timer set to end of track');
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerEndsAt = null;
    _pauseAtTrackEndScheduled = true;
    notifyListeners();
  }

  void cancelSleepTimer() {
    Log.i('player', 'sleep timer cancelled');
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerEndsAt = null;
    _pauseAtTrackEndScheduled = false;
    notifyListeners();
  }

  Duration _clampToTrim(Duration value) {
    var result = value;
    final start = _trimStart;
    final end = _trimEnd;
    if (start != null && result < start) result = start;
    if (end != null && result > end) result = end;
    return result;
  }

  void clearPlaylistQueue() {
    _crossfade.cancel();
    _exitRemoteControl();
    _exitListenAlongIfActive();
    unawaited(ListenAlongService.clearNowPlaying());
    _playlistItems = [];
    _playOrder = [];
    _currentOrderIndex = -1;
    _queuePlaylistKey = null;
    _sourcePlaylistId = null;
    _sourcePlaylistTitle = null;
    _sourcePlaylistPrivacyStatus = null;
    suggestedRemovalSong = null;
    suggestedRemovalPlaylistId = null;
    suggestedRemovalPlaylistTitle = null;
    queue = [];
    notifyListeners();
    _persistQueueState();
  }

  void setSourcePlaylist({
    required String? id,
    String? title,
    String? privacyStatus,
  }) {
    _sourcePlaylistId = id;
    _sourcePlaylistTitle = title;
    _sourcePlaylistPrivacyStatus = privacyStatus;
    notifyListeners();
  }

  void setPlaylistQueue(List<dynamic> items, {required int startIndex}) {
    Log.i(
      'player',
      'new queue: ${items.length} songs, start index $startIndex, '
          'shuffle=$isShuffled',
    );
    _crossfade.cancel();
    unawaited(_recordPotentialSkip());
    _endRepeatCount('new queue');
    _queuePlaylistKey = null;
    _sourcePlaylistId = null;
    _sourcePlaylistTitle = null;
    _sourcePlaylistPrivacyStatus = null;
    _exitRemoteControl();
    _exitListenAlongIfActive();
    if (items.isEmpty || startIndex < 0 || startIndex >= items.length) {
      _playlistItems = [];
      _playOrder = [];
      _currentOrderIndex = -1;
      queue = [];
      notifyListeners();
      _persistQueueState();
      return;
    }

    _playlistItems = List<dynamic>.from(items);
    _rebuildPlayOrder(startIndex: startIndex);
    _currentOrderIndex = 0;
    _refreshQueueWindow();
    unawaited(_prefetchAhead());
    notifyListeners();
    _persistQueueState();
  }

  Future<void> _recordPotentialSkip() async {
    final playlistId = _sourcePlaylistId;
    if (playlistId == null) return;
    if (_currentOrderIndex < 0 || _currentOrderIndex >= _playOrder.length) {
      return;
    }
    final sourceIndex = _playOrder[_currentOrderIndex];
    if (sourceIndex < 0 || sourceIndex >= _playlistItems.length) return;
    final item = _playlistItems[sourceIndex];
    if (item is! Map<String, dynamic>) return;
    final videoId = (item['videoId'] as String?) ?? '';
    if (videoId.isEmpty) return;

    final total = duration;
    if (total == null || total <= Duration.zero) return;
    final playedFraction = progress.inMilliseconds / total.inMilliseconds;
    if (playedFraction >= SkipTrackingService.consideredSkippedBeforeFraction) {
      return;
    }

    final count = await SkipTrackingService.recordSkip(playlistId, videoId);
    if (count >= SkipTrackingService.skipThreshold) {
      suggestedRemovalSong = Map<String, dynamic>.from(item);
      suggestedRemovalPlaylistId = playlistId;
      suggestedRemovalPlaylistTitle = _sourcePlaylistTitle;
      notifyListeners();
    }
  }

  Future<void> dismissSkipSuggestion() async {
    final song = suggestedRemovalSong;
    final playlistId = suggestedRemovalPlaylistId;
    suggestedRemovalSong = null;
    suggestedRemovalPlaylistId = null;
    suggestedRemovalPlaylistTitle = null;
    notifyListeners();
    final videoId = song != null ? (song['videoId'] as String?) : null;
    if (playlistId != null && videoId != null && videoId.isNotEmpty) {
      await SkipTrackingService.clearForTrack(playlistId, videoId);
    }
  }

  void addToQueue(dynamic item) {
    Log.i('queue', 'play next: ${_describeItem(item)}');
    _exitRemoteControl();
    _exitListenAlongIfActive();
    _playlistItems = List<dynamic>.from(_playlistItems)..add(item);
    final sourceIndex = _playlistItems.length - 1;

    if (_playOrder.isEmpty) {
      _playOrder = <int>[sourceIndex];
      _currentOrderIndex = 0;
    } else {
      final insertAt = (_currentOrderIndex + 1).clamp(0, _playOrder.length);
      _playOrder = List<int>.from(_playOrder)..insert(insertAt, sourceIndex);
      if (_currentOrderIndex < 0) {
        _currentOrderIndex = 0;
      }
    }

    _refreshQueueWindow();
    unawaited(_prefetchAhead());
    notifyListeners();
    _persistQueueState();
  }

  void appendToQueue(dynamic item) {
    Log.i('queue', 'add to queue: ${_describeItem(item)}');
    _exitRemoteControl();
    _exitListenAlongIfActive();
    _playlistItems = List<dynamic>.from(_playlistItems)..add(item);
    final sourceIndex = _playlistItems.length - 1;

    if (_playOrder.isEmpty) {
      _playOrder = <int>[sourceIndex];
      _currentOrderIndex = 0;
    } else {
      _playOrder = List<int>.from(_playOrder)..add(sourceIndex);
      if (_currentOrderIndex < 0) {
        _currentOrderIndex = 0;
      }
    }

    _refreshQueueWindow();
    unawaited(_prefetchAhead());
    notifyListeners();
    _persistQueueState();
  }

  List<dynamic> get upNextItems => [
    if (_currentOrderIndex >= 0)
      for (final sourceIndex in _playOrder.skip(_currentOrderIndex + 1))
        _playlistItems[sourceIndex],
  ];

  void appendAllToQueue(List<dynamic> items) {
    if (items.isEmpty) return;
    Log.i('queue', 'add ${items.length} songs to queue');
    _exitRemoteControl();
    _exitListenAlongIfActive();
    final firstIndex = _playlistItems.length;
    _playlistItems = [..._playlistItems, ...items];
    _playOrder = [
      ..._playOrder,
      for (var i = 0; i < items.length; i++) firstIndex + i,
    ];
    if (_currentOrderIndex < 0) _currentOrderIndex = 0;

    _refreshQueueWindow();
    unawaited(_prefetchAhead());
    notifyListeners();
    _persistQueueState();
  }

  void reorderQueue(int oldQueueIndex, int newQueueIndex) {
    if (_isRemoteControlling) return;
    if (oldQueueIndex <= 0 || newQueueIndex <= 0) return;
    if (_playOrder.isEmpty || _currentOrderIndex < 0) return;
    final oldOrderIndex = _currentOrderIndex + oldQueueIndex;
    final newOrderIndex = _currentOrderIndex + newQueueIndex;
    if (oldOrderIndex < 0 || oldOrderIndex >= _playOrder.length) return;
    if (newOrderIndex < 0 || newOrderIndex >= _playOrder.length) return;
    if (oldOrderIndex == newOrderIndex) return;
    Log.i('queue', 'reorder queue $oldQueueIndex -> $newQueueIndex');
    final updated = List<int>.from(_playOrder);
    final sourceIndex = updated.removeAt(oldOrderIndex);
    updated.insert(newOrderIndex, sourceIndex);
    _playOrder = updated;
    _refreshQueueWindow();
    unawaited(_prefetchAhead());
    notifyListeners();
    _persistQueueState();
  }

  void clearUpNextQueue() {
    if (_isRemoteControlling) return;
    if (_playOrder.isEmpty || _currentOrderIndex < 0) return;
    Log.i('queue', 'clear up-next queue');
    final currentSourceIndex = _playOrder[_currentOrderIndex];
    _playOrder = <int>[currentSourceIndex];
    _currentOrderIndex = 0;
    _refreshQueueWindow();
    notifyListeners();
    _persistQueueState();
  }

  void removeFromQueue(int queueIndex) {
    if (_isRemoteControlling) return;
    if (queueIndex <= 0) return;
    if (_playOrder.isEmpty || _currentOrderIndex < 0) return;
    final orderIndex = _currentOrderIndex + queueIndex;
    if (orderIndex < 0 || orderIndex >= _playOrder.length) return;
    Log.i('queue', 'remove from queue (position $queueIndex)');
    _playOrder = List<int>.from(_playOrder)..removeAt(orderIndex);
    _refreshQueueWindow();
    unawaited(_prefetchAhead());
    notifyListeners();
    _persistQueueState();
  }

  void markCurrentSourceIndex(int sourceIndex) {
    if (_playlistItems.isEmpty || sourceIndex < 0) {
      return;
    }

    final foundOrderIndex = _playOrder.indexOf(sourceIndex);
    if (foundOrderIndex < 0) {
      return;
    }

    _currentOrderIndex = foundOrderIndex;
    _refreshQueueWindow();
    unawaited(_prefetchAhead());
    notifyListeners();
    _persistQueueState();
  }

  Future<void> playQueueIndex(int queueIndex) async {
    if (_isRemoteControlling) return;
    if (queueIndex < 0 || queueIndex >= queue.length) return;
    if (_currentOrderIndex < 0) return;
    Log.i('player', 'play from queue position $queueIndex');
    _crossfade.cancel();
    _exitListenAlongIfActive();
    await _recordPotentialSkip();

    final targetRawOrderIndex = _currentOrderIndex + queueIndex;
    final targetOrderIndex = _normalizeOrderIndex(targetRawOrderIndex);
    if (targetOrderIndex == null) return;

    _currentOrderIndex = targetOrderIndex;
    _refreshQueueWindow();
    notifyListeners();

    await _playBySourceIndex(_playOrder[targetOrderIndex]);
    _forceDiscordPresenceRefreshAfterTrackChange();
    unawaited(_prefetchAhead());
  }

  static const Duration _previousRestartThreshold = Duration(seconds: 3);

  bool get _pastPreviousRestartThreshold =>
      progress > _previousRestartThreshold;

  Future<void> playPrevious() async {
    _crossfade.cancel();
    _exitListenAlongIfActive();
    if (_isRemoteControlling) {
      await PlaybackSessionSyncService.sendCommand(RemoteCommandType.previous);
      return;
    }
    if (!_pastPreviousRestartThreshold) {
      await _recordPotentialSkip();
    }
    Log.i('player', 'previous pressed');
    await _localPlayPrevious();
  }

  Future<void> _localPlayPrevious() async {
    if (_playOrder.isEmpty) return;
    final previousOrderIndex = _normalizeOrderIndex(_currentOrderIndex - 1);
    if (_pastPreviousRestartThreshold || previousOrderIndex == null) {
      await seekTo(Duration.zero);
      return;
    }

    _currentOrderIndex = previousOrderIndex;
    _refreshQueueWindow();
    notifyListeners();

    await _playBySourceIndex(_playOrder[previousOrderIndex]);
    _forceDiscordPresenceRefreshAfterTrackChange();
    unawaited(_prefetchAhead());
    _pushSessionIfHosting();
    _pushNowPlayingIfActive();
  }

  Future<void> playNext() async {
    _crossfade.cancel();
    _exitListenAlongIfActive();
    if (_isRemoteControlling) {
      await PlaybackSessionSyncService.sendCommand(RemoteCommandType.next);
      return;
    }
    await _recordPotentialSkip();
    _endRepeatCount('skipped');
    Log.i('player', 'next pressed');
    await _localPlayNext();
  }

  Future<void> _localPlayNext({Duration? startAt}) async {
    if (_playOrder.isNotEmpty) {
      var nextOrderIndex = _normalizeOrderIndex(_currentOrderIndex + 1);
      if (nextOrderIndex == null) {
        if (repeatMode == PlayerRepeatMode.all) {
          nextOrderIndex = _normalizeOrderIndex(
            _currentOrderIndex + 1,
            wrapAround: true,
          );
          Log.i('player', 'end of queue, repeat all: starting over');
        } else {
          final appended = await _tryAppendAutoplayContinuation();
          Log.i('player', 'end of queue, autoplay appended songs: $appended');
          if (appended) {
            nextOrderIndex = _normalizeOrderIndex(_currentOrderIndex + 1);
          }
        }
        if (nextOrderIndex == null) {
          Log.i('player', 'end of queue, nothing more to play');
          return;
        }
      }

      var targetIndex = nextOrderIndex;
      var skipped = 0;
      final skippedTitles = <String>[];
      while (skipped < 5 && _isKnownUnplayable(targetIndex)) {
        final following = _normalizeOrderIndex(
          targetIndex + 1,
          wrapAround: repeatMode == PlayerRepeatMode.all,
        );
        if (following == null) break;
        Log.w('player', 'skipping a song that is not available on YouTube');
        skippedTitles.add(_titleAtOrderIndex(targetIndex));
        targetIndex = following;
        skipped++;
      }
      if (skippedTitles.isNotEmpty) {
        _postNotice(
          skippedTitles.length == 1
              ? '"${skippedTitles.first}" isn\'t available on YouTube - skipped.'
              : '${skippedTitles.length} songs aren\'t available on YouTube - '
                    'skipped.',
        );
      }

      _currentOrderIndex = targetIndex;
      _refreshQueueWindow();
      notifyListeners();

      _lastLoadFailed = false;
      await _playBySourceIndex(_playOrder[targetIndex], startAt: startAt);
      if (_lastLoadFailed) {
        _consecutiveLoadFailures++;
        final failedTitle = songName;
        if (_consecutiveLoadFailures < 3) {
          _postNotice(
            '"$failedTitle" couldn\'t be played - trying the next song.',
          );
          Log.w(
            'player',
            'song could not be played, trying the next one '
                '($_consecutiveLoadFailures/3)',
          );
          await _localPlayNext();
          return;
        }
        Log.e('player', 'three songs in a row could not be played, stopping');
        _consecutiveLoadFailures = 0;
        _postNotice(
          'Several songs in a row couldn\'t be played. Check your connection.',
          isError: true,
        );
        return;
      }
      _consecutiveLoadFailures = 0;
      _forceDiscordPresenceRefreshAfterTrackChange();
      unawaited(_prefetchAhead());
      _pushSessionIfHosting();
      _pushNowPlayingIfActive();
    }
  }

  Future<void> _playBySourceIndex(int sourceIndex, {Duration? startAt}) async {
    final playAtSourceIndex = _onPlaySourceIndexRequested;
    if (playAtSourceIndex != null) {
      final expectedItem =
          sourceIndex >= 0 && sourceIndex < _playlistItems.length
          ? _playlistItems[sourceIndex]
          : null;
      final expectedPath = _expectedCurrentSongPath(expectedItem);

      await playAtSourceIndex(sourceIndex);

      if (expectedPath == null || currentSongPath == expectedPath) {
        return;
      }
    }

    await _playBySourceIndexDirect(sourceIndex, startAt: startAt);
  }

  void _applyDisplayMetadata(Map<String, dynamic> item) {
    final song = (item['songName'] ?? item['title'] ?? '').toString();
    final artist = (item['artistName'] ?? item['artist'] ?? '').toString();
    if (song.isNotEmpty) setSongName(song);
    if (artist.isNotEmpty) setArtist(artist);
    setArtistId(item['artistId'] as String?);

    final durationSeconds = item['durationSeconds'] as int?;
    if (durationSeconds != null && durationSeconds > 0) {
      setDuration(Duration(seconds: durationSeconds));
    } else {
      setDuration(Duration.zero);
    }
  }

  Future<void> _playDriveTrackDirect(
    String videoId, {
    Duration? startAt,
  }) async {
    final fileId = videoId.substring(driveTrackIdPrefix.length);
    Log.i('player', 'playing Drive file "$songName"');
    await switchToLocalEngine();
    final start = startAt != null && startAt > Duration.zero ? startAt : null;
    final cached = await DriveAudioCache.cachedFile(fileId);
    if (cached != null) {
      await player.setFilePath(cached.path, start: start);
    } else {
      final headers = await GoogleDriveService.streamHeaders(fileId);
      await player.setUrl(
        GoogleDriveService.streamUri(fileId).toString(),
        headers: headers,
        start: start,
      );
    }
    if (startAt == null || startAt <= Duration.zero) {
      await player.seek(Duration.zero);
    } else {
      setProgress(startAt);
    }
    await player.play();
    setCurrentSongPath(videoId);
    setCoverImageBytes(null);
    setIsPlaying(true);
    setIsMuted(currentSliderValue == 0);
  }

  Future<void> _playBySourceIndexDirect(
    int sourceIndex, {
    Duration? startAt,
  }) async {
    if (sourceIndex < 0 || sourceIndex >= _playlistItems.length) {
      return;
    }
    _crossfadeAttemptKey = null;

    final item = _playlistItems[sourceIndex];
    if (item is! Map<String, dynamic>) {
      return;
    }

    _applyDisplayMetadata(item);

    final videoId = (item['videoId'] as String?) ?? '';
    if (videoId.startsWith(driveTrackIdPrefix)) {
      await _playDriveTrackDirect(videoId, startAt: startAt);
      return;
    }
    if (videoId.isNotEmpty) {
      setCurrentSongPath('yt:$videoId');
      await playYouTubeVideoById(videoId, startAt: startAt);
      await applyVolume(currentSliderValue);
      return;
    }

    final path = (item['path'] as String?) ?? '';
    if (path.isNotEmpty) {
      final localCover = item['coverImageBytes'] as Uint8List?;
      Log.i(
        'player',
        'playing local/Drive file "${item['songName'] ?? item['title']}"',
      );
      await switchToLocalEngine();
      await player.setFilePath(path, start: startAt);
      if (startAt == null) {
        await player.seek(Duration.zero);
      } else {
        setProgress(startAt);
      }
      await player.play();
      setCurrentSongPath(path);
      setCoverImageBytes(localCover);
      setIsPlaying(true);
      setIsMuted(currentSliderValue == 0);
    }
  }

  String? _expectedCurrentSongPath(dynamic item) {
    if (item is! Map<String, dynamic>) {
      return null;
    }

    final videoId = (item['videoId'] as String?) ?? '';
    if (videoId.startsWith(driveTrackIdPrefix)) {
      return videoId;
    }
    if (videoId.isNotEmpty) {
      return 'yt:$videoId';
    }

    final path = (item['path'] as String?) ?? '';
    if (path.isNotEmpty) {
      return path;
    }

    return null;
  }

  Future<void> seekTo(Duration value) async {
    if (_isRemoteControlling) return;
    _crossfade.cancel();
    _exitListenAlongIfActive();
    final clamped = _clampToTrim(value);
    Log.i('player', 'seek to ${clamped.inSeconds}s');
    setProgress(clamped);
    if (_engine == PlaybackEngine.youtube) {
      await _youtubeSeek?.call(clamped);
    } else {
      await player.seek(clamped);
    }
    _scheduleDiscordPresenceSync();
  }

  Future<void> togglePlayPause() async {
    _crossfade.cancel();
    _exitListenAlongIfActive();
    if (_isRemoteControlling) {
      await PlaybackSessionSyncService.sendCommand(
        isPlaying ? RemoteCommandType.pause : RemoteCommandType.play,
      );
      return;
    }
    await _localTogglePlayPause();
  }

  Future<void> _localTogglePlayPause() async {
    Log.i('player', isPlaying ? 'pause pressed' : 'play pressed');
    if (_engine == PlaybackEngine.youtube) {
      if (isPlaying) {
        await _youtubePause?.call();
        setIsPlaying(false);
      } else {
        await _youtubePlay?.call();
        setIsPlaying(true);
      }
      _pushSessionIfHosting();
      _pushNowPlayingIfActive();
      return;
    }

    if (isPlaying) {
      await player.pause();
    } else {
      await player.play();
    }
    _pushSessionIfHosting();
    _pushNowPlayingIfActive();
  }

  void toggleShuffle() {
    if (_isRemoteControlling) return;
    _exitListenAlongIfActive();
    isShuffled = !isShuffled;
    Log.i('player', 'shuffle ${isShuffled ? 'on' : 'off'}');
    if (_playlistItems.isNotEmpty) {
      final fallbackSourceIndex =
          _playOrder.isNotEmpty && _currentOrderIndex >= 0
          ? _playOrder[_currentOrderIndex]
          : 0;
      final sourceIndex = _sourceIndexFromCurrentPath() ?? fallbackSourceIndex;
      _rebuildPlayOrder(startIndex: sourceIndex);
      _currentOrderIndex = 0;
      _refreshQueueWindow();
      unawaited(_prefetchAhead());
    }
    notifyListeners();
    _persistQueueState();
  }

  void cycleRepeatMode() {
    if (_isRemoteControlling) return;
    _exitListenAlongIfActive();
    if (_repeatCountTotal != null) {
      _endRepeatCount('repeat button');
      notifyListeners();
      _persistQueueState();
      return;
    }
    repeatMode = PlayerRepeatMode
        .values[(repeatMode.index + 1) % PlayerRepeatMode.values.length];
    Log.i('player', 'repeat ${repeatMode.name}');
    if (_playlistItems.isNotEmpty) {
      _refreshQueueWindow();
    }
    notifyListeners();
    _persistQueueState();
  }

  int? _sourceIndexFromCurrentPath() {
    final currentPath = currentSongPath;
    if (currentPath == null || currentPath.isEmpty) {
      return null;
    }

    for (var i = 0; i < _playlistItems.length; i++) {
      final item = _playlistItems[i];
      if (item is Map<String, dynamic>) {
        final path = item['path'] as String?;
        final videoId = item['videoId'] as String?;
        if (path != null && path == currentPath) return i;
        if (videoId != null && 'yt:$videoId' == currentPath) return i;
      }
    }

    return null;
  }

  void _rebuildPlayOrder({required int startIndex}) {
    final count = _playlistItems.length;
    if (count == 0) {
      _playOrder = [];
      return;
    }

    final safeStart = startIndex.clamp(0, count - 1);
    final allIndices = List<int>.generate(count, (index) => index);

    if (!isShuffled) {
      _playOrder = <int>[
        ...allIndices.skip(safeStart),
        ...allIndices.take(safeStart),
      ];
      return;
    }

    allIndices.remove(safeStart);
    allIndices.shuffle(Random());
    _playOrder = <int>[safeStart, ...allIndices];
  }

  int? _normalizeOrderIndex(int rawIndex, {bool wrapAround = false}) {
    if (_playOrder.isEmpty) return null;

    if (wrapAround) {
      final length = _playOrder.length;
      return ((rawIndex % length) + length) % length;
    }

    if (rawIndex < 0 || rawIndex >= _playOrder.length) {
      return null;
    }
    return rawIndex;
  }

  void _refreshQueueWindow() {
    if (_playOrder.isEmpty || _currentOrderIndex < 0) {
      queue = [];
      return;
    }

    final updatedQueue = <dynamic>[];
    final endOffset = _queueDisplayAheadCount;
    for (var offset = 0; offset <= endOffset; offset++) {
      final orderIndex = _normalizeOrderIndex(_currentOrderIndex + offset);
      if (orderIndex == null) break;
      final sourceIndex = _playOrder[orderIndex];
      updatedQueue.add(_playlistItems[sourceIndex]);
    }
    queue = updatedQueue;
  }

  Future<void> _prefetchAhead() async {
    final prefetchQueueItem = _onPrefetchQueueItem;
    final upcoming = <dynamic>[
      for (var offset = 1; offset < queue.length; offset++) queue[offset],
    ];
    if (repeatMode == PlayerRepeatMode.all &&
        upcoming.length < _queueAheadCount &&
        _playOrder.length > 1 &&
        _currentOrderIndex >= 0) {
      final remainingInOrder = _playOrder.length - 1 - _currentOrderIndex;
      if (upcoming.length >= remainingInOrder) {
        for (
          var orderIndex = 0;
          orderIndex < _currentOrderIndex && upcoming.length < _queueAheadCount;
          orderIndex++
        ) {
          final sourceIndex = _playOrder[orderIndex];
          if (sourceIndex < 0 || sourceIndex >= _playlistItems.length) continue;
          upcoming.add(_playlistItems[sourceIndex]);
        }
      }
    }
    if (upcoming.isEmpty) {
      return;
    }

    final maxAhead = min(_queueAheadCount, upcoming.length);
    for (var offset = 0; offset < maxAhead; offset++) {
      final item = upcoming[offset];
      if (prefetchQueueItem != null) {
        await prefetchQueueItem(item);
        continue;
      }

      if (item is! Map<String, dynamic>) {
        continue;
      }

      final videoId = (item['videoId'] as String?) ?? '';
      if (videoId.isEmpty) {
        continue;
      }

      await prefetchYouTubeVideoById(videoId);
    }
  }

  Timer? _volumeCommandThrottle;
  double? _pendingVolumeCommandValue;

  Future<void> applyVolume(double sliderValue) async {
    if (_isRemoteControlling) {
      _sendVolumeCommandThrottled((sliderValue.clamp(0, 100) / 100).toDouble());
      return;
    }
    await _localApplyVolume(sliderValue);
  }

  void _sendVolumeCommandThrottled(double value) {
    _pendingVolumeCommandValue = value;
    if (_volumeCommandThrottle != null) return;
    PlaybackSessionSyncService.sendCommand(
      RemoteCommandType.setVolume,
      value: value,
    );
    _volumeCommandThrottle = Timer(const Duration(milliseconds: 150), () {
      _volumeCommandThrottle = null;
      final pending = _pendingVolumeCommandValue;
      if (pending != null) {
        _pendingVolumeCommandValue = null;
        _sendVolumeCommandThrottled(pending);
      }
    });
  }

  Timer? _volumeSettledTimer;

  Future<void> _localApplyVolume(double sliderValue) async {
    if (currentSliderValue != sliderValue || isMuted != (sliderValue == 0)) {
      currentSliderValue = sliderValue;
      isMuted = sliderValue == 0;
      notifyListeners();
    }
    _volumeSettledTimer?.cancel();
    _volumeSettledTimer = Timer(
      const Duration(milliseconds: 400),
      _saveSettledVolume,
    );
    final effectivePercent = _sliderToOutputVolumePercent(sliderValue);
    if (_engine == PlaybackEngine.youtube) {
      await _youtubeSetVolume?.call(effectivePercent);
      return;
    }
    await player.setVolume(effectivePercent / 100);
  }

  void _saveSettledVolume() {
    unawaited(PlaybackStateService.saveVolume(effectiveVolumePercent));
    _pushSessionIfHosting();
  }

  void setArtist(String artist) {
    artistName = artist;
    notifyListeners();
    _scheduleDiscordPresenceSync();
  }

  void setArtistId(String? artistId) {
    currentArtistId = artistId;
    notifyListeners();
  }

  void setSongName(String name) {
    songName = name;
    notifyListeners();
    _scheduleDiscordPresenceSync();
  }

  void setCurrentSongPath(String? path) {
    needsResumeLoad = false;
    _finalizeActivePlay();
    if (path != null && path.trim().isNotEmpty) _beginActivePlay(path);
    currentSongPath = path;
    _completionHandledForCurrentTrack = false;
    notifyListeners();
    _scheduleDiscordPresenceSync(allowReconnect: true);
    unawaited(_persistLastPlayedSong());
    _persistQueueState();
  }

  void setCoverImageBytes(Uint8List? bytes) {
    coverImageBytes = bytes;
    notifyListeners();
  }

  void setProgress(Duration value) {
    if (isSeeking) return;
    progress = value;
    _trackActiveProgress(value);
    notifyListeners();
  }

  void startSeeking(Duration value) {
    isSeeking = true;
    seekPreview = value;
    notifyListeners();
  }

  void updateSeekPreview(Duration value) {
    seekPreview = value;
    notifyListeners();
  }

  void endSeeking(Duration value) {
    isSeeking = false;
    progress = value;
    seekPreview = value;
    notifyListeners();
    _scheduleDiscordPresenceSync();
    _persistQueueState();
  }

  void setDuration(Duration? value) {
    duration = value;
    _trackActiveDuration(value);
    notifyListeners();
    _scheduleDiscordPresenceSync();
  }

  void _maybeCacheDriveDuration(Duration? liveDuration) {
    if (liveDuration == null || liveDuration <= Duration.zero) return;
    final path = currentSongPath;
    if (path == null || !path.startsWith(driveTrackIdPrefix)) return;
    final fileId = path.substring(driveTrackIdPrefix.length);
    if (fileId.isEmpty) return;
    unawaited(DriveDurationCacheService.setDuration(fileId, liveDuration));
  }

  void setIsPlaying(bool value) {
    isPlaying = value;
    notifyListeners();
    _scheduleDiscordPresenceSync();
    if (!value) _persistQueueState();
  }

  void setIsMuted(bool value) {
    isMuted = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _finalizeActivePlay();
    _crossfade.dispose();
    _discordPresenceTimer?.cancel();
    _positionSubscription?.cancel();
    _playerStateSubscription?.cancel();
    _durationSubscription?.cancel();
    _completedSubscription?.cancel();
    _remoteSessionSub?.cancel();
    _incomingCommandsSub?.cancel();
    _sessionHeartbeat?.cancel();
    _positionAutosaveTimer?.cancel();
    _volumeCommandThrottle?.cancel();
    if (_volumeSettledTimer?.isActive ?? false) {
      _volumeSettledTimer?.cancel();
      unawaited(PlaybackStateService.saveVolume(effectiveVolumePercent));
    }
    _sleepTimer?.cancel();
    _listenAlongSub?.cancel();
    _nowPlayingHeartbeat?.cancel();
    unawaited(ListenAlongService.clearNowPlaying());
    unawaited(_discordRpc?.clearPresence());
    unawaited(_discordRpc?.dispose());
    super.dispose();
  }
}

String _describeItem(dynamic item) {
  if (item is! Map) return 'unknown item';
  final title = (item['songName'] ?? item['title'] ?? 'Unknown').toString();
  final id = (item['videoId'] as String?)?.isNotEmpty == true
      ? item['videoId']
      : ((item['path'] as String?)?.isNotEmpty == true ? 'file' : '?');
  return '"$title" [$id]';
}
