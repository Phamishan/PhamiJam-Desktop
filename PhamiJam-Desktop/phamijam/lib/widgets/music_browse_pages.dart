import 'dart:async';
import 'dart:math';
import 'package:phamijam/widgets/loading_skeletons.dart';
import 'package:phamijam/widgets/motion.dart';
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
import 'package:phamijam/widgets/cached_image.dart';
import 'package:phamijam/widgets/artwork_theme.dart';
import 'package:phamijam/widgets/page_design.dart';
import 'package:phamijam/services/listening_stats.dart';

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
    final stats = await YoutubePlaylistService.fetchVideoStats(
      ids,
    ).timeout(const Duration(seconds: 8));
    for (final item in items) {
      final stat = stats[(item['videoId'] ?? '').toString()];
      if (stat == null) continue;
      if (stat.views > 0) item['viewCount'] = stat.views;
      if (_durationLabelFromItem(item) == null && stat.durationSeconds > 0) {
        item['duration_seconds'] = stat.durationSeconds;
      }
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
                    child: CachedImage.network(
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
                child: CachedImage.network(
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
                child: CachedImage.network(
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
          return const TrackListSkeleton(
            count: 10,
            scrollable: true,
            padding: EdgeInsets.all(16),
          );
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
  late Future<int> _yourPlays;
  bool _showAllSongs = false;
  static const int _popularCount = 5;

  @override
  void initState() {
    super.initState();
    _loadFuture = _loadArtist();
    _yourPlays = _loadYourPlays();
  }

  Future<int> _loadYourPlays() => ListeningStats.artistPlaysThisYear(
    artistName: widget.artistName,
    channelId: widget.artistId,
  ).catchError((Object _) => 0);

  @override
  void didUpdateWidget(covariant ArtistDetailsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artistId != widget.artistId) {
      _loadFuture = _loadArtist();
      _yourPlays = _loadYourPlays();
      _showAllSongs = false;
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

    var songs = _asMapList(artist['songs']?['results']);
    final mainId = _readString(artist['channelId']);
    if (songs.isEmpty && mainId.isNotEmpty && mainId != widget.artistId) {
      try {
        final main = Map<String, dynamic>.from(await ytmusic.getArtist(mainId));
        songs = _asMapList(main['songs']?['results']);
        Log.i('browse', 'artist ${widget.artistId}: songs taken from $mainId');
      } catch (error) {
        Log.w('browse', 'loading songs from the main channel failed', error);
      }
    }
    final playCounts = _attachViewCounts(songs);
    Future<List<Map<String, dynamic>>> releases(dynamic section) async {
      if (section is! Map) return const [];
      final shown = _asMapList(section['results']);
      final browseId = _readString(section['browseId']);
      final params = _readString(section['params']);
      if (browseId.isEmpty || params.isEmpty) return shown;
      try {
        final results = await ytmusic.getArtistAlbums(
          browseId,
          params,
          limit: 12,
        );
        final all = results
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        return all.isEmpty ? shown : all;
      } catch (error) {
        Log.w('browse', 'loading the full release list failed', error);
        return shown;
      }
    }

    final (albums, singles) = await (
      releases(artist['albums']),
      releases(artist['singles']),
    ).wait;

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
    final subscribers = _readString(data.artist['subscribers']);
    final views = _readString(data.artist['views']);
    final thumbnailUrl = _thumbnailUrl(data.artist);
    final name = cleanArtistName(
      _readString(data.artist['name'], widget.artistName),
    );
    final playback = context.read<PlaybackModel>();
    final isThisArtistPlaying = context.select<PlaybackModel, bool>(
      (p) => p.isPlaying && _isOneOfSongs(p.currentSongPath, data.songs),
    );
    final isShuffled = context.select<PlaybackModel, bool>((p) => p.isShuffled);
    final repeatMode = context.select<PlaybackModel, PlayerRepeatMode>(
      (p) => p.repeatMode,
    );
    final onHeader = colorScheme.onPrimaryContainer;

    final avatarPlaceholder = Container(
      color: onHeader.withValues(alpha: 0.12),
      child: Icon(Icons.person_rounded, color: onHeader, size: 72),
    );
    final avatar = Container(
      width: 180,
      height: 180,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 30,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipOval(
        child: thumbnailUrl.isEmpty
            ? avatarPlaceholder
            : CachedImage.network(
                thumbnailUrl,
                fit: BoxFit.cover,
                cacheWidth: 360,
                cacheHeight: 360,
                errorBuilder: (_, _, _) => avatarPlaceholder,
              ),
      ),
    );
    final stats = [subscribers, views].where((s) => s.isNotEmpty).join('  ·  ');

    return TintedHeader(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton.filledTonal(
            tooltip: 'Back',
            onPressed: widget.onBack,
            style: IconButton.styleFrom(
              backgroundColor: Colors.black.withValues(alpha: 0.2),
              foregroundColor: onHeader,
            ),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 28,
            runSpacing: 16,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              avatar,
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OverlineLabel(
                      'Artist',
                      color: onHeader.withValues(alpha: 0.8),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: onHeader,
                        fontSize: 56,
                        height: 1.05,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (stats.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        stats,
                        style: TextStyle(
                          color: onHeader.withValues(alpha: 0.85),
                          fontSize: 15,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (data.songs.isNotEmpty) ...[
                          FilledButton.icon(
                            onPressed: () => isThisArtistPlaying
                                ? playback.togglePlayPause()
                                : _playSongs(data.songs, shuffle: true),
                            style: FilledButton.styleFrom(
                              backgroundColor: colorScheme.primary,
                              foregroundColor: colorScheme.onPrimary,
                              minimumSize: const Size(0, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                            ),
                            icon: Icon(
                              isThisArtistPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                            label: Text(isThisArtistPlaying ? 'Pause' : 'Play'),
                          ),
                          ShuffleButton(
                            active: isShuffled,
                            onTap: playback.toggleShuffle,
                            onTinted: true,
                          ),
                          RepeatButton(
                            mode: repeatMode,
                            onTap: playback.cycleRepeatMode,
                            onTinted: true,
                          ),
                          const SizedBox(width: 4),
                        ],
                        YourPlaysChip(
                          plays: _yourPlays,
                          label: (n) =>
                              "You've played $name $n "
                              "${n == 1 ? 'time' : 'times'} this year ✨",
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Map<String, dynamic>? _latestRelease(_ArtistDetailsData data) {
    Map<String, dynamic>? best;
    var bestYear = -1;
    for (final item in [...data.albums, ...data.singles]) {
      final year = int.tryParse(_readString(item['year'])) ?? 0;
      if (year > bestYear) {
        bestYear = year;
        best = item;
      }
    }
    return best;
  }

  String _releaseSubtitle(Map<String, dynamic> item, _ArtistDetailsData data) {
    final type = _readString(item['type']);
    final kind = type.isNotEmpty
        ? type
        : (data.singles.contains(item) ? 'Single' : 'Album');
    final year = _readString(item['year']);
    return [kind, if (year.isNotEmpty) year].join(' · ');
  }

  void _openRelease(Map<String, dynamic> item) {
    final browseId = _readString(item['browseId']);
    if (browseId.isEmpty) return;
    widget.onOpenAlbum(
      browseId,
      _readString(item['title'], 'Album'),
      widget.artistId,
      cleanArtistName(widget.artistName),
    );
  }

  Widget _buildLatestReleaseCard(_ArtistDetailsData data) {
    final item = _latestRelease(data);
    if (item == null) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final cover = _thumbnailUrl(item);
    final placeholder = Container(
      color: colorScheme.surfaceContainerHighest,
      child: Icon(Icons.album_rounded, color: colorScheme.onSurfaceVariant),
    );
    return Material(
      color: colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openRelease(item),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 104,
                  height: 104,
                  child: cover.isEmpty
                      ? placeholder
                      : CachedImage.network(
                          cover,
                          fit: BoxFit.cover,
                          cacheWidth: 208,
                          errorBuilder: (_, _, _) => placeholder,
                        ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OverlineLabel('Latest release', color: colorScheme.primary),
                    const SizedBox(height: 6),
                    Text(
                      _readString(item['title'], 'Album'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _releaseSubtitle(item, data),
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAboutCard(_ArtistDetailsData data) {
    final description = _readString(data.artist['description']);
    if (description.isEmpty) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final name = cleanArtistName(
      _readString(data.artist['name'], widget.artistName),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'About',
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            description,
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 14,
              height: 1.5,
            ),
          ),
          TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: Text(name),
                content: SizedBox(
                  width: 560,
                  child: SingleChildScrollView(child: Text(description)),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            child: const Text('Read more'),
          ),
        ],
      ),
    );
  }

  Widget _buildPopularSection(_ArtistDetailsData data) {
    if (data.songs.isEmpty) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final shown = _showAllSongs
        ? data.songs
        : data.songs.take(_popularCount).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeading('Popular'),
        ...shown.map(_buildSongTile),
        if (data.songs.length > _popularCount)
          TextButton(
            onPressed: () => setState(() => _showAllSongs = !_showAllSongs),
            style: TextButton.styleFrom(
              foregroundColor: colorScheme.onSurfaceVariant,
            ),
            child: Text(
              _showAllSongs
                  ? 'Show less'
                  : 'Show all ${data.songs.length} songs',
            ),
          ),
      ],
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
                  child: CachedImage.network(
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

  Widget _buildAlbumCard(Map<String, dynamic> item, _ArtistDetailsData data) {
    return CoverCard(
      imageUrl: _thumbnailUrl(item),
      title: _readString(item['title'], 'Album'),
      subtitle: _releaseSubtitle(item, data),
      onTap: _readString(item['browseId']).isEmpty
          ? null
          : () => _openRelease(item),
    );
  }

  Widget _buildReleaseGrid(
    String title,
    List<Map<String, dynamic>> items,
    _ArtistDetailsData data,
  ) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeading(title),
          CoverGrid(
            children: [for (final item in items) _buildAlbumCard(item, data)],
          ),
        ],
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
          return const TrackListSkeleton(
            count: 10,
            scrollable: true,
            padding: EdgeInsets.all(16),
          );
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

        ArtworkScope.setImageUrl(context, _thumbnailUrl(data.artist));
        final latest = _buildLatestReleaseCard(data);
        final about = _buildAboutCard(data);
        final hasSide =
            _latestRelease(data) != null ||
            _readString(data.artist['description']).isNotEmpty;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(context, data),
              const SizedBox(height: 14),
              _buildSearchEngineToggle(context),
              const SizedBox(height: 18),
              LayoutBuilder(
                builder: (context, constraints) {
                  final popular = _buildPopularSection(data);
                  final side = Column(
                    children: [latest, const SizedBox(height: 16), about],
                  );
                  if (!hasSide) return popular;
                  if (constraints.maxWidth < 900) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [side, const SizedBox(height: 24), popular],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: popular),
                      const SizedBox(width: 24),
                      Expanded(
                        flex: 2,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 44),
                          child: side,
                        ),
                      ),
                    ],
                  );
                },
              ),
              _buildReleaseGrid('Albums', data.albums, data),
              _buildReleaseGrid('Singles & EPs', data.singles, data),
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
    this.onOpenAlbum,
  });

  final String albumId;
  final String albumTitle;
  final String artistId;
  final String artistName;
  final Future<YTMusic> ytmusicFuture;
  final VoidCallback onBack;
  final PlaySongCallback onPlaySong;
  final OpenArtistCallback onOpenArtist;
  final OpenAlbumCallback? onOpenAlbum;

  @override
  State<AlbumDetailsPage> createState() => _AlbumDetailsPageState();
}

class _AlbumDetailsPageState extends State<AlbumDetailsPage> {
  late Future<_AlbumDetailsData> _loadFuture;
  late final PlaybackModel _playback;
  List<Map<String, dynamic>> _queueSongs = [];
  String? _currentlyLoadingVideoId;
  Map<String, int> _yourSongPlays = const {};
  List<Map<String, dynamic>> _moreByArtist = const [];

  @override
  void initState() {
    super.initState();
    _playback = context.read<PlaybackModel>();
    _loadFuture = _loadAlbum();
  }

  Future<List<Map<String, dynamic>>> _loadMoreByArtist(String artistId) async {
    if (artistId.isEmpty) return const [];
    try {
      final ytmusic = await widget.ytmusicFuture;
      final artist = Map<String, dynamic>.from(
        await ytmusic.getArtist(artistId).timeout(const Duration(seconds: 4)),
      );
      final items = <Map<String, dynamic>>[
        ..._asMapList(artist['albums']?['results']),
        ..._asMapList(artist['singles']?['results']),
      ];
      return items
          .where((item) => _readString(item['browseId']) != widget.albumId)
          .toList();
    } catch (error) {
      Log.w('browse', 'loading more albums by artist failed', error);
      return const [];
    }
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
    final wantsMoreBy = widget.onOpenAlbum != null;
    final moreByFuture = wantsMoreBy && widget.artistId.isNotEmpty
        ? _loadMoreByArtist(widget.artistId)
        : null;
    final yourPlaysFuture = ListeningStats.songPlaysThisYear().catchError(
      (Object _) => const <String, int>{},
    );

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

    final (moreBy, yourPlays) = await (
      moreByFuture ??
          (wantsMoreBy
              ? _loadMoreByArtist(_artistIdFromAlbum(album))
              : Future.value(const <Map<String, dynamic>>[])),
      yourPlaysFuture,
    ).wait;
    _moreByArtist = moreBy;
    _yourSongPlays = yourPlays;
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

  String _albumDurationLabel(_AlbumDetailsData data) {
    final given = _readString(data.album['duration']);
    if (given.isNotEmpty) return given;
    var seconds = 0;
    for (final track in data.tracks) {
      seconds +=
          (track['duration_seconds'] as num?)?.toInt() ??
          (track['durationSeconds'] as num?)?.toInt() ??
          0;
    }
    if (seconds <= 0) return '';
    final minutes = (seconds / 60).round();
    return minutes >= 60
        ? '${minutes ~/ 60} h ${minutes % 60} min'
        : '$minutes min';
  }

  Widget _buildHeader(BuildContext context, _AlbumDetailsData data) {
    final colorScheme = Theme.of(context).colorScheme;
    final onHeader = colorScheme.onPrimaryContainer;
    final artistEntries = <({String name, String id})>[];
    final artists = data.album['artists'];
    if (artists is List) {
      for (final artist in artists) {
        if (artist is Map) {
          final name = _readString(artist['name']);
          if (name.isNotEmpty) {
            artistEntries.add((
              name: name,
              id: _readString(artist['id'], _artistIdFromAlbum(data.album)),
            ));
          }
        }
      }
    }

    final thumbnailUrl = _thumbnailUrl(data.album);
    final year = _readString(data.album['year']);
    final type = _readString(data.album['type'], 'Album');
    final description = _readString(data.album['description']);
    final totalViews = (data.album['totalViews'] as num?)?.toInt();
    final duration = _albumDurationLabel(data);
    final facts = [
      if (year.isNotEmpty) year,
      '${data.tracks.length} ${data.tracks.length == 1 ? 'song' : 'songs'}'
          '${duration.isEmpty ? '' : ', $duration'}',
      if (totalViews != null && totalViews > 0)
        '${_compactCount(totalViews)} plays',
    ].join(' · ');

    final coverPlaceholder = Container(
      color: onHeader.withValues(alpha: 0.12),
      child: Icon(Icons.album_rounded, color: onHeader, size: 64),
    );

    return TintedHeader(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton.filledTonal(
            tooltip: 'Back',
            onPressed: widget.onBack,
            style: IconButton.styleFrom(
              backgroundColor: Colors.black.withValues(alpha: 0.2),
              foregroundColor: onHeader,
            ),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 28,
            runSpacing: 16,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 34,
                      offset: const Offset(0, 16),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: thumbnailUrl.isEmpty
                      ? coverPlaceholder
                      : CachedImage.network(
                          thumbnailUrl,
                          fit: BoxFit.cover,
                          cacheWidth: 440,
                          cacheHeight: 440,
                          errorBuilder: (_, _, _) => coverPlaceholder,
                        ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OverlineLabel(type, color: onHeader.withValues(alpha: 0.8)),
                    const SizedBox(height: 6),
                    Text(
                      _readString(data.album['title'], widget.albumTitle),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: onHeader,
                        fontSize: 48,
                        height: 1.05,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 4,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final artist in artistEntries)
                          TextButton(
                            onPressed: artist.id.isEmpty
                                ? null
                                : () => widget.onOpenArtist(
                                    artist.id,
                                    artist.name,
                                  ),
                            style: TextButton.styleFrom(
                              foregroundColor: onHeader,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              textStyle: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            child: Text(cleanArtistName(artist.name)),
                          ),
                        Text(
                          facts,
                          style: TextStyle(
                            color: onHeader.withValues(alpha: 0.85),
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                    if (description.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: onHeader.withValues(alpha: 0.8),
                          fontSize: 13,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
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

  void _downloadAll(_AlbumDetailsData data) {
    final downloads = context.read<DownloadsProvider>();
    var started = 0;
    for (final song in _queueSongs) {
      final videoId = song['videoId'] as String? ?? '';
      if (videoId.isEmpty || downloads.isDownloaded(videoId)) continue;
      started++;
      unawaited(
        downloads.download(
          videoId: videoId,
          songName: song['title'] as String? ?? 'Unknown song',
          artistName: song['artist'] as String? ?? 'Unknown artist',
          artistId: song['artistId'] as String?,
        ),
      );
    }
    AppFlushbar.info(
      context,
      started == 0
          ? 'Every song here is already downloaded.'
          : 'Downloading $started ${started == 1 ? 'song' : 'songs'}…',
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
    final yourPlays = videoIds.fold<int>(
      0,
      (sum, id) => sum + (_yourSongPlays[id] ?? 0),
    );

    return Wrap(
      spacing: 6,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Tooltip(
          message: isThisAlbumPlaying ? 'Pause' : 'Play',
          child: Material(
            color: colorScheme.primary,
            shape: const CircleBorder(),
            elevation: 3,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: playableTracks.isEmpty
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
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Icon(
                  isThisAlbumPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: colorScheme.onPrimary,
                  size: 30,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        ShuffleButton(
          active: isShuffled,
          onTap: playableTracks.isEmpty ? null : _playback.toggleShuffle,
        ),
        RepeatButton(mode: repeatMode, onTap: _playback.cycleRepeatMode),
        IconButton(
          tooltip: 'Download all songs',
          onPressed: playableTracks.isEmpty ? null : () => _downloadAll(data),
          icon: Icon(
            Icons.download_rounded,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        if (yourPlays > 0) ...[
          const SizedBox(width: 8),
          Text(
            "You've played songs from here $yourPlays "
            "${yourPlays == 1 ? 'time' : 'times'} this year ✨",
            style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
          ),
        ],
      ],
    );
  }

  Widget _buildMoreByArtist(_AlbumDetailsData data) {
    final onOpenAlbum = widget.onOpenAlbum;
    if (onOpenAlbum == null) return const SizedBox.shrink();
    final artistId = _artistIdFromAlbum(data.album);
    final artistName = cleanArtistName(
      _artistNameFromTrack(
        data.tracks.isEmpty ? data.album : data.tracks.first,
      ),
    );
    final items = _moreByArtist;
    if (items.isEmpty) return const SizedBox.shrink();
    return Builder(
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.only(top: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(
                'More by $artistName',
                actionLabel: 'Open artist',
                onAction: artistId.isEmpty
                    ? null
                    : () => widget.onOpenArtist(artistId, artistName),
              ),
              CoverGrid(
                maxRows: 1,
                children: [
                  for (final item in items)
                    CoverCard(
                      imageUrl: _thumbnailUrl(item),
                      title: _readString(item['title'], 'Album'),
                      subtitle: _readString(item['year']),
                      onTap: () => onOpenAlbum(
                        _readString(item['browseId']),
                        _readString(item['title'], 'Album'),
                        artistId,
                        artistName,
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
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
    final yourPlays = _yourSongPlays[videoId] ?? 0;
    final isCurrent =
        videoId.isNotEmpty &&
        context.select<PlaybackModel, bool>(
          (p) => p.currentSongPath == 'yt:$videoId',
        );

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
          leading: SizedBox(
            width: 28,
            child: isCurrent
                ? Icon(Icons.graphic_eq_rounded, color: colorScheme.primary)
                : Text(
                    '${index + 1}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isCurrent ? colorScheme.primary : colorScheme.onSurface,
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
              if (yourPlays > 0) ...[
                Tooltip(
                  message: 'Your plays this year',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.headphones_rounded,
                        size: 14,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$yourPlays',
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
              ],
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
          return const TrackListSkeleton(
            count: 10,
            scrollable: true,
            padding: EdgeInsets.all(16),
          );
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
        ArtworkScope.setImageUrl(context, _thumbnailUrl(data.album));

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(context, data),
              const SizedBox(height: 16),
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
              _buildMoreByArtist(data),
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
  late Future<int> _yourPlays;

  @override
  void initState() {
    super.initState();
    _loadFuture = _load();
    _yourPlays = _loadYourPlays();
  }

  Future<int> _loadYourPlays() => ListeningStats.artistPlaysThisYear(
    artistName: widget.channelName,
    channelId: widget.channelId,
  ).catchError((Object _) => 0);

  @override
  void didUpdateWidget(covariant YoutubeChannelDetailsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.channelId != widget.channelId) {
      _loadFuture = _load();
      _yourPlays = _loadYourPlays();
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

    final onHeader = colorScheme.onPrimaryContainer;
    final avatarPlaceholder = Container(
      color: onHeader.withValues(alpha: 0.12),
      child: Icon(Icons.person_rounded, color: onHeader, size: 64),
    );

    return TintedHeader(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton.filledTonal(
            tooltip: 'Back',
            onPressed: widget.onBack,
            style: IconButton.styleFrom(
              backgroundColor: Colors.black.withValues(alpha: 0.2),
              foregroundColor: onHeader,
            ),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 28,
            runSpacing: 16,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Container(
                width: 180,
                height: 180,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 34,
                      offset: const Offset(0, 16),
                    ),
                  ],
                ),
                child: ClipOval(
                  child: thumbnailUrl.isEmpty
                      ? avatarPlaceholder
                      : CachedImage.network(
                          thumbnailUrl,
                          fit: BoxFit.cover,
                          cacheWidth: 360,
                          cacheHeight: 360,
                          errorBuilder: (_, _, _) => avatarPlaceholder,
                        ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OverlineLabel(
                      'Channel',
                      color: onHeader.withValues(alpha: 0.8),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      cleanArtistName(name),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: onHeader,
                        fontSize: 52,
                        height: 1.05,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subscriberCount.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        _formatSubscribers(subscriberCount),
                        style: TextStyle(
                          color: onHeader.withValues(alpha: 0.85),
                          fontSize: 15,
                        ),
                      ),
                    ],
                    if (description.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: onHeader.withValues(alpha: 0.8),
                          fontSize: 13,
                          height: 1.45,
                        ),
                      ),
                    ],
                    if (videos.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: () => isThisChannelPlaying
                                ? playback.togglePlayPause()
                                : _playVideos(videos, shuffle: true),
                            style: FilledButton.styleFrom(
                              backgroundColor: onHeader,
                              foregroundColor: colorScheme.primaryContainer,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 22,
                                vertical: 16,
                              ),
                            ),
                            icon: Icon(
                              isThisChannelPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                            label: Text(
                              isThisChannelPlaying ? 'Pause' : 'Play',
                            ),
                          ),
                          ShuffleButton(
                            active: isShuffled,
                            onTap: playback.toggleShuffle,
                            onTinted: true,
                          ),
                          RepeatButton(
                            mode: repeatMode,
                            onTap: playback.cycleRepeatMode,
                            onTinted: true,
                          ),
                          YourPlaysChip(
                            plays: _yourPlays,
                            label: (n) =>
                                "You've played ${cleanArtistName(name)} $n "
                                "${n == 1 ? 'time' : 'times'} this year ✨",
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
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
                  child: CachedImage.network(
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
          return const TrackListSkeleton(
            count: 10,
            scrollable: true,
            padding: EdgeInsets.all(16),
          );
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
        ArtworkScope.setImageUrl(
          context,
          (channel?['thumbnailUrl'] as String?) ?? '',
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                  child: CachedImage.network(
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
          return const TrackListSkeleton(
            count: 10,
            scrollable: true,
            padding: EdgeInsets.all(16),
          );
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
