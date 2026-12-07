import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_context_menu/flutter_context_menu.dart';
import 'package:http/http.dart' as http;
import 'package:phamijam/components/add_to_playlist_dialog.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/components/edit_song_dialog.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/providers/liked_songs_provider.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/services/download_service.dart';
import 'package:phamijam/services/share_link_service.dart';
import 'package:phamijam/services/youtube_data_service.dart';
import 'package:phamijam/services/youtube_playlist_service.dart';
import 'package:provider/provider.dart';
import 'package:ytmusicapi_dart/enums.dart';
import 'package:ytmusicapi_dart/ytmusicapi_dart.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/artist_name.dart';

String _formatDurationSeconds(int seconds) {
  final minutes = seconds ~/ 60;
  final secs = seconds % 60;
  return '$minutes:${secs.toString().padLeft(2, '0')}';
}

String _compactCount(int value) {
  String trim(double v) {
    final text = v.toStringAsFixed(v >= 100 ? 0 : 1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  if (value >= 1000000000) return '${trim(value / 1000000000)}B';
  if (value >= 1000000) return '${trim(value / 1000000)}M';
  if (value >= 1000) return '${trim(value / 1000)}K';
  return '$value';
}

String? _playsLabelFromItem(Map<String, dynamic> item) {
  final views = (item['viewCount'] as num?)?.toInt();
  if (views == null || views <= 0) return null;
  return '${_compactCount(views)} plays';
}

Future<void> _attachViewCounts(List<Map<String, dynamic>> items) async {
  try {
    final ids = items
        .map((item) => (item['videoId'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return;
    final counts = await YoutubePlaylistService.fetchVideoViewCounts(
      ids,
    ).timeout(const Duration(seconds: 8));
    for (final item in items) {
      final views = counts[(item['videoId'] ?? '').toString()];
      if (views != null) item['viewCount'] = views;
    }
  } catch (error) {
    Log.w('browse', 'loading play counts failed', error);
  }
}

String? _durationLabelFromItem(Map<String, dynamic> item) {
  final seconds =
      (item['duration_seconds'] as num?)?.toInt() ??
      (item['durationSeconds'] as num?)?.toInt();
  if (seconds == null || seconds <= 0) return null;
  return _formatDurationSeconds(seconds);
}

Widget _wrapSongTileWithContextMenu({
  required BuildContext context,
  required Widget child,
  required String videoId,
  required String title,
  required String artist,
  required String thumbnailUrl,
  int durationSeconds = 0,
}) {
  return Consumer<DownloadsProvider>(
    builder: (context, downloads, _) => _songTileContextMenu(
      context: context,
      downloads: downloads,
      child: child,
      videoId: videoId,
      title: title,
      artist: artist,
      thumbnailUrl: thumbnailUrl,
      durationSeconds: durationSeconds,
    ),
  );
}

Widget _songTileContextMenu({
  required BuildContext context,
  required DownloadsProvider downloads,
  required Widget child,
  required String videoId,
  required String title,
  required String artist,
  required String thumbnailUrl,
  required int durationSeconds,
}) {
  final isDownloaded = downloads.isDownloaded(videoId);
  return ContextMenuRegion<String>(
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
          value: isDownloaded ? 'remove_download' : 'download',
          icon: Icon(
            isDownloaded ? Icons.download_done_rounded : Icons.download_rounded,
          ),
          label: Text(isDownloaded ? 'Remove download' : 'Download'),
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
      if (videoId.isEmpty) {
        AppFlushbar.error(context, 'This song is unavailable.');
        return;
      }
      if (value == 'share') {
        ShareLinkService.shareSong(context, videoId);
        return;
      }
      if (value == 'download') {
        downloads.download(
          videoId: videoId,
          songName: title,
          artistName: artist,
          durationSeconds: durationSeconds,
        );
        return;
      }
      if (value == 'remove_download') {
        downloads.remove(videoId);
        return;
      }
      if (value == 'play_next') {
        context.read<PlaybackModel>().addToQueue(<String, dynamic>{
          'title': title,
          'artist': artist,
          'videoId': videoId,
          'thumbnailUrl': thumbnailUrl,
        });
        AppFlushbar.info(context, '"$title" will play next.');
      } else if (value == 'add_to_queue') {
        context.read<PlaybackModel>().appendToQueue(<String, dynamic>{
          'title': title,
          'artist': artist,
          'videoId': videoId,
          'thumbnailUrl': thumbnailUrl,
        });
        AppFlushbar.info(context, '"$title" added to queue.');
      } else if (value == 'add_to_playlist') {
        showAddToPlaylistDialog(context, videoId: videoId, songTitle: title);
      } else if (value == 'edit_trim') {
        showEditSongDialog(
          context,
          videoId: videoId,
          title: title,
          artist: artist,
          thumbnailUrl: thumbnailUrl,
          durationSeconds: durationSeconds,
        );
      }
    },
    child: child,
  );
}

Widget _buildSearchEngineToggle(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;
  final searchEngine = context.watch<SettingsProvider>().searchEngine;
  return Align(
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
  );
}

typedef PlaySongCallback =
    Future<void> Function({
      required String videoId,
      required String title,
      required String artist,
      String thumbnailUrl,
      String artistId,
    });

typedef OpenArtistCallback = void Function(String artistId, String artistName);

typedef OpenAlbumCallback =
    void Function(
      String albumId,
      String albumTitle,
      String artistId,
      String artistName,
    );

enum _ResultFilter { all, songs, artists, albums }

class MusicSearchResultsPage extends StatefulWidget {
  const MusicSearchResultsPage({
    super.key,
    required this.query,
    required this.ytmusicFuture,
    required this.onBack,
    required this.onPlaySong,
    required this.onOpenArtist,
    required this.onOpenAlbum,
  });

  final String query;
  final Future<YTMusic> ytmusicFuture;
  final VoidCallback onBack;
  final PlaySongCallback onPlaySong;
  final OpenArtistCallback onOpenArtist;
  final OpenAlbumCallback onOpenAlbum;

  @override
  State<MusicSearchResultsPage> createState() => _MusicSearchResultsPageState();
}

class _MusicSearchResultsPageState extends State<MusicSearchResultsPage> {
  late Future<_SearchResultsData> _loadFuture;
  _ResultFilter _filter = _ResultFilter.all;

  bool _show(_ResultFilter filter) =>
      _filter == _ResultFilter.all || _filter == filter;

  Widget _buildFilterChips(_SearchResultsData data) {
    final kinds = <(_ResultFilter, String, int)>[
      (_ResultFilter.songs, 'Songs', data.songs.length),
      (_ResultFilter.artists, 'Artists', data.artists.length),
      (_ResultFilter.albums, 'Albums', data.albums.length),
    ].where((k) => k.$3 > 0).toList();
    if (kinds.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 8, top: 4, bottom: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          ChoiceChip(
            label: const Text('All'),
            selected: _filter == _ResultFilter.all,
            onSelected: (_) => setState(() => _filter = _ResultFilter.all),
          ),
          for (final kind in kinds)
            ChoiceChip(
              label: Text('${kind.$2} · ${kind.$3}'),
              selected: _filter == kind.$1,
              onSelected: (_) => setState(() => _filter = kind.$1),
            ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _loadFuture = _loadResults();
  }

  @override
  void didUpdateWidget(covariant MusicSearchResultsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _loadFuture = _loadResults();
      _filter = _ResultFilter.all;
    }
  }

  List<Map<String, dynamic>> _asMapList(List<dynamic> results) {
    return results
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<_SearchResultsData> _loadResults() async {
    final query = widget.query.trim();
    if (query.isEmpty) {
      return const _SearchResultsData();
    }

    final ytmusic = await widget.ytmusicFuture;
    final responses = await Future.wait([
      ytmusic.search(query, filter: SearchFilterType.songs, limit: 25),
      ytmusic.search(query, filter: SearchFilterType.artists, limit: 10),
      ytmusic.search(query, filter: SearchFilterType.albums, limit: 10),
    ]);

    return _SearchResultsData(
      songs: _asMapList(responses[0]),
      artists: _asMapList(responses[1]),
      albums: _asMapList(responses[2]),
    );
  }

  String _readString(dynamic value, [String fallback = '']) {
    if (value == null) return fallback;
    final text = value.toString().trim();
    return text.isEmpty ? fallback : text;
  }

  String _thumbnailUrl(Map<String, dynamic> item) {
    final direct = _readString(item['thumbnailUrl']);
    if (direct.isNotEmpty) return direct;

    final thumbnails = item['thumbnails'];
    if (thumbnails is List) {
      var bestUrl = '';
      var bestArea = -1;
      for (final thumbnail in thumbnails) {
        if (thumbnail is! Map) continue;
        final url = _readString(thumbnail['url']);
        if (url.isEmpty) continue;
        final width = (thumbnail['width'] as num?)?.toInt() ?? 0;
        final height = (thumbnail['height'] as num?)?.toInt() ?? 0;
        final area = width * height;
        if (area >= bestArea) {
          bestArea = area;
          bestUrl = url;
        }
      }
      if (bestUrl.isNotEmpty) return bestUrl;
    }

    return '';
  }

  String _songArtistName(Map<String, dynamic> item) {
    final artists = item['artists'];
    if (artists is List && artists.isNotEmpty) {
      final firstArtist = artists.first;
      if (firstArtist is Map) {
        final name = cleanArtistName(_readString(firstArtist['name']));
        if (name.isNotEmpty) return name;
      }
    }

    return cleanArtistName(_readString(item['artist'], 'Unknown artist'));
  }

  String? _songArtistId(Map<String, dynamic> item) {
    final artists = item['artists'];
    if (artists is List && artists.isNotEmpty) {
      final firstArtist = artists.first;
      if (firstArtist is Map) {
        final id = _readString(firstArtist['id']);
        if (id.isNotEmpty) return id;
      }
    }
    return null;
  }

  String? _songAlbumId(Map<String, dynamic> item) {
    final album = item['album'];
    if (album is Map) {
      final id = _readString(album['id']);
      if (id.isNotEmpty) return id;
    }
    return null;
  }

  String _songAlbumTitle(Map<String, dynamic> item) {
    final album = item['album'];
    if (album is Map) {
      final name = _readString(album['name']);
      if (name.isNotEmpty) return name;
    }
    return '';
  }

  Widget _buildCardShell({required Widget child}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }

  Widget _buildSectionTitle(String title, int count) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 10),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 8),
          Text('$count', style: TextStyle(color: colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _buildSongTile(Map<String, dynamic> item) {
    final colorScheme = Theme.of(context).colorScheme;
    final title = _readString(item['title'], 'Unknown song');
    final artistName = _songArtistName(item);
    final artistId = _songArtistId(item);
    final albumTitle = _songAlbumTitle(item);
    final albumId = _songAlbumId(item);
    final videoId = _readString(item['videoId']);
    final thumbnailUrl = _thumbnailUrl(item);
    final isLiked = videoId.isNotEmpty
        ? context.watch<LikedSongsProvider>().isLiked(videoId)
        : false;
    final durationLabel = _durationLabelFromItem(item);
    debugPrint("name$item");

    return _wrapSongTileWithContextMenu(
      context: context,
      videoId: videoId,
      title: title,
      artist: artistName,
      thumbnailUrl: thumbnailUrl,
      child: _buildCardShell(
        child: Material(
          type: MaterialType.transparency,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 6,
            ),
            leading: thumbnailUrl.isEmpty
                ? Icon(Icons.music_note_rounded, color: colorScheme.onSurface)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      thumbnailUrl,
                      width: 54,
                      height: 54,
                      cacheWidth: 108,
                      cacheHeight: 108,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.music_note_rounded,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
            title: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 4,
                children: [
                  Text(
                    'Artist:',
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                  if (artistId != null && artistId.isNotEmpty)
                    _LinkLabel(
                      label: artistName,
                      onTap: () => widget.onOpenArtist(artistId, artistName),
                    )
                  else
                    Text(
                      artistName,
                      style: TextStyle(color: colorScheme.onSurface),
                    ),
                  if (albumId != null &&
                      albumId.isNotEmpty &&
                      albumTitle.isNotEmpty) ...[
                    Text(
                      'Album:',
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
                    _LinkLabel(
                      label: albumTitle,
                      onTap: () => widget.onOpenAlbum(
                        albumId,
                        albumTitle,
                        artistId ?? '',
                        artistName,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (durationLabel != null) ...[
                  Text(
                    durationLabel,
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 4),
                ],
                if (videoId.isNotEmpty)
                  IconButton(
                    onPressed: () =>
                        context.read<LikedSongsProvider>().toggleLike({
                          'videoId': videoId,
                          'title': title,
                          'artist': artistName,
                          'thumbnailUrl': thumbnailUrl,
                          'artistId': artistId,
                        }),
                    icon: Icon(
                      isLiked
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: colorScheme.onSurface,
                      size: 20,
                    ),
                    splashRadius: 18,
                  ),
                Icon(Icons.play_arrow_rounded, color: colorScheme.onSurface),
              ],
            ),
            onTap: videoId.isEmpty
                ? null
                : () => widget.onPlaySong(
                    videoId: videoId,
                    title: title,
                    artist: artistName,
                    thumbnailUrl: thumbnailUrl,
                    artistId: artistId ?? '',
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildArtistTile(Map<String, dynamic> item) {
    final colorScheme = Theme.of(context).colorScheme;
    final title = cleanArtistName(
      _readString(item['artist'], _readString(item['title'], 'Artist')),
    );
    final browseId = _readString(item['browseId']);
    final thumbnailUrl = _thumbnailUrl(item);
    final subtitle = _readString(item['category']);

    return _buildCardShell(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        leading: thumbnailUrl.isEmpty
            ? Icon(Icons.person_rounded, color: colorScheme.onSurface)
            : ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  thumbnailUrl,
                  width: 54,
                  height: 54,
                  cacheWidth: 108,
                  cacheHeight: 108,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      Icon(Icons.person_rounded, color: colorScheme.onSurface),
                ),
              ),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitle.isEmpty ? 'Artist' : subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
        trailing: Icon(
          Icons.chevron_right_rounded,
          color: colorScheme.onSurface,
        ),
        onTap: browseId.isEmpty
            ? null
            : () => widget.onOpenArtist(browseId, title),
      ),
    );
  }

  Widget _buildAlbumTile(Map<String, dynamic> item) {
    final colorScheme = Theme.of(context).colorScheme;
    final title = _readString(item['title'], 'Album');
    final artistName = _songArtistName(item);
    final artistId = _songArtistId(item) ?? '';
    final browseId = _readString(item['browseId']);
    final thumbnailUrl = _thumbnailUrl(item);
    final year = _readString(item['year']);

    return _buildCardShell(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        leading: thumbnailUrl.isEmpty
            ? Icon(Icons.album_rounded, color: colorScheme.onSurface)
            : ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  thumbnailUrl,
                  width: 54,
                  height: 54,
                  cacheWidth: 108,
                  cacheHeight: 108,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      Icon(Icons.album_rounded, color: colorScheme.onSurface),
                ),
              ),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Row(
          children: [
            if (artistId.isNotEmpty)
              _LinkLabel(
                label: artistName,
                onTap: () => widget.onOpenArtist(artistId, artistName),
              )
            else
              Flexible(
                child: Text(
                  artistName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
              ),
            if (year.isNotEmpty)
              Text(
                ' • $year',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
          ],
        ),
        trailing: Icon(
          Icons.chevron_right_rounded,
          color: colorScheme.onSurface,
        ),
        onTap: browseId.isEmpty
            ? null
            : () => widget.onOpenAlbum(browseId, title, artistId, artistName),
      ),
    );
  }

  Widget _buildSection<T>(
    String title,
    List<T> items,
    Widget Function(T) builder,
  ) {
    if (items.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(title, items.length),
        ...items.map(builder),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_SearchResultsData>(
      future: _loadFuture,
      builder: (context, snapshot) {
        final colorScheme = Theme.of(context).colorScheme;
        final query = widget.query.trim();

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(
            child: Text(
              'Failed to search "${query.isEmpty ? 'music' : query}": ${snapshot.error}',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 16,
              ),
            ),
          );
        }

        final data = snapshot.data ?? const _SearchResultsData();
        final hasResults =
            data.songs.isNotEmpty ||
            data.artists.isNotEmpty ||
            data.albums.isNotEmpty;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: widget.onBack,
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      query.isEmpty ? 'Search' : 'Results for "$query"',
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (!hasResults)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Center(
                    child: Text(
                      'No songs, artists or albums matched that search.',
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 16,
                      ),
                    ),
                  ),
                )
              else ...[
                _buildFilterChips(data),
                if (_show(_ResultFilter.songs))
                  _buildSection('Songs', data.songs, _buildSongTile),
                if (_show(_ResultFilter.artists))
                  _buildSection('Artists', data.artists, _buildArtistTile),
                if (_show(_ResultFilter.albums))
                  _buildSection('Albums', data.albums, _buildAlbumTile),
              ],
            ],
          ),
        );
      },
    );
  }
}

class ArtistDetailsPage extends StatefulWidget {
  const ArtistDetailsPage({
    super.key,
    required this.artistId,
    required this.artistName,
    required this.ytmusicFuture,
    required this.onBack,
    required this.onPlaySong,
    required this.onOpenAlbum,
    required this.onOpenArtist,
  });

  final String artistId;
  final String artistName;
  final Future<YTMusic> ytmusicFuture;
  final VoidCallback onBack;
  final PlaySongCallback onPlaySong;
  final OpenAlbumCallback onOpenAlbum;
  final OpenArtistCallback onOpenArtist;

  @override
  State<ArtistDetailsPage> createState() => _ArtistDetailsPageState();
}

class _ArtistDetailsPageState extends State<ArtistDetailsPage> {
  late Future<_ArtistDetailsData> _loadFuture;

  @override
  void initState() {
    super.initState();
    _loadFuture = _loadArtist();
  }

  @override
  void didUpdateWidget(covariant ArtistDetailsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artistId != widget.artistId) {
      _loadFuture = _loadArtist();
    }
  }

  String _readString(dynamic value, [String fallback = '']) {
    if (value == null) return fallback;
    final text = value.toString().trim();
    return text.isEmpty ? fallback : text;
  }

  List<Map<String, dynamic>> _asMapList(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  String _thumbnailUrl(Map<String, dynamic> item) {
    final direct = _readString(item['thumbnailUrl']);
    if (direct.isNotEmpty) return direct;

    final thumbnails = item['thumbnails'];
    if (thumbnails is List) {
      var bestUrl = '';
      var bestArea = -1;
      for (final thumbnail in thumbnails) {
        if (thumbnail is! Map) continue;
        final url = _readString(thumbnail['url']);
        if (url.isEmpty) continue;
        final width = (thumbnail['width'] as num?)?.toInt() ?? 0;
        final height = (thumbnail['height'] as num?)?.toInt() ?? 0;
        final area = width * height;
        if (area >= bestArea) {
          bestArea = area;
          bestUrl = url;
        }
      }
      if (bestUrl.isNotEmpty) return bestUrl;
    }

    return '';
  }

  String _artistNameFromSong(Map<String, dynamic> item) {
    final artists = item['artists'];
    if (artists is List && artists.isNotEmpty) {
      final first = artists.first;
      if (first is Map) {
        final name = cleanArtistName(_readString(first['name']));
        if (name.isNotEmpty) return name;
      }
    }
    return cleanArtistName(widget.artistName);
  }

  String _albumTitleFromSong(Map<String, dynamic> item) {
    final album = item['album'];
    if (album is Map) {
      final name = _readString(album['name']);
      if (name.isNotEmpty) return name;
    }
    return '';
  }

  String? _albumIdFromSong(Map<String, dynamic> item) {
    final album = item['album'];
    if (album is Map) {
      final id = _readString(album['id']);
      if (id.isNotEmpty) return id;
    }
    return null;
  }

  String _artistIdFromSong(Map<String, dynamic> item) {
    final artists = item['artists'];
    if (artists is List && artists.isNotEmpty) {
      final first = artists.first;
      if (first is Map) {
        final id = _readString(first['id']);
        if (id.isNotEmpty) return id;
      }
    }
    return widget.artistId;
  }

  Future<_ArtistDetailsData> _loadArtist() async {
    final ytmusic = await widget.ytmusicFuture;
    final artist = Map<String, dynamic>.from(
      await ytmusic.getArtist(widget.artistId),
    );

    final songs = _asMapList(artist['songs']?['results']);
    final playCounts = _attachViewCounts(songs);
    final albumsSection = artist['albums'];
    final singlesSection = artist['singles'];
    final albums = <Map<String, dynamic>>[];
    final singles = <Map<String, dynamic>>[];

    if (albumsSection is Map) {
      final browseId = _readString(albumsSection['browseId']);
      final params = _readString(albumsSection['params']);
      if (browseId.isNotEmpty && params.isNotEmpty) {
        final results = await ytmusic.getArtistAlbums(
          browseId,
          params,
          limit: 12,
        );
        albums.addAll(
          results.whereType<Map>().map(
            (item) => Map<String, dynamic>.from(item),
          ),
        );
      } else {
        albums.addAll(_asMapList(albumsSection['results']));
      }
    }

    if (singlesSection is Map) {
      final browseId = _readString(singlesSection['browseId']);
      final params = _readString(singlesSection['params']);
      if (browseId.isNotEmpty && params.isNotEmpty) {
        final results = await ytmusic.getArtistAlbums(
          browseId,
          params,
          limit: 12,
        );
        singles.addAll(
          results.whereType<Map>().map(
            (item) => Map<String, dynamic>.from(item),
          ),
        );
      } else {
        singles.addAll(_asMapList(singlesSection['results']));
      }
    }

    await playCounts;
    final order = {for (var i = 0; i < songs.length; i++) songs[i]: i};
    songs.sort((a, b) {
      final byPlays = ((b['viewCount'] as num?)?.toInt() ?? -1).compareTo(
        (a['viewCount'] as num?)?.toInt() ?? -1,
      );
      return byPlays != 0 ? byPlays : order[a]!.compareTo(order[b]!);
    });
    return _ArtistDetailsData(
      artist: artist,
      songs: songs,
      albums: albums,
      singles: singles,
    );
  }

  Widget _buildCardShell({required Widget child}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }

  bool _isOneOfSongs(
    String? currentSongPath,
    List<Map<String, dynamic>> songs,
  ) {
    if (currentSongPath == null || !currentSongPath.startsWith('yt:')) {
      return false;
    }
    final currentVideoId = currentSongPath.substring(3);
    return songs.any((song) => _readString(song['videoId']) == currentVideoId);
  }

  Map<String, dynamic> _toQueueItem(Map<String, dynamic> item) => {
    'videoId': _readString(item['videoId']),
    'title': _readString(item['title'], 'Unknown song'),
    'artist': _artistNameFromSong(item),
    'artistId': _artistIdFromSong(item),
    'thumbnailUrl': _thumbnailUrl(item),
  };

  void _playSongs(List<Map<String, dynamic>> songs, {required bool shuffle}) {
    if (songs.isEmpty) return;
    final playback = context.read<PlaybackModel>();
    final items = songs.map(_toQueueItem).toList();
    final startIndex = shuffle ? Random().nextInt(items.length) : 0;
    if (!playback.isShuffled && shuffle) playback.toggleShuffle();
    playback.setPlaylistQueue(items, startIndex: startIndex);
  }

  Widget _buildHeader(BuildContext context, _ArtistDetailsData data) {
    final colorScheme = Theme.of(context).colorScheme;
    final description = _readString(data.artist['description']);
    final subscribers = _readString(data.artist['subscribers']);
    final views = _readString(data.artist['views']);
    final thumbnailUrl = _thumbnailUrl(data.artist);
    final playback = context.read<PlaybackModel>();
    final isThisArtistPlaying = context.select<PlaybackModel, bool>(
      (p) => p.isPlaying && _isOneOfSongs(p.currentSongPath, data.songs),
    );
    final isShuffled = context.select<PlaybackModel, bool>((p) => p.isShuffled);
    final repeatMode = context.select<PlaybackModel, PlayerRepeatMode>(
      (p) => p.repeatMode,
    );

    final avatar = ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: thumbnailUrl.isEmpty
          ? Container(
              width: 84,
              height: 84,
              color: colorScheme.onSurface.withValues(alpha: 0.12),
              child: Icon(
                Icons.person_rounded,
                color: colorScheme.onSurface,
                size: 36,
              ),
            )
          : Image.network(
              thumbnailUrl,
              width: 84,
              height: 84,
              cacheWidth: 168,
              cacheHeight: 168,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Container(
                width: 84,
                height: 84,
                color: colorScheme.onSurface.withValues(alpha: 0.12),
                child: Icon(
                  Icons.person_rounded,
                  color: colorScheme.onSurface,
                  size: 36,
                ),
              ),
            ),
    );
    final stats = [subscribers, views].where((s) => s.isNotEmpty).join('  ·  ');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colorScheme.primary.withValues(alpha: 0.35),
            colorScheme.surface,
          ],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Row(
        children: [
          avatar,
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'ARTIST',
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 11,
                    letterSpacing: 1.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  cleanArtistName(
                    _readString(data.artist['name'], widget.artistName),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (stats.isNotEmpty)
                  Text(
                    stats,
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                if (description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (data.songs.isNotEmpty) ...[
            const SizedBox(width: 12),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: playback.toggleShuffle,
                  icon: Icon(
                    Icons.shuffle_rounded,
                    color: isShuffled
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 4),
                Material(
                  color: colorScheme.primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => isThisArtistPlaying
                        ? playback.togglePlayPause()
                        : _playSongs(data.songs, shuffle: true),
                    child: Padding(
                      padding: const EdgeInsets.all(11),
                      child: Icon(
                        isThisArtistPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: colorScheme.onPrimary,
                        size: 26,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  onPressed: playback.cycleRepeatMode,
                  icon: Icon(
                    repeatMode == PlayerRepeatMode.one
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                    color: repeatMode == PlayerRepeatMode.off
                        ? colorScheme.onSurfaceVariant
                        : colorScheme.primary,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSongTile(Map<String, dynamic> item) {
    final colorScheme = Theme.of(context).colorScheme;
    final title = _readString(item['title'], 'Unknown song');
    final artistName = _artistNameFromSong(item);
    final artistId = _artistIdFromSong(item);
    final albumTitle = _albumTitleFromSong(item);
    final albumId = _albumIdFromSong(item);
    final videoId = _readString(item['videoId']);
    final thumbnailUrl = _thumbnailUrl(item);
    final isLiked = videoId.isNotEmpty
        ? context.watch<LikedSongsProvider>().isLiked(videoId)
        : false;
    final durationLabel = _durationLabelFromItem(item);
    final playsLabel = _playsLabelFromItem(item);

    return _wrapSongTileWithContextMenu(
      context: context,
      videoId: videoId,
      title: title,
      artist: artistName,
      thumbnailUrl: thumbnailUrl,
      child: _buildCardShell(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 6,
          ),
          leading: thumbnailUrl.isEmpty
              ? Icon(Icons.music_note_rounded, color: colorScheme.onSurface)
              : ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    thumbnailUrl,
                    width: 54,
                    height: 54,
                    cacheWidth: 108,
                    cacheHeight: 108,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.music_note_rounded,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (artistId.isNotEmpty)
                  _LinkLabel(
                    label: artistName,
                    onTap: () => widget.onOpenArtist(artistId, artistName),
                  )
                else
                  Text(
                    artistName,
                    style: TextStyle(color: colorScheme.onSurface),
                  ),
                if (albumId != null &&
                    albumId.isNotEmpty &&
                    albumTitle.isNotEmpty)
                  _LinkLabel(
                    label: albumTitle,
                    onTap: () => widget.onOpenAlbum(
                      albumId,
                      albumTitle,
                      artistId,
                      artistName,
                    ),
                  ),
              ],
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (playsLabel != null) ...[
                Text(
                  playsLabel,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              if (durationLabel != null) ...[
                Text(
                  durationLabel,
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(width: 4),
              ],
              if (videoId.isNotEmpty)
                IconButton(
                  onPressed: () =>
                      context.read<LikedSongsProvider>().toggleLike({
                        'videoId': videoId,
                        'title': title,
                        'artist': artistName,
                        'thumbnailUrl': thumbnailUrl,
                        'artistId': artistId,
                      }),
                  icon: Icon(
                    isLiked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: colorScheme.onSurface,
                    size: 20,
                  ),
                  splashRadius: 18,
                ),
              Icon(Icons.play_arrow_rounded, color: colorScheme.onSurface),
            ],
          ),
          onTap: videoId.isEmpty
              ? null
              : () => widget.onPlaySong(
                  videoId: videoId,
                  title: title,
                  artist: artistName,
                  thumbnailUrl: thumbnailUrl,
                  artistId: artistId,
                ),
        ),
      ),
    );
  }

  Widget _buildAlbumTile(Map<String, dynamic> item) {
    final colorScheme = Theme.of(context).colorScheme;
    final title = _readString(item['title'], 'Album');
    final artists = item['artists'];
    final artistName = (artists is List && artists.isNotEmpty)
        ? cleanArtistName(
            _readString((artists.first as Map?)?['name'], widget.artistName),
          )
        : cleanArtistName(_readString(item['artist'], widget.artistName));
    final browseId = _readString(item['browseId']);
    final thumbnailUrl = _thumbnailUrl(item);
    final year = _readString(item['year']);

    return _buildCardShell(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        leading: thumbnailUrl.isEmpty
            ? Icon(Icons.album_rounded, color: colorScheme.onSurface)
            : ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  thumbnailUrl,
                  width: 54,
                  height: 54,
                  cacheWidth: 108,
                  cacheHeight: 108,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      Icon(Icons.album_rounded, color: colorScheme.onSurface),
                ),
              ),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          [artistName, if (year.isNotEmpty) year].join(' - '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
        trailing: Icon(
          Icons.chevron_right_rounded,
          color: colorScheme.onSurface,
        ),
        onTap: browseId.isEmpty
            ? null
            : () => widget.onOpenAlbum(
                browseId,
                title,
                widget.artistId,
                artistName,
              ),
      ),
    );
  }

  Widget _buildSection<T>(
    String title,
    List<T> items,
    Widget Function(T) builder,
  ) {
    if (items.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(title, items.length),
        ...items.map(builder),
      ],
    );
  }

  Widget _buildSectionTitle(String title, int count) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 10),
      child: Text(
        '$title ($count)',
        style: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_ArtistDetailsData>(
      future: _loadFuture,
      builder: (context, snapshot) {
        final colorScheme = Theme.of(context).colorScheme;
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(
            child: Text(
              'Failed to load artist details: ${snapshot.error}',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 16,
              ),
            ),
          );
        }

        final data = snapshot.data;
        if (data == null) {
          return Center(
            child: Text(
              'Artist data is unavailable.',
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 16,
              ),
            ),
          );
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: widget.onBack,
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      cleanArtistName(
                        _readString(data.artist['name'], widget.artistName),
                      ),
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildHeader(context, data),
              const SizedBox(height: 14),
              _buildSearchEngineToggle(context),
              const SizedBox(height: 6),
              _buildSection('Songs', data.songs, _buildSongTile),
              _buildSection('Albums', data.albums, _buildAlbumTile),
              _buildSection('Singles', data.singles, _buildAlbumTile),
            ],
          ),
        );
      },
    );
  }
}

class AlbumDetailsPage extends StatefulWidget {
  const AlbumDetailsPage({
    super.key,
    required this.albumId,
    required this.albumTitle,
    required this.artistId,
    required this.artistName,
    required this.ytmusicFuture,
    required this.onBack,
    required this.onPlaySong,
    required this.onOpenArtist,
  });

  final String albumId;
  final String albumTitle;
  final String artistId;
  final String artistName;
  final Future<YTMusic> ytmusicFuture;
  final VoidCallback onBack;
  final PlaySongCallback onPlaySong;
  final OpenArtistCallback onOpenArtist;

  @override
  State<AlbumDetailsPage> createState() => _AlbumDetailsPageState();
}

class _AlbumDetailsPageState extends State<AlbumDetailsPage> {
  late Future<_AlbumDetailsData> _loadFuture;
  late final PlaybackModel _playback;
  List<Map<String, dynamic>> _queueSongs = [];
  String? _currentlyLoadingVideoId;

  @override
  void initState() {
    super.initState();
    _playback = context.read<PlaybackModel>();
    _loadFuture = _loadAlbum();
  }

  @override
  void didUpdateWidget(covariant AlbumDetailsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.albumId != widget.albumId) {
      _loadFuture = _loadAlbum();
    }
  }

  String _readString(dynamic value, [String fallback = '']) {
    if (value == null) return fallback;
    final text = value.toString().trim();
    return text.isEmpty ? fallback : text;
  }

  List<Map<String, dynamic>> _asMapList(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  String _thumbnailUrl(Map<String, dynamic> item) {
    final direct = _readString(item['thumbnailUrl']);
    if (direct.isNotEmpty) return direct;

    final thumbnails = item['thumbnails'];
    if (thumbnails is List) {
      var bestUrl = '';
      var bestArea = -1;
      for (final thumbnail in thumbnails) {
        if (thumbnail is! Map) continue;
        final url = _readString(thumbnail['url']);
        if (url.isEmpty) continue;
        final width = (thumbnail['width'] as num?)?.toInt() ?? 0;
        final height = (thumbnail['height'] as num?)?.toInt() ?? 0;
        final area = width * height;
        if (area >= bestArea) {
          bestArea = area;
          bestUrl = url;
        }
      }
      if (bestUrl.isNotEmpty) return bestUrl;
    }

    return '';
  }

  String _artistNameFromTrack(Map<String, dynamic> item) {
    final artists = item['artists'];
    if (artists is List && artists.isNotEmpty) {
      final first = artists.first;
      if (first is Map) {
        final name = cleanArtistName(_readString(first['name']));
        if (name.isNotEmpty) return name;
      }
    }
    return cleanArtistName(widget.artistName);
  }

  String _artistIdFromTrack(Map<String, dynamic> item) {
    final artists = item['artists'];
    if (artists is List && artists.isNotEmpty) {
      final first = artists.first;
      if (first is Map) {
        final id = _readString(first['id']);
        if (id.isNotEmpty) return id;
      }
    }
    return widget.artistId;
  }

  String _artistIdFromAlbum(Map<String, dynamic> album) {
    final artists = album['artists'];
    if (artists is List && artists.isNotEmpty) {
      final first = artists.first;
      if (first is Map) {
        final id = _readString(first['id']);
        if (id.isNotEmpty) return id;
      }
    }
    return widget.artistId;
  }

  Future<_AlbumDetailsData> _loadAlbum() async {
    final ytmusic = await widget.ytmusicFuture;
    final album = Map<String, dynamic>.from(
      await ytmusic.getAlbum(widget.albumId),
    );
    final tracks = _asMapList(album['tracks']);
    await _attachViewCounts(tracks);
    final total = tracks.fold<int>(
      0,
      (sum, t) => sum + ((t['viewCount'] as num?)?.toInt() ?? 0),
    );
    if (total > 0) album['totalViews'] = total;
    return _AlbumDetailsData(album: album, tracks: tracks);
  }

  Widget _buildCardShell({required Widget child}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }

  Widget _buildHeader(BuildContext context, _AlbumDetailsData data) {
    final colorScheme = Theme.of(context).colorScheme;
    final artistNames = <String>[];
    final artists = data.album['artists'];
    if (artists is List) {
      for (final artist in artists) {
        if (artist is Map) {
          final name = _readString(artist['name']);
          if (name.isNotEmpty) artistNames.add(name);
        }
      }
    }

    final thumbnailUrl = _thumbnailUrl(data.album);
    final year = _readString(data.album['year']);
    final description = _readString(data.album['description']);

    return _buildCardShell(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: thumbnailUrl.isEmpty
                  ? Container(
                      width: 96,
                      height: 96,
                      color: colorScheme.onSurface.withValues(alpha: 0.12),
                      child: Icon(
                        Icons.album_rounded,
                        color: colorScheme.onSurface,
                      ),
                    )
                  : Image.network(
                      thumbnailUrl,
                      width: 96,
                      height: 96,
                      cacheWidth: 192,
                      cacheHeight: 192,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 96,
                        height: 96,
                        color: colorScheme.onSurface.withValues(alpha: 0.12),
                        child: Icon(
                          Icons.album_rounded,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _readString(data.album['title'], widget.albumTitle),
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      if (artistNames.isNotEmpty)
                        ...artistNames.map((artistName) {
                          final artistId = _artistIdFromAlbum(data.album);
                          return _LinkLabel(
                            label: artistName,
                            onTap: () =>
                                widget.onOpenArtist(artistId, artistName),
                          );
                        }),
                      if (year.isNotEmpty)
                        Text(
                          year,
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      if ((data.album['totalViews'] as num?) != null)
                        Text(
                          '${_compactCount((data.album['totalViews'] as num).toInt())} plays',
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                  if (description.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      description,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _buildQueueSongs(
    List<Map<String, dynamic>> tracks,
  ) {
    return tracks.map((track) {
      final durationSeconds =
          (track['duration_seconds'] as num?)?.toInt() ??
          (track['durationSeconds'] as num?)?.toInt() ??
          0;
      return <String, dynamic>{
        'videoId': _readString(track['videoId']),
        'title': _readString(track['title'], 'Unknown song'),
        'artist': _artistNameFromTrack(track),
        'artistId': _artistIdFromTrack(track),
        'thumbnailUrl': _thumbnailUrl(track),
        'durationSeconds': durationSeconds,
      };
    }).toList();
  }

  Future<Uint8List?> _downloadImageBytes(String imageUrl) async {
    if (imageUrl.isEmpty) return null;
    try {
      final response = await http.get(Uri.parse(imageUrl));
      if (response.statusCode == 200) {
        return response.bodyBytes;
      }
    } catch (error) {
      Log.e('browse', 'download image bytes failed', error);
      debugPrint('Failed to download image from $imageUrl: $error');
    }
    return null;
  }

  Future<void> _playAlbumTrackAtIndex(
    int index, {
    bool syncQueue = true,
  }) async {
    if (_currentlyLoadingVideoId != null) return;
    if (index < 0 || index >= _queueSongs.length) return;
    final song = _queueSongs[index];
    final videoId = song['videoId'] as String? ?? '';
    if (videoId.isEmpty) {
      if (!mounted) return;
      AppFlushbar.error(context, 'This song has no playable video id.');
      return;
    }

    setState(() => _currentlyLoadingVideoId = videoId);
    try {
      final title = song['title'] as String? ?? 'Unknown song';
      final artist = song['artist'] as String? ?? 'Unknown artist';
      final thumbnailUrl = song['thumbnailUrl'] as String? ?? '';
      final durationSeconds = (song['durationSeconds'] as int?) ?? 0;
      final coverBytes = await _downloadImageBytes(thumbnailUrl);

      _playback.setSongName(title);
      _playback.setArtist(artist);
      _playback.setArtistId(song['artistId'] as String?);
      _playback.setCurrentSongPath('yt:$videoId');
      _playback.setCoverImageBytes(coverBytes);
      _playback.setDuration(
        durationSeconds > 0
            ? Duration(seconds: durationSeconds)
            : Duration.zero,
      );

      await _playback.playYouTubeVideoById(videoId);
      await _playback.applyVolume(_playback.currentSliderValue);

      if (syncQueue) {
        _playback.setPlaylistQueue(_queueSongs, startIndex: index);
        _registerAlbumQueueHandlers();
      } else {
        _playback.markCurrentSourceIndex(index);
      }
    } catch (error) {
      Log.e('browse', 'play album track at index failed', error);
      debugPrint('Album playback failed for $videoId: $error');
      if (!mounted) return;
      AppFlushbar.error(context, 'Failed to play audio: $error');
    } finally {
      if (mounted) setState(() => _currentlyLoadingVideoId = null);
    }
  }

  void _registerAlbumQueueHandlers() {
    final songs = List<Map<String, dynamic>>.from(_queueSongs);
    _playback.setQueueHandlers(
      playAtSourceIndex: (sourceIndex) async {
        if (sourceIndex < 0 || sourceIndex >= songs.length) return;
        final song = songs[sourceIndex];
        final videoId = song['videoId'] as String? ?? '';
        if (videoId.isEmpty) return;

        final title = song['title'] as String? ?? 'Unknown song';
        final artist = song['artist'] as String? ?? 'Unknown artist';
        final thumbnailUrl = song['thumbnailUrl'] as String? ?? '';
        final durationSeconds = (song['durationSeconds'] as int?) ?? 0;
        final coverBytes = await _downloadImageBytes(thumbnailUrl);

        _playback.setSongName(title);
        _playback.setArtist(artist);
        _playback.setArtistId(song['artistId'] as String?);
        _playback.setCurrentSongPath('yt:$videoId');
        _playback.setCoverImageBytes(coverBytes);
        _playback.setDuration(
          durationSeconds > 0
              ? Duration(seconds: durationSeconds)
              : Duration.zero,
        );

        await _playback.playYouTubeVideoById(videoId);
        await _playback.applyVolume(_playback.currentSliderValue);
        _playback.markCurrentSourceIndex(sourceIndex);
      },
      prefetchQueueItem: (item) async {
        if (item is! Map<String, dynamic>) return;
        final videoId = item['videoId'] as String? ?? '';
        if (videoId.isEmpty) return;
        await _playback.prefetchYouTubeVideoById(videoId);
      },
    );
  }

  Widget _buildControlButtons(BuildContext context, _AlbumDetailsData data) {
    final colorScheme = Theme.of(context).colorScheme;
    final videoIds = data.tracks
        .map((track) => _readString(track['videoId']))
        .where((id) => id.isNotEmpty)
        .toSet();
    final isThisAlbumPlaying = context.select<PlaybackModel, bool>((p) {
      final currentPath = p.currentSongPath;
      final currentVideoId =
          currentPath != null && currentPath.startsWith('yt:')
          ? currentPath.substring(3)
          : null;
      return p.isPlaying &&
          currentVideoId != null &&
          videoIds.contains(currentVideoId);
    });
    final isShuffled = context.select<PlaybackModel, bool>((p) => p.isShuffled);
    final repeatMode = context.select<PlaybackModel, PlayerRepeatMode>(
      (p) => p.repeatMode,
    );
    final playableTracks = data.tracks
        .where((track) => _readString(track['videoId']).isNotEmpty)
        .toList();

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          onPressed: playableTracks.isEmpty ? null : _playback.toggleShuffle,
          icon: Icon(
            isShuffled ? Icons.shuffle_on_rounded : Icons.shuffle_rounded,
            color: colorScheme.primary,
          ),
        ),
        const SizedBox(width: 12),
        IconButton(
          iconSize: 40,
          onPressed: playableTracks.isEmpty
              ? null
              : () {
                  if (isThisAlbumPlaying) {
                    _playback.togglePlayPause();
                    return;
                  }
                  final playableIndices = <int>[
                    for (var i = 0; i < _queueSongs.length; i++)
                      if ((_queueSongs[i]['videoId'] as String? ?? '')
                          .isNotEmpty)
                        i,
                  ];
                  if (playableIndices.isEmpty) return;
                  final startIndex = isShuffled
                      ? playableIndices[Random().nextInt(
                          playableIndices.length,
                        )]
                      : playableIndices.first;
                  _playAlbumTrackAtIndex(startIndex);
                },
          icon: Icon(
            isThisAlbumPlaying
                ? Icons.pause_circle_rounded
                : Icons.play_circle_rounded,
            color: colorScheme.primary,
          ),
        ),
        const SizedBox(width: 12),
        IconButton(
          onPressed: _playback.cycleRepeatMode,
          icon: Icon(switch (repeatMode) {
            PlayerRepeatMode.off => Icons.repeat_rounded,
            PlayerRepeatMode.all => Icons.repeat_on_rounded,
            PlayerRepeatMode.one => Icons.repeat_one_on_rounded,
          }, color: colorScheme.primary),
        ),
      ],
    );
  }

  Widget _buildTrackTile(Map<String, dynamic> item, int index) {
    final colorScheme = Theme.of(context).colorScheme;
    final title = _readString(item['title'], 'Unknown song');
    final artistName = _artistNameFromTrack(item);
    final artistId = _artistIdFromTrack(item);
    final videoId = _readString(item['videoId']);
    final thumbnailUrl = _thumbnailUrl(item);
    final albumTitle = _readString(item['album'], widget.albumTitle);
    final isLiked = videoId.isNotEmpty
        ? context.watch<LikedSongsProvider>().isLiked(videoId)
        : false;
    final durationLabel = _durationLabelFromItem(item);
    final playsLabel = _playsLabelFromItem(item);

    return _wrapSongTileWithContextMenu(
      context: context,
      videoId: videoId,
      title: title,
      artist: artistName,
      thumbnailUrl: thumbnailUrl,
      child: _buildCardShell(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 6,
          ),
          leading: Text(
            '${index + 1}',
            style: TextStyle(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (artistId.isNotEmpty)
                  _LinkLabel(
                    label: artistName,
                    onTap: () => widget.onOpenArtist(artistId, artistName),
                  )
                else
                  Text(
                    artistName,
                    style: TextStyle(color: colorScheme.onSurface),
                  ),
                if (albumTitle.isNotEmpty)
                  Text(
                    albumTitle,
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (playsLabel != null) ...[
                Text(
                  playsLabel,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              if (durationLabel != null) ...[
                Text(
                  durationLabel,
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(width: 4),
              ],
              if (videoId.isNotEmpty)
                IconButton(
                  onPressed: () =>
                      context.read<LikedSongsProvider>().toggleLike({
                        'videoId': videoId,
                        'title': title,
                        'artist': artistName,
                        'thumbnailUrl': thumbnailUrl,
                        'artistId': artistId,
                      }),
                  icon: Icon(
                    isLiked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: colorScheme.onSurface,
                    size: 20,
                  ),
                  splashRadius: 18,
                ),
              Icon(Icons.play_arrow_rounded, color: colorScheme.onSurface),
            ],
          ),
          onTap: videoId.isEmpty ? null : () => _playAlbumTrackAtIndex(index),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_AlbumDetailsData>(
      future: _loadFuture,
      builder: (context, snapshot) {
        final colorScheme = Theme.of(context).colorScheme;
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(
            child: Text(
              'Failed to load album details: ${snapshot.error}',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 16,
              ),
            ),
          );
        }

        final data = snapshot.data;
        if (data == null) {
          return Center(
            child: Text(
              'Album data is unavailable.',
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 16,
              ),
            ),
          );
        }

        _queueSongs = _buildQueueSongs(data.tracks);

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: widget.onBack,
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      _readString(data.album['title'], widget.albumTitle),
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildHeader(context, data),
              const SizedBox(height: 10),
              _buildControlButtons(context, data),
              if (data.tracks.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      'No playable tracks were found for this album.',
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 16,
                      ),
                    ),
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 10),
                  child: Text(
                    'Songs (${data.tracks.length})',
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                ...data.tracks.asMap().entries.map(
                  (entry) => _buildTrackTile(entry.value, entry.key),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _LinkLabel extends StatelessWidget {
  const _LinkLabel({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: colorScheme.onSurface,
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: colorScheme.onSurface,
          decoration: TextDecoration.underline,
        ),
      ),
    );
  }
}

class _SearchResultsData {
  const _SearchResultsData({
    this.songs = const [],
    this.artists = const [],
    this.albums = const [],
  });

  final List<Map<String, dynamic>> songs;
  final List<Map<String, dynamic>> artists;
  final List<Map<String, dynamic>> albums;
}

class _ArtistDetailsData {
  const _ArtistDetailsData({
    required this.artist,
    required this.songs,
    required this.albums,
    required this.singles,
  });

  final Map<String, dynamic> artist;
  final List<Map<String, dynamic>> songs;
  final List<Map<String, dynamic>> albums;
  final List<Map<String, dynamic>> singles;
}

class _AlbumDetailsData {
  const _AlbumDetailsData({required this.album, required this.tracks});

  final Map<String, dynamic> album;
  final List<Map<String, dynamic>> tracks;
}

class YoutubeChannelDetailsPage extends StatefulWidget {
  const YoutubeChannelDetailsPage({
    super.key,
    required this.channelId,
    required this.channelName,
    required this.onBack,
    required this.onPlaySong,
  });

  final String channelId;
  final String channelName;
  final VoidCallback onBack;
  final PlaySongCallback onPlaySong;

  @override
  State<YoutubeChannelDetailsPage> createState() =>
      _YoutubeChannelDetailsPageState();
}

class _YoutubeChannelDetailsPageState extends State<YoutubeChannelDetailsPage> {
  late Future<_YoutubeChannelData> _loadFuture;

  @override
  void initState() {
    super.initState();
    _loadFuture = _load();
  }

  @override
  void didUpdateWidget(covariant YoutubeChannelDetailsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.channelId != widget.channelId) {
      _loadFuture = _load();
    }
  }

  Future<_YoutubeChannelData> _load() async {
    final results = await Future.wait([
      YoutubeDataService.fetchChannelInfo(widget.channelId),
      YoutubeDataService.fetchChannelVideos(widget.channelId),
    ]);
    return _YoutubeChannelData(
      channel: results[0] as Map<String, dynamic>?,
      videos: results[1] as List<Map<String, dynamic>>,
    );
  }

  String _formatSubscribers(String raw) {
    final value = int.tryParse(raw);
    if (value == null || raw.isEmpty) return raw;
    if (value >= 1000000) {
      final millions = value / 1000000;
      final rounded = millions.truncateToDouble() == millions ? 0 : 1;
      return '${millions.toStringAsFixed(rounded)}M subscribers';
    }
    if (value >= 1000) {
      final thousands = value / 1000;
      final rounded = thousands.truncateToDouble() == thousands ? 0 : 1;
      return '${thousands.toStringAsFixed(rounded)}K subscribers';
    }
    return '$value subscribers';
  }

  Widget _buildCardShell({required Widget child}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }

  bool _isOneOfVideos(
    String? currentSongPath,
    List<Map<String, dynamic>> videos,
  ) {
    if (currentSongPath == null || !currentSongPath.startsWith('yt:')) {
      return false;
    }
    final currentVideoId = currentSongPath.substring(3);
    return videos.any((video) => video['videoId'] == currentVideoId);
  }

  void _playVideos(List<Map<String, dynamic>> videos, {required bool shuffle}) {
    if (videos.isEmpty) return;
    final playback = context.read<PlaybackModel>();
    final startIndex = shuffle ? Random().nextInt(videos.length) : 0;
    if (!playback.isShuffled && shuffle) playback.toggleShuffle();
    playback.setPlaylistQueue(videos, startIndex: startIndex);
  }

  Widget _buildHeader(
    BuildContext context,
    Map<String, dynamic>? channel,
    List<Map<String, dynamic>> videos,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final name = (channel?['name'] as String?) ?? widget.channelName;
    final description = (channel?['description'] as String?) ?? '';
    final subscriberCount = (channel?['subscriberCount'] as String?) ?? '';
    final thumbnailUrl = (channel?['thumbnailUrl'] as String?) ?? '';
    final playback = context.read<PlaybackModel>();
    final isThisChannelPlaying = context.select<PlaybackModel, bool>(
      (p) => p.isPlaying && _isOneOfVideos(p.currentSongPath, videos),
    );
    final isShuffled = context.select<PlaybackModel, bool>((p) => p.isShuffled);
    final repeatMode = context.select<PlaybackModel, PlayerRepeatMode>(
      (p) => p.repeatMode,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colorScheme.primary.withValues(alpha: 0.35),
            colorScheme.surface,
          ],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: thumbnailUrl.isEmpty
                ? Container(
                    width: 128,
                    height: 128,
                    color: colorScheme.onSurface.withValues(alpha: 0.12),
                    child: Icon(
                      Icons.person_rounded,
                      color: colorScheme.onSurface,
                      size: 48,
                    ),
                  )
                : Image.network(
                    thumbnailUrl,
                    width: 128,
                    height: 128,
                    cacheWidth: 256,
                    cacheHeight: 256,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      width: 128,
                      height: 128,
                      color: colorScheme.onSurface.withValues(alpha: 0.12),
                      child: Icon(
                        Icons.person_rounded,
                        color: colorScheme.onSurface,
                        size: 48,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          Text(
            'CHANNEL',
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 12,
              letterSpacing: 1.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            name,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 26,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (subscriberCount.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              _formatSubscribers(subscriberCount),
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          ],
          if (description.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              description,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          ],
          if (videos.isNotEmpty) ...[
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  onPressed: playback.toggleShuffle,
                  icon: Icon(
                    Icons.shuffle_rounded,
                    color: isShuffled
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 20),
                Material(
                  color: colorScheme.primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => isThisChannelPlaying
                        ? playback.togglePlayPause()
                        : _playVideos(videos, shuffle: true),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Icon(
                        isThisChannelPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: colorScheme.onPrimary,
                        size: 30,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 20),
                IconButton(
                  onPressed: playback.cycleRepeatMode,
                  icon: Icon(
                    repeatMode == PlayerRepeatMode.one
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                    color: repeatMode == PlayerRepeatMode.off
                        ? colorScheme.onSurfaceVariant
                        : colorScheme.primary,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title, int count) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 10),
      child: Text(
        '$title ($count)',
        style: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildVideoTile(Map<String, dynamic> item) {
    final colorScheme = Theme.of(context).colorScheme;
    final title = (item['title'] as String?) ?? 'Unknown video';
    final artist = (item['artist'] as String?) ?? widget.channelName;
    final videoId = (item['videoId'] as String?) ?? '';
    final thumbnailUrl = (item['thumbnailUrl'] as String?) ?? '';
    final isLiked = videoId.isNotEmpty
        ? context.watch<LikedSongsProvider>().isLiked(videoId)
        : false;
    final durationLabel = _durationLabelFromItem(item);

    return _wrapSongTileWithContextMenu(
      context: context,
      videoId: videoId,
      title: title,
      artist: artist,
      thumbnailUrl: thumbnailUrl,
      child: _buildCardShell(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 6,
          ),
          leading: thumbnailUrl.isEmpty
              ? Icon(Icons.smart_display_rounded, color: colorScheme.onSurface)
              : ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    thumbnailUrl,
                    width: 54,
                    height: 54,
                    cacheWidth: 108,
                    cacheHeight: 108,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.smart_display_rounded,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (durationLabel != null) ...[
                Text(
                  durationLabel,
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(width: 4),
              ],
              if (videoId.isNotEmpty)
                IconButton(
                  onPressed: () =>
                      context.read<LikedSongsProvider>().toggleLike({
                        'videoId': videoId,
                        'title': title,
                        'artist': artist,
                        'thumbnailUrl': thumbnailUrl,
                        'artistId': widget.channelId,
                      }),
                  icon: Icon(
                    isLiked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: colorScheme.onSurface,
                    size: 20,
                  ),
                  splashRadius: 18,
                ),
              Icon(Icons.play_arrow_rounded, color: colorScheme.onSurface),
            ],
          ),
          onTap: videoId.isEmpty
              ? null
              : () => widget.onPlaySong(
                  videoId: videoId,
                  title: title,
                  artist: artist,
                  thumbnailUrl: thumbnailUrl,
                  artistId: widget.channelId,
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_YoutubeChannelData>(
      future: _loadFuture,
      builder: (context, snapshot) {
        final colorScheme = Theme.of(context).colorScheme;
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(
            child: Text(
              'Failed to load this channel: ${snapshot.error}',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 16,
              ),
            ),
          );
        }

        final data = snapshot.data;
        final channel = data?.channel;
        final videos = data?.videos ?? const <Map<String, dynamic>>[];
        final mostStreamed = [...videos]
          ..sort(
            (a, b) => ((b['viewCount'] as int?) ?? 0).compareTo(
              (a['viewCount'] as int?) ?? 0,
            ),
          );
        final topStreamed = mostStreamed.take(5).toList();

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: widget.onBack,
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      cleanArtistName(
                        (channel?['name'] as String?) ?? widget.channelName,
                      ),
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildHeader(context, channel, videos),
              const SizedBox(height: 14),
              _buildSearchEngineToggle(context),
              if (videos.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'No videos found for this channel.',
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                )
              else ...[
                if (topStreamed.isNotEmpty) ...[
                  _buildSectionTitle('Most streamed', topStreamed.length),
                  ...topStreamed.map(_buildVideoTile),
                ],
                _buildSectionTitle('Latest released', videos.length),
                ...videos.map(_buildVideoTile),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _YoutubeChannelData {
  const _YoutubeChannelData({required this.channel, required this.videos});

  final Map<String, dynamic>? channel;
  final List<Map<String, dynamic>> videos;
}

class YoutubeSearchResultsPage extends StatefulWidget {
  const YoutubeSearchResultsPage({
    super.key,
    required this.query,
    required this.onBack,
    required this.onPlaySong,
    required this.onOpenArtist,
  });

  final String query;
  final VoidCallback onBack;
  final PlaySongCallback onPlaySong;
  final OpenArtistCallback onOpenArtist;

  @override
  State<YoutubeSearchResultsPage> createState() =>
      _YoutubeSearchResultsPageState();
}

class _YoutubeSearchResultsPageState extends State<YoutubeSearchResultsPage> {
  late Future<List<Map<String, dynamic>>> _loadFuture;

  @override
  void initState() {
    super.initState();
    _loadFuture = _load();
  }

  @override
  void didUpdateWidget(covariant YoutubeSearchResultsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _loadFuture = _load();
    }
  }

  Future<List<Map<String, dynamic>>> _load() {
    final query = widget.query.trim();
    if (query.isEmpty) return Future.value(const []);
    return YoutubeDataService.searchVideos(query, maxResults: 25);
  }

  Widget _buildCardShell({required Widget child}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }

  Widget _buildVideoTile(Map<String, dynamic> item) {
    final colorScheme = Theme.of(context).colorScheme;
    final title = (item['title'] as String?) ?? 'Unknown video';
    final artist = (item['artist'] as String?) ?? 'YouTube';
    final artistId = (item['artistId'] as String?) ?? '';
    final videoId = (item['videoId'] as String?) ?? '';
    final thumbnailUrl = (item['thumbnailUrl'] as String?) ?? '';
    final durationLabel = _durationLabelFromItem(item);

    return _wrapSongTileWithContextMenu(
      context: context,
      videoId: videoId,
      title: title,
      artist: artist,
      thumbnailUrl: thumbnailUrl,
      child: _buildCardShell(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 6,
          ),
          leading: thumbnailUrl.isEmpty
              ? Icon(Icons.smart_display_rounded, color: colorScheme.onSurface)
              : ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    thumbnailUrl,
                    width: 54,
                    height: 54,
                    cacheWidth: 108,
                    cacheHeight: 108,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.smart_display_rounded,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                Text(
                  'Channel:',
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                if (artistId.isNotEmpty)
                  _LinkLabel(
                    label: artist,
                    onTap: () => widget.onOpenArtist(artistId, artist),
                  )
                else
                  Text(artist, style: TextStyle(color: colorScheme.onSurface)),
              ],
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (durationLabel != null) ...[
                Text(
                  durationLabel,
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(width: 8),
              ],
              Icon(Icons.play_arrow_rounded, color: colorScheme.onSurface),
            ],
          ),
          onTap: videoId.isEmpty
              ? null
              : () => widget.onPlaySong(
                  videoId: videoId,
                  title: title,
                  artist: artist,
                  thumbnailUrl: thumbnailUrl,
                  artistId: artistId,
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _loadFuture,
      builder: (context, snapshot) {
        final colorScheme = Theme.of(context).colorScheme;
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(
            child: Text(
              'Failed to search YouTube: ${snapshot.error}',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 16,
              ),
            ),
          );
        }

        final videos = snapshot.data ?? const <Map<String, dynamic>>[];
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: widget.onBack,
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'Results for "${widget.query}"',
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (videos.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'No results found.',
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                )
              else
                ...videos.map(_buildVideoTile),
            ],
          ),
        );
      },
    );
  }
}
