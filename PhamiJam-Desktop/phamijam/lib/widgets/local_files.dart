import 'dart:async';
import 'package:phamijam/widgets/loading_skeletons.dart';
import 'package:phamijam/widgets/motion.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_context_menu/flutter_context_menu.dart';
import 'package:phamijam/components/add_to_playlist_dialog.dart';
import 'package:phamijam/components/audio_player.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/pages/connect_drive_folder_page.dart';
import 'package:phamijam/providers/liked_songs_provider.dart';
import 'package:phamijam/services/google_drive_service.dart';
import 'package:provider/provider.dart';
import 'package:phamijam/services/log_service.dart';

enum _LocalFilesSource { thisComputer, googleDrive }

class LocalFilesPage extends StatefulWidget {
  const LocalFilesPage({super.key});

  @override
  State<LocalFilesPage> createState() => _LocalFilesPageState();
}

class _LocalFilesPageState extends State<LocalFilesPage> {
  static bool _hasScannedOnce = false;
  static String? _selectedFolderPath;
  static String? _cachedFolderPath;
  static List<String> _cachedArtistNames = [];
  static List<String> _cachedSongNames = [];
  static List<String> _cachedSongPaths = [];
  static List<Uint8List?> _cachedCoverImages = [];
  static List<int> _cachedSongDurations = [];

  bool _didInitialDependencySetup = false;
  bool _isLoadingPlaylists = false;
  final String _localFilesTitle = 'Local Files';

  List<String> artistName = [];
  List<String> songName = [];
  List<String> songPaths = [];
  List<Uint8List?> coverImages = [];
  List<int> songDurations = [];
  String _songSearchQuery = '';
  late final TextEditingController _songSearchController;
  late final PlaybackModel _playback;

  _LocalFilesSource _source = _LocalFilesSource.thisComputer;
  List<Map<String, dynamic>> _driveSongs = [];
  bool _isLoadingDriveSongs = false;
  bool _hasConnectedDriveFolder = false;
  String? _driveError;

  List<int> get _filteredSongIndices {
    final query = _songSearchQuery.trim().toLowerCase();
    if (query.isEmpty) {
      return List<int>.generate(songName.length, (index) => index);
    }

    final filtered = <int>[];
    for (var index = 0; index < songName.length; index++) {
      final song = songName[index].toLowerCase();
      final artist = index < artistName.length
          ? artistName[index].toLowerCase()
          : '';
      if (song.contains(query) || artist.contains(query)) {
        filtered.add(index);
      }
    }
    return filtered;
  }

  List<int> get _filteredDriveSongIndices {
    final query = _songSearchQuery.trim().toLowerCase();
    if (query.isEmpty) {
      return List<int>.generate(_driveSongs.length, (index) => index);
    }

    final filtered = <int>[];
    for (var index = 0; index < _driveSongs.length; index++) {
      final title = ((_driveSongs[index]['title'] as String?) ?? '')
          .toLowerCase();
      final artist = ((_driveSongs[index]['artist'] as String?) ?? '')
          .toLowerCase();
      if (title.contains(query) || artist.contains(query)) {
        filtered.add(index);
      }
    }
    return filtered;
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

  Widget _buildMetadataRow() {
    final colorScheme = Theme.of(context).colorScheme;
    final songCountLabel = songName.length.toString();
    final totalDurationSeconds = songDurations.fold<int>(
      0,
      (sum, seconds) => sum + seconds,
    );
    final durationLabel = _formatDuration(totalDurationSeconds);

    return Wrap(
      spacing: 16,
      runSpacing: 8,
      children: [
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInitialDependencySetup) return;
    _didInitialDependencySetup = true;

    if (_hasScannedOnce && _cachedFolderPath == _selectedFolderPath) {
      setState(() {
        artistName = List<String>.from(_cachedArtistNames);
        songName = List<String>.from(_cachedSongNames);
        songPaths = List<String>.from(_cachedSongPaths);
        coverImages = List<Uint8List?>.from(_cachedCoverImages);
        songDurations = List<int>.from(_cachedSongDurations);
      });
      return;
    }

    _scanFilesPressed(forceRescan: true);
  }

  Directory? _resolveMusicDirectory() {
    if (_selectedFolderPath != null && _selectedFolderPath!.isNotEmpty) {
      return Directory(_selectedFolderPath!);
    }

    if (Platform.isWindows) {
      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile != null) {
        return Directory('$userProfile\\Music');
      }
    } else if (Platform.isMacOS || Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home != null) {
        return Directory('$home/Music');
      }
    }

    return null;
  }

  Uint8List? _pickPreferredCover(List<Picture> pictures) {
    if (pictures.isEmpty) return null;
    for (final picture in pictures) {
      if (picture.pictureType == PictureType.coverFront) {
        return picture.bytes;
      }
    }
    return pictures.first.bytes;
  }

  Future<void> _scanFilesPressed({bool forceRescan = false}) async {
    if (!forceRescan &&
        _hasScannedOnce &&
        _cachedFolderPath == _selectedFolderPath) {
      if (!mounted) return;
      setState(() {
        songName = List<String>.from(_cachedSongNames);
        artistName = List<String>.from(_cachedArtistNames);
        songPaths = List<String>.from(_cachedSongPaths);
        coverImages = List<Uint8List?>.from(_cachedCoverImages);
        songDurations = List<int>.from(_cachedSongDurations);
      });
      return;
    }

    final musicDir = _resolveMusicDirectory();

    if (!mounted) return;
    setState(() {
      _isLoadingPlaylists = true;
    });

    if (musicDir == null || !await musicDir.exists()) {
      if (!mounted) return;
      setState(() {
        songName = [];
        artistName = [];
        songPaths = [];
        coverImages = [];
        songDurations = [];
        _isLoadingPlaylists = false;
      });

      _cachedSongNames = [];
      _cachedArtistNames = [];
      _cachedSongPaths = [];
      _cachedCoverImages = [];
      _cachedSongDurations = [];
      _cachedFolderPath = _selectedFolderPath;
      _hasScannedOnce = true;
      debugPrint('Music directory not found');
      return;
    }

    final List<File> mp3Files = [];
    try {
      for (final entity in musicDir.listSync(recursive: true)) {
        if (entity is File && entity.path.toLowerCase().endsWith('.mp3')) {
          mp3Files.add(entity);
        }
      }
    } catch (e) {
      Log.e('localfiles', 'scan files pressed failed', e);
      debugPrint('Failed to list files: $e');
    }

    final List<String> foundSongNames = [];
    final List<String> foundArtistNames = [];
    final List<String> foundSongPaths = [];
    final List<Uint8List?> foundCoverImages = [];
    final List<int> foundSongDurations = [];

    for (final file in mp3Files) {
      String currentTitle = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : file.path.split(Platform.pathSeparator).last;
      String currentArtist = 'Unknown Artist';
      Uint8List? currentCover;
      int currentDurationSeconds = 0;

      try {
        final metadata = readMetadata(file, getImage: true);
        if (metadata.title != null && metadata.title!.trim().isNotEmpty) {
          currentTitle = metadata.title!;
        }
        if (metadata.artist != null && metadata.artist!.trim().isNotEmpty) {
          currentArtist = metadata.artist!;
        }
        currentCover = _pickPreferredCover(metadata.pictures);
        currentDurationSeconds = metadata.duration?.inSeconds ?? 0;
      } catch (error) {
        Log.w('localfiles', 'scan files pressed failed', error);
      }

      foundSongNames.add(currentTitle);
      foundArtistNames.add(currentArtist);
      foundSongPaths.add(file.path);
      foundCoverImages.add(currentCover);
      foundSongDurations.add(currentDurationSeconds);
    }

    if (!mounted) return;

    setState(() {
      songName = foundSongNames;
      artistName = foundArtistNames;
      songPaths = foundSongPaths;
      coverImages = foundCoverImages;
      songDurations = foundSongDurations;
      _isLoadingPlaylists = false;
    });

    _cachedSongNames = List<String>.from(foundSongNames);
    _cachedArtistNames = List<String>.from(foundArtistNames);
    _cachedSongPaths = List<String>.from(foundSongPaths);
    _cachedCoverImages = List<Uint8List?>.from(foundCoverImages);
    _cachedSongDurations = List<int>.from(foundSongDurations);
    _cachedFolderPath = _selectedFolderPath;
    _hasScannedOnce = true;

    debugPrint('Found ${songName.length} songs in local files folder');
  }

  Future<void> _refreshSongs() async {
    await _scanFilesPressed(forceRescan: true);
  }

  Future<void> _chooseLocation() async {
    final selectedPath = await FilePicker.getDirectoryPath(
      dialogTitle: 'Choose music folder',
    );

    if (!mounted || selectedPath == null || selectedPath.isEmpty) return;

    setState(() {
      _selectedFolderPath = selectedPath;
    });

    await _scanFilesPressed(forceRescan: true);
  }

  Future<void> _play({int? index, bool syncQueue = true}) async {
    final playback = _playback;
    final playIndex = index ?? 0;

    if (songPaths.isEmpty || playIndex >= songPaths.length) return;

    final songPath = songPaths[playIndex];
    final file = File(songPath);

    if (!await file.exists()) {
      debugPrint('File not found: $songPath');
      return;
    }

    await playback.switchToLocalEngine();
    playback.setDuration(Duration.zero);
    await player.setFilePath(file.path);
    await player.seek(Duration.zero);
    await player.play();

    playback.setArtist(artistName.isNotEmpty ? artistName[playIndex] : '');
    playback.setArtistId(null);
    playback.setSongName(songName.isNotEmpty ? songName[playIndex] : '');
    playback.setCurrentSongPath(songPath);
    playback.setCoverImageBytes(
      playIndex < coverImages.length ? coverImages[playIndex] : null,
    );
    playback.setIsPlaying(true);
    playback.setIsMuted(false);

    if (syncQueue) {
      final queueItems = List<Map<String, dynamic>>.generate(songPaths.length, (
        itemIndex,
      ) {
        return <String, dynamic>{
          'songName': itemIndex < songName.length ? songName[itemIndex] : '',
          'artistName': itemIndex < artistName.length
              ? artistName[itemIndex]
              : '',
          'path': songPaths[itemIndex],
          'coverImageBytes': itemIndex < coverImages.length
              ? coverImages[itemIndex]
              : null,
          'durationSeconds': itemIndex < songDurations.length
              ? songDurations[itemIndex]
              : 0,
        };
      });
      playback.setPlaylistQueue(queueItems, startIndex: playIndex);
      playback.setQueueHandlers(
        playAtSourceIndex: (sourceIndex) async {
          await _play(index: sourceIndex, syncQueue: false);
        },
      );
    } else {
      playback.markCurrentSourceIndex(playIndex);
    }
  }

  void _addLocalSongToQueue(int index) {
    if (index < 0 || index >= songPaths.length) {
      return;
    }

    final queueItem = <String, dynamic>{
      'songName': index < songName.length ? songName[index] : '',
      'artistName': index < artistName.length ? artistName[index] : '',
      'path': songPaths[index],
      'coverImageBytes': index < coverImages.length ? coverImages[index] : null,
      'durationSeconds': index < songDurations.length
          ? songDurations[index]
          : 0,
    };

    _playback.addToQueue(queueItem);
    if (!mounted) return;
    AppFlushbar.info(context, '"${queueItem['songName']}" will play next.');
  }

  void _appendLocalSongToQueue(int index) {
    if (index < 0 || index >= songPaths.length) {
      return;
    }

    final queueItem = <String, dynamic>{
      'songName': index < songName.length ? songName[index] : '',
      'artistName': index < artistName.length ? artistName[index] : '',
      'path': songPaths[index],
      'coverImageBytes': index < coverImages.length ? coverImages[index] : null,
      'durationSeconds': index < songDurations.length
          ? songDurations[index]
          : 0,
    };

    _playback.appendToQueue(queueItem);
    if (!mounted) return;
    AppFlushbar.info(context, '"${queueItem['songName']}" added to queue.');
  }

  Future<void> _refreshDriveSongs() async {
    setState(() => _isLoadingDriveSongs = true);
    try {
      final songs = await GoogleDriveService.listAudioFiles();
      if (!mounted) return;
      setState(() {
        _hasConnectedDriveFolder = songs != null;
        _driveSongs = songs ?? [];
        _isLoadingDriveSongs = false;
        _driveError = null;
      });
    } catch (error) {
      Log.e('localfiles', 'refresh drive songs failed', error);
      if (!mounted) return;
      setState(() {
        _isLoadingDriveSongs = false;
        _driveError = "Couldn't load your Google Drive folder: $error";
      });
    }
  }

  Future<void> _connectDriveFolder() async {
    final connected = await showConnectDriveFolderDialog(context);
    if (connected == true) {
      await _refreshDriveSongs();
    }
  }

  Future<void> _playDriveSong({int? index, bool syncQueue = true}) async {
    final playback = _playback;
    final playIndex = index ?? 0;
    if (_driveSongs.isEmpty || playIndex >= _driveSongs.length) return;

    final song = _driveSongs[playIndex];
    final videoId = (song['videoId'] as String?) ?? '';
    final fileId = videoId.startsWith(driveTrackIdPrefix)
        ? videoId.substring(driveTrackIdPrefix.length)
        : '';
    if (fileId.isEmpty) return;

    await playback.switchToLocalEngine();
    playback.setDuration(Duration.zero);
    final headers = await GoogleDriveService.streamHeaders(fileId);
    await player.setUrl(
      GoogleDriveService.streamUri(fileId).toString(),
      headers: headers,
    );
    await player.seek(Duration.zero);
    await player.play();

    playback.setArtist((song['artist'] as String?) ?? '');
    playback.setArtistId(null);
    playback.setSongName((song['title'] as String?) ?? '');
    playback.setCurrentSongPath(videoId);
    playback.setCoverImageBytes(null);
    final durationSeconds = (song['durationSeconds'] as int?) ?? 0;
    playback.setDuration(
      durationSeconds > 0 ? Duration(seconds: durationSeconds) : Duration.zero,
    );
    playback.setIsPlaying(true);
    playback.setIsMuted(false);

    if (syncQueue) {
      playback.setPlaylistQueue(_driveSongs, startIndex: playIndex);
      playback.setQueueHandlers(
        playAtSourceIndex: (sourceIndex) async {
          await _playDriveSong(index: sourceIndex, syncQueue: false);
        },
      );
    } else {
      playback.markCurrentSourceIndex(playIndex);
    }
  }

  void _addDriveSongToQueue(int index) {
    if (index < 0 || index >= _driveSongs.length) return;
    _playback.addToQueue(_driveSongs[index]);
    if (!mounted) return;
    AppFlushbar.info(
      context,
      '"${_driveSongs[index]['title']}" will play next.',
    );
  }

  void _appendDriveSongToQueue(int index) {
    if (index < 0 || index >= _driveSongs.length) return;
    _playback.appendToQueue(_driveSongs[index]);
    if (!mounted) return;
    AppFlushbar.info(
      context,
      '"${_driveSongs[index]['title']}" added to queue.',
    );
  }

  @override
  void initState() {
    super.initState();
    _songSearchController = TextEditingController();
    _playback = context.read<PlaybackModel>();
    unawaited(_refreshDriveSongs());
  }

  @override
  void dispose() {
    _songSearchController.dispose();
    super.dispose();
  }

  Widget _buildLocalFilesContent() {
    final colorScheme = Theme.of(context).colorScheme;
    final currentSongPath = context.select<PlaybackModel, String?>(
      (playback) => playback.currentSongPath,
    );

    if (_isLoadingPlaylists) {
      return const TrackListSkeleton(
        count: 10,
        scrollable: true,
        padding: EdgeInsets.all(16),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _localFilesTitle,
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 16),
            SegmentedButton<_LocalFilesSource>(
              segments: const [
                ButtonSegment(
                  value: _LocalFilesSource.thisComputer,
                  label: Text('This computer'),
                  icon: Icon(Icons.computer_rounded),
                ),
                ButtonSegment(
                  value: _LocalFilesSource.googleDrive,
                  label: Text('Google Drive'),
                  icon: Icon(Icons.add_to_drive_rounded),
                ),
              ],
              selected: {_source},
              onSelectionChanged: (selection) =>
                  setState(() => _source = selection.first),
            ),
            const SizedBox(width: 16),
            ElevatedButton.icon(
              onPressed: _source == _LocalFilesSource.thisComputer
                  ? _refreshSongs
                  : _refreshDriveSongs,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Refresh'),
              style: ElevatedButton.styleFrom(foregroundColor: Colors.white),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_source == _LocalFilesSource.thisComputer)
          Row(
            children: [
              ElevatedButton.icon(
                onPressed: _chooseLocation,
                icon: const Icon(Icons.folder_open_rounded),
                label: const Text('Choose Location'),
                style: ElevatedButton.styleFrom(foregroundColor: Colors.white),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  _selectedFolderPath ?? 'No folder selected',
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              _buildMetadataRow(),
            ],
          )
        else
          Row(
            children: [
              ElevatedButton.icon(
                onPressed: _connectDriveFolder,
                icon: const Icon(Icons.add_to_drive_rounded),
                label: Text(
                  _hasConnectedDriveFolder
                      ? 'Reconnect folder'
                      : 'Connect "PhamiJam" folder',
                ),
                style: ElevatedButton.styleFrom(foregroundColor: Colors.white),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  _hasConnectedDriveFolder
                      ? '${_driveSongs.length} songs in your Drive folder'
                      : 'Not connected yet',
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        const SizedBox(height: 10),
        TextField(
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
        const SizedBox(height: 10),
        Expanded(
          child: _source == _LocalFilesSource.thisComputer
              ? _buildThisComputerList(colorScheme, currentSongPath)
              : _buildDriveList(colorScheme, currentSongPath),
        ),
      ],
    );
  }

  Widget _buildThisComputerList(
    ColorScheme colorScheme,
    String? currentSongPath,
  ) {
    if (songName.isEmpty) {
      return Center(
        child: Text(
          'No local .mp3 files found',
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      );
    }
    if (_filteredSongIndices.isEmpty) {
      return Center(
        child: Text(
          'No songs match your search.',
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      );
    }
    return ListView.builder(
      itemCount: _filteredSongIndices.length,
      itemBuilder: (context, index) {
        final sourceIndex = _filteredSongIndices[index];
        final artist = artistName[sourceIndex];
        final song = songName[sourceIndex];
        final coverBytes = sourceIndex < coverImages.length
            ? coverImages[sourceIndex]
            : null;
        final durationSeconds = sourceIndex < songDurations.length
            ? songDurations[sourceIndex]
            : 0;
        final songDurationLabel = _formatDuration(durationSeconds);

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: ContextMenuRegion<String>(
            contextMenu: ContextMenu(
              borderRadius: BorderRadius.circular(12),
              entries: [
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
                MenuItem<String>(
                  value: 'add_to_playlist',
                  icon: const Icon(Icons.playlist_add_rounded),
                  label: const Text('Add to playlist'),
                ),
              ],
            ),
            onItemSelected: (value) {
              if (value == 'play_next') {
                _addLocalSongToQueue(sourceIndex);
              } else if (value == 'add_to_queue') {
                _appendLocalSongToQueue(sourceIndex);
              } else if (value == 'add_to_playlist') {
                showAddSongsToPlaylistDialog(
                  context,
                  songs: [
                    {
                      'path': songPaths[sourceIndex],
                      'title': song,
                      'artist': artist,
                      'durationSeconds': durationSeconds,
                    },
                  ],
                );
              }
            },
            child: Container(
              decoration: BoxDecoration(
                color: currentSongPath == songPaths[sourceIndex]
                    ? colorScheme.surfaceContainerHigh
                    : colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: ListTile(
                  leading: coverBytes != null && coverBytes.isNotEmpty
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.memory(
                            coverBytes,
                            width: 56,
                            height: 56,
                            cacheWidth: 112,
                            cacheHeight: 112,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Icon(
                              Icons.music_note_rounded,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        )
                      : Icon(
                          Icons.music_note_rounded,
                          color: colorScheme.onSurface,
                        ),
                  title: Text(
                    song,
                    style: TextStyle(color: colorScheme.onSurface),
                  ),
                  subtitle: Text(
                    artist,
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                  trailing: Text(
                    songDurationLabel,
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                  onTap: () => _play(index: sourceIndex),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDriveList(ColorScheme colorScheme, String? currentSongPath) {
    if (_isLoadingDriveSongs) {
      return const TrackListSkeleton(
        count: 10,
        scrollable: true,
        padding: EdgeInsets.all(16),
      );
    }
    if (_driveError != null) {
      return Center(
        child: Text(
          _driveError!,
          textAlign: TextAlign.center,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      );
    }
    if (!_hasConnectedDriveFolder) {
      return Center(
        child: Text(
          'Connect a Google Drive folder named "PhamiJam" to play songs '
          'you keep there.',
          textAlign: TextAlign.center,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      );
    }
    if (_driveSongs.isEmpty) {
      return Center(
        child: Text(
          'No songs found in your "PhamiJam" Drive folder yet.',
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      );
    }
    if (_filteredDriveSongIndices.isEmpty) {
      return Center(
        child: Text(
          'No songs match your search.',
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      );
    }
    return ListView.builder(
      itemCount: _filteredDriveSongIndices.length,
      itemBuilder: (context, index) {
        final sourceIndex = _filteredDriveSongIndices[index];
        final song = _driveSongs[sourceIndex];
        final title = (song['title'] as String?) ?? 'Unknown song';
        final artist = (song['artist'] as String?) ?? 'Unknown artist';
        final videoId = (song['videoId'] as String?) ?? '';
        final durationSeconds = (song['durationSeconds'] as int?) ?? 0;
        final songDurationLabel = _formatDuration(durationSeconds);
        final isLiked = videoId.isNotEmpty
            ? context.watch<LikedSongsProvider>().isLiked(videoId)
            : false;

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: ContextMenuRegion<String>(
            contextMenu: ContextMenu(
              borderRadius: BorderRadius.circular(12),
              entries: [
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
                MenuItem<String>(
                  value: 'add_to_playlist',
                  icon: const Icon(Icons.playlist_add_rounded),
                  label: const Text('Add to playlist'),
                ),
              ],
            ),
            onItemSelected: (value) {
              if (value == 'play_next') {
                _addDriveSongToQueue(sourceIndex);
              } else if (value == 'add_to_queue') {
                _appendDriveSongToQueue(sourceIndex);
              } else if (value == 'add_to_playlist') {
                showAddSongsToPlaylistDialog(context, songs: [song]);
              }
            },
            child: Container(
              decoration: BoxDecoration(
                color: currentSongPath == videoId
                    ? colorScheme.surfaceContainerHigh
                    : colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: ListTile(
                  leading: Icon(
                    Icons.music_note_rounded,
                    color: colorScheme.onSurface,
                  ),
                  title: Text(
                    title,
                    style: TextStyle(color: colorScheme.onSurface),
                  ),
                  subtitle: Text(
                    artist,
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        songDurationLabel,
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                      if (videoId.isNotEmpty)
                        IconButton(
                          onPressed: () => context
                              .read<LikedSongsProvider>()
                              .toggleLike(song),
                          icon: PopOnChange(
                            trigger: isLiked,
                            child: Icon(
                              isLiked
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: colorScheme.onSurface,
                              size: 20,
                            ),
                          ),
                          splashRadius: 18,
                        ),
                    ],
                  ),
                  onTap: () => _playDriveSong(index: sourceIndex),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: _buildLocalFilesContent(),
    );
  }
}
