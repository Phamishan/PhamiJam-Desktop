import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/models/play_event.dart';
import 'package:phamijam/providers/liked_songs_provider.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/discover_service.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/mixed_playlist_service.dart';
import 'package:phamijam/widgets/page_header.dart';
import 'package:phamijam/widgets/cached_image.dart';
import 'package:phamijam/widgets/floating_player_inset.dart';
import 'package:phamijam/widgets/music_browse_pages.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({
    super.key,
    required this.onPlaySongs,
    required this.onOpenPlaylist,
  });

  final void Function(List<Map<String, dynamic>> songs, int index) onPlaySongs;
  final void Function(String playlistId) onOpenPlaylist;

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  static const String _countryKey = 'phamijam.discover_country';

  late Future<List<PlayEvent>> _seeds;

  ChartsPage? _charts;
  bool _chartsFailed = false;
  String? _country;
  int _chartIndex = 0;
  PlayEvent? _openMix;
  List<Map<String, dynamic>>? _songs;
  bool _songsFailed = false;
  bool _isSaving = false;
  int _load = 0;

  @override
  void initState() {
    super.initState();
    _seeds = DiscoverService.fetchMixSeeds();
    unawaited(_restoreCountry());
  }

  Future<void> _restoreCountry() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    _country = prefs.getString(_countryKey);
    await _loadCharts();
  }

  Future<void> _loadCharts() async {
    final load = ++_load;
    setState(() {
      _charts = null;
      _chartsFailed = false;
      _songs = null;
      _songsFailed = false;
    });
    try {
      final charts = await DiscoverService.fetchCharts(country: _country);
      if (!mounted || load != _load) return;
      setState(() {
        _charts = charts;
        _chartIndex = 0;
        _chartsFailed = charts.charts.isEmpty;
      });
      if (charts.charts.isNotEmpty) await _loadSongs();
    } catch (error) {
      Log.w('discover', 'loading charts failed', error);
      if (!mounted || load != _load) return;
      setState(() => _chartsFailed = true);
    }
  }

  Future<void> _loadSongs() async {
    final load = ++_load;
    final mix = _openMix;
    final charts = _charts?.charts ?? const <Chart>[];
    if (mix == null && _chartIndex >= charts.length) return;
    setState(() {
      _songs = null;
      _songsFailed = false;
    });
    try {
      final songs = mix != null
          ? await DiscoverService.fetchMix(mix)
          : await DiscoverService.fetchChartSongs(
              charts[_chartIndex].playlistId,
            );
      if (!mounted || load != _load) return;
      setState(() => _songs = songs);
    } catch (error) {
      Log.w('discover', 'loading songs failed', error);
      if (!mounted || load != _load) return;
      setState(() => _songsFailed = true);
    }
  }

  void _refresh() {
    DiscoverService.clearCache();
    setState(() => _seeds = DiscoverService.fetchMixSeeds());
    unawaited(_loadCharts());
  }

  Future<void> _selectCountry(String code) async {
    if (code == _charts?.selectedCountry) return;
    _country = code;
    unawaited(_loadCharts());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_countryKey, code);
  }

  void _selectChart(int index) {
    if (index == _chartIndex) return;
    _chartIndex = index;
    unawaited(_loadSongs());
  }

  void _setOpenMix(PlayEvent? mix) {
    _openMix = mix;
    if (mix == null && _charts == null) {
      unawaited(_loadCharts());
      return;
    }
    unawaited(_loadSongs());
  }

  String _mixTitle(PlayEvent seed) => '${cleanArtistName(seed.artist)} mix';

  Future<void> _saveMix(PlayEvent seed) async {
    final songs = _songs;
    if (songs == null || songs.isEmpty || _isSaving) return;
    setState(() => _isSaving = true);
    try {
      final id = await MixedPlaylistService.create(_mixTitle(seed));
      await MixedPlaylistService.addTracks(
        id,
        songs.map(MixedPlaylistService.trackFromSong).toList(),
      );
      if (!mounted) return;
      AppFlushbar.success(context, 'Saved "${_mixTitle(seed)}"');
      widget.onOpenPlaylist(id);
    } catch (error) {
      Log.e('discover', 'saving mix failed', error);
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppFlushbar.error(context, "Couldn't save the mix. Try again.");
    }
  }

  Widget _buildSectionTitle(ColorScheme colorScheme, String title) => Text(
    title,
    style: TextStyle(
      color: colorScheme.onSurface,
      fontSize: 20,
      fontWeight: FontWeight.w700,
    ),
  );

  Widget _buildMixes(ColorScheme colorScheme) {
    return FutureBuilder<List<PlayEvent>>(
      future: _seeds,
      builder: (context, snapshot) {
        final seeds = snapshot.data;
        if (seeds == null || seeds.isEmpty) {
          final waiting =
              snapshot.connectionState != ConnectionState.done &&
              !snapshot.hasError;
          return Text(
            waiting
                ? 'Looking at what you play...'
                : 'Play some songs, and mixes based on them show up here.',
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          );
        }
        return SizedBox(
          height: 200,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: seeds.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, index) => _buildMixCard(colorScheme, seeds[index]),
          ),
        );
      },
    );
  }

  Widget _buildMixCard(ColorScheme colorScheme, PlayEvent seed) {
    return SizedBox(
      width: 150,
      child: Material(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _setOpenMix(seed),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildCover(colorScheme, seed.thumbnailUrl, 130),
                const SizedBox(height: 8),
                Text(
                  _mixTitle(seed),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'From ${seed.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCover(ColorScheme colorScheme, String url, double size) {
    final fallback = Container(
      width: size,
      height: size,
      color: colorScheme.surfaceContainerHigh,
      child: Icon(
        Icons.music_note_rounded,
        color: colorScheme.onSurfaceVariant,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: url.isEmpty
          ? fallback
          : CachedImage.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheHeight: (size * 2).round(),
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }

  Widget _buildPlayButton() {
    final songs = _songs;
    return ElevatedButton.icon(
      onPressed: songs == null || songs.isEmpty
          ? null
          : () => widget.onPlaySongs(songs, 0),
      icon: const Icon(Icons.play_arrow_rounded),
      label: const Text('Play'),
      style: ElevatedButton.styleFrom(foregroundColor: Colors.white),
    );
  }

  Widget _buildChartsHeader(ColorScheme colorScheme) {
    final charts = _charts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _buildSectionTitle(colorScheme, 'Charts'),
            const SizedBox(width: 16),
            if (charts != null && charts.countries.isNotEmpty)
              DropdownButton<String>(
                value:
                    charts.countries.any(
                      (c) => c.code == charts.selectedCountry,
                    )
                    ? charts.selectedCountry
                    : null,
                underline: const SizedBox.shrink(),
                borderRadius: BorderRadius.circular(12),
                menuMaxHeight: 400,
                onChanged: (code) {
                  if (code != null) unawaited(_selectCountry(code));
                },
                items: [
                  for (final country in charts.countries)
                    DropdownMenuItem(
                      value: country.code,
                      child: Text(country.name),
                    ),
                ],
              ),
            const Spacer(),
            if (charts != null && charts.charts.isNotEmpty) _buildPlayButton(),
          ],
        ),
        if (charts != null && charts.charts.length > 1) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (index, chart) in charts.charts.indexed)
                ChoiceChip(
                  label: Text(chart.title),
                  selected: index == _chartIndex,
                  onSelected: (_) => _selectChart(index),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildMixHeader(ColorScheme colorScheme, PlayEvent seed) {
    return Row(
      children: [
        IconButton(
          onPressed: () => _setOpenMix(null),
          icon: Icon(Icons.arrow_back_rounded, color: colorScheme.onSurface),
        ),
        const SizedBox(width: 8),
        _buildCover(colorScheme, seed.thumbnailUrl, 64),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _mixTitle(seed),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'Songs that go well with ${seed.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        TextButton.icon(
          onPressed: _songs == null || _isSaving ? null : () => _saveMix(seed),
          icon: const Icon(Icons.playlist_add_rounded),
          label: const Text('Save as playlist'),
        ),
        const SizedBox(width: 8),
        _buildPlayButton(),
      ],
    );
  }

  Widget _buildSongsSliver(ColorScheme colorScheme) {
    final failed = _openMix == null
        ? _chartsFailed || _songsFailed
        : _songsFailed;
    if (failed) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Text(
                "Couldn't load these songs.",
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _openMix == null && _chartsFailed
                    ? _loadCharts
                    : _loadSongs,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }
    final songs = _songs;
    if (songs == null) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (songs.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Text(
              'No songs here right now.',
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          ),
        ),
      );
    }
    return SliverList.builder(
      itemCount: songs.length,
      itemBuilder: (context, index) => _DiscoverSongTile(
        song: songs[index],
        number: index + 1,
        cover: _buildCover(
          colorScheme,
          '${songs[index]['thumbnailUrl'] ?? ''}',
          48,
        ),
        onTap: () => widget.onPlaySongs(songs, index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final mix = _openMix;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: CustomScrollView(
        key: ValueKey(mix?.videoId ?? 'overview'),
        slivers: [
          if (mix != null)
            SliverToBoxAdapter(child: _buildMixHeader(colorScheme, mix))
          else ...[
            SliverToBoxAdapter(
              child: PageHeader(
                title: 'Discover',
                trailing: [
                  PageHeaderButton(
                    icon: Icons.refresh_rounded,
                    tooltip: 'Refresh',
                    onPressed: _refresh,
                  ),
                ],
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: kPageSearchGap)),
            SliverToBoxAdapter(
              child: _buildSectionTitle(colorScheme, 'Made for you'),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 10)),
            SliverToBoxAdapter(child: _buildMixes(colorScheme)),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
            SliverToBoxAdapter(child: _buildChartsHeader(colorScheme)),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          _buildSongsSliver(colorScheme),
          SliverToBoxAdapter(
            child: SizedBox(height: 12 + FloatingPlayerInset.of(context)),
          ),
        ],
      ),
    );
  }
}

class _DiscoverSongTile extends StatelessWidget {
  const _DiscoverSongTile({
    required this.song,
    required this.number,
    required this.cover,
    required this.onTap,
  });

  final Map<String, dynamic> song;
  final int number;
  final Widget cover;
  final VoidCallback onTap;

  static String _formatDuration(int seconds) =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final videoId = '${song['videoId']}';
    final title = '${song['title']}';
    final artist = '${song['artist']}';
    final seconds = (song['durationSeconds'] as int?) ?? 0;
    final isPlaying = context.select<PlaybackModel, bool>(
      (playback) => playback.currentYouTubeVideoId == videoId,
    );
    final isLiked = context.select<LikedSongsProvider, bool>(
      (liked) => liked.isLiked(videoId),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: wrapSongTileWithContextMenu(
        context: context,
        videoId: videoId,
        title: title,
        artist: artist,
        thumbnailUrl: '${song['thumbnailUrl'] ?? ''}',
        durationSeconds: seconds,
        child: Material(
          color: isPlaying
              ? colorScheme.surfaceContainerHigh
              : colorScheme.surface,
          borderRadius: BorderRadius.circular(8),
          child: ListTile(
            onTap: onTap,
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 32,
                  child: Text(
                    '$number',
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                ),
                cover,
              ],
            ),
            title: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isPlaying ? colorScheme.primary : colorScheme.onSurface,
              ),
            ),
            subtitle: Text(
              artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (seconds > 0)
                  Text(
                    _formatDuration(seconds),
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                IconButton(
                  onPressed: () =>
                      context.read<LikedSongsProvider>().toggleLike(song),
                  icon: Icon(
                    isLiked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: isLiked
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
