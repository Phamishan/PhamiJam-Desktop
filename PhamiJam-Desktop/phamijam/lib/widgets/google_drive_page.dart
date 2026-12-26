import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_context_menu/flutter_context_menu.dart';
import 'package:phamijam/components/add_to_playlist_dialog.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/components/audio_player.dart';
import 'package:phamijam/components/edit_drive_song_dialog.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/pages/connect_drive_folder_page.dart';
import 'package:phamijam/providers/liked_songs_provider.dart';
import 'package:phamijam/services/drive_song_names.dart';
import 'package:phamijam/services/google_drive_service.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/widgets/page_header.dart';
import 'package:phamijam/widgets/floating_player_inset.dart';
import 'package:phamijam/widgets/loading_skeletons.dart';
import 'package:phamijam/widgets/motion.dart';
import 'package:provider/provider.dart';

class GoogleDrivePage extends StatefulWidget {
  const GoogleDrivePage({super.key});

  @override
  State<GoogleDrivePage> createState() => _GoogleDrivePageState();
}

class _GoogleDrivePageState extends State<GoogleDrivePage> {
  late final TextEditingController _songSearchController;
  late final PlaybackModel _playback;

  String _songSearchQuery = '';
  List<Map<String, dynamic>> _driveSongs = [];
  bool _isLoadingDriveSongs = false;
  bool _hasConnectedDriveFolder = false;
  String? _driveError;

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
    if (totalSeconds <= 0) return '';
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;

    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }

    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _songSearchController = TextEditingController();
    _playback = context.read<PlaybackModel>();
    DriveSongNames.instance.addListener(_applySongNames);
    unawaited(_refreshDriveSongs());
  }

  @override
  void dispose() {
    DriveSongNames.instance.removeListener(_applySongNames);
    _songSearchController.dispose();
    super.dispose();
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
      _fillDriveDetails();
    } catch (error) {
      Log.e('drive', 'refresh drive songs failed', error);
      if (!mounted) return;
      setState(() {
        _isLoadingDriveSongs = false;
        _driveError = "Couldn't load your Google Drive folder: $error";
      });
    }
  }

  static String _fileIdOf(Map<String, dynamic> song) =>
      ((song['videoId'] as String?) ?? '').replaceFirst(driveTrackIdPrefix, '');

  void _applySongNames() {
    if (!mounted) return;
    var changed = false;
    for (final song in _driveSongs) {
      if (!DriveSongNames.instance.renameSong(song)) continue;
      changed = true;
      if (_playback.currentSongPath == song['videoId']) {
        _playback.setSongName('${song['title']}');
        _playback.setArtist('${song['artist']}');
      }
    }
    if (changed) setState(() {});
  }

  void _fillDriveDetails() {
    final fileIds = [for (final song in _driveSongs) _fileIdOf(song)];
    if (fileIds.isEmpty) return;
    unawaited(
      GoogleDriveService.fillMissingDetails(fileIds, (fileId, duration) {
        if (!mounted) return;
        setState(() {
          for (final song in _driveSongs) {
            if (song['videoId'] == '$driveTrackIdPrefix$fileId') {
              song['durationSeconds'] = duration.inSeconds;
            }
          }
        });
      }),
    );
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

  Widget _buildHeader(ColorScheme colorScheme) {
    return Column(
      children: [
        PageHeader(
          title: 'Google Drive',
          trailing: [
            PageHeaderButton(
              icon: Icons.refresh_rounded,
              tooltip: 'Refresh',
              onPressed: _refreshDriveSongs,
            ),
          ],
        ),
        const SizedBox(height: kPageHeaderGap),
        PageSearchField(
          controller: _songSearchController,
          hintText: 'Search songs...',
          onChanged: (value) => setState(() => _songSearchQuery = value),
        ),
        const SizedBox(height: kPageSearchGap),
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
      ],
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
      padding: EdgeInsets.only(bottom: FloatingPlayerInset.of(context)),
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
                MenuItem<String>(
                  value: 'edit_names',
                  icon: const Icon(Icons.edit_rounded),
                  label: const Text('Edit artist and title'),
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
              } else if (value == 'edit_names') {
                showEditDriveSongDialog(
                  context,
                  videoId: videoId,
                  title: title,
                  artist: artist,
                );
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
    final colorScheme = Theme.of(context).colorScheme;
    final currentSongPath = context.select<PlaybackModel, String?>(
      (playback) => playback.currentSongPath,
    );

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          _buildHeader(colorScheme),
          Expanded(child: _buildDriveList(colorScheme, currentSongPath)),
        ],
      ),
    );
  }
}
