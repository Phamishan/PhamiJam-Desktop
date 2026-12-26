import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/playlist_converter.dart';
import 'package:phamijam/services/song_match_service.dart';
import 'package:phamijam/services/spotify_playlist_service.dart';
import 'package:phamijam/widgets/cached_image.dart';
import 'package:phamijam/widgets/floating_player_inset.dart';
import 'package:phamijam/widgets/soundiiz_view.dart';

class ConverterPage extends StatefulWidget {
  const ConverterPage({
    super.key,
    required this.onBack,
    required this.onOpenPlaylist,
  });

  final VoidCallback onBack;
  final void Function(String playlistId) onOpenPlaylist;

  @override
  State<ConverterPage> createState() => _ConverterPageState();
}

class _ConverterPageState extends State<ConverterPage> {
  final PlaylistConverter _converter = PlaylistConverter.instance;
  final TextEditingController _linkController = TextEditingController();

  bool _showSoundiiz = false;
  bool _onlyProblems = false;

  @override
  void dispose() {
    _linkController.dispose();
    super.dispose();
  }

  void _convert() {
    final link = _linkController.text.trim();
    if (link.isEmpty || _converter.isSaving) return;
    setState(() => _onlyProblems = false);
    unawaited(_converter.start(link));
  }

  Future<void> _save() async {
    try {
      final saved = await _converter.save();
      _converter.clear();
      if (!mounted) return;
      AppFlushbar.success(
        context,
        'Playlist created with ${_songs(saved.added)}.',
      );
      widget.onOpenPlaylist(saved.id);
    } catch (error) {
      Log.e('converter', 'saving converted playlist failed', error);
      if (!mounted) return;
      AppFlushbar.error(context, "Couldn't save the playlist. Try again.");
    }
  }

  static String _songs(int count) => count == 1 ? '1 song' : '$count songs';

  static bool _isProblem(ConversionItem item) =>
      item.status == MatchStatus.unsure ||
      item.status == MatchStatus.notFound ||
      item.status == MatchStatus.failed;

  Widget _buildHeader(ColorScheme colorScheme) {
    return Row(
      children: [
        IconButton(
          onPressed: widget.onBack,
          icon: Icon(Icons.arrow_back_rounded, color: colorScheme.onSurface),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Import from Spotify',
            style: TextStyle(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 16),
        TextButton.icon(
          onPressed: () => setState(() => _showSoundiiz = true),
          icon: const Icon(Icons.open_in_new_rounded),
          label: const Text('Other services (Soundiiz)'),
        ),
      ],
    );
  }

  Widget _buildLinkField(ColorScheme colorScheme) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _linkController,
            onSubmitted: (_) => _convert(),
            style: TextStyle(color: colorScheme.onSurface),
            decoration: InputDecoration(
              hintText: 'Paste a Spotify playlist link...',
              hintStyle: TextStyle(
                color: colorScheme.onSurface.withValues(alpha: 0.6),
                fontSize: 14,
              ),
              prefixIcon: Icon(
                Icons.link_rounded,
                color: colorScheme.onSurfaceVariant,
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
        const SizedBox(width: 12),
        ElevatedButton.icon(
          onPressed: _converter.isLoading || _converter.isSaving
              ? null
              : _convert,
          icon: const Icon(Icons.swap_horiz_rounded),
          label: const Text('Convert'),
          style: ElevatedButton.styleFrom(foregroundColor: Colors.white),
        ),
      ],
    );
  }

  Widget _buildMessage(ColorScheme colorScheme, String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }

  Widget _buildSummary(ColorScheme colorScheme, SpotifyPlaylist playlist) {
    final items = _converter.items;
    final done = items.length - _converter.count(MatchStatus.waiting);
    final problems = items.where(_isProblem).length;
    final failed = _converter.count(MatchStatus.failed);
    final included = _converter.includedCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    playlist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _converter.isMatching
                        ? 'Finding songs on YouTube Music: '
                              '$done of ${items.length}'
                        : '$included of ${_songs(items.length)} selected',
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (failed > 0 && !_converter.isMatching) ...[
              TextButton.icon(
                onPressed: _converter.isSaving ? null : _converter.retryFailed,
                icon: const Icon(Icons.refresh_rounded),
                label: Text('Retry $failed failed'),
              ),
              const SizedBox(width: 8),
            ],
            ElevatedButton.icon(
              onPressed:
                  _converter.isMatching || _converter.isSaving || included == 0
                  ? null
                  : _save,
              icon: const Icon(Icons.playlist_add_check_rounded),
              label: Text(
                _converter.isSaving ? 'Saving...' : 'Save ${_songs(included)}',
              ),
              style: ElevatedButton.styleFrom(foregroundColor: Colors.white),
            ),
          ],
        ),
        if (_converter.isMatching) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: items.isEmpty ? null : done / items.length,
            minHeight: 3,
            borderRadius: BorderRadius.circular(2),
          ),
        ],
        if (playlist.mayBeCutOff) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Spotify only shares the first ${SpotifyPlaylist.maxTracks} '
                  'songs of a playlist. If yours is longer, split it into '
                  'smaller playlists on Spotify and convert each one.',
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
        if (problems > 0) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text('All · ${items.length}'),
                selected: !_onlyProblems,
                onSelected: (_) => setState(() => _onlyProblems = false),
              ),
              ChoiceChip(
                label: Text('Needs checking · $problems'),
                selected: _onlyProblems,
                onSelected: (_) => setState(() => _onlyProblems = true),
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),
      ],
    );
  }

  String _resultLabel(ConversionItem item) {
    switch (item.status) {
      case MatchStatus.waiting:
        return 'Waiting...';
      case MatchStatus.notFound:
        return 'Not found on YouTube Music';
      case MatchStatus.failed:
        return 'Search failed';
      case MatchStatus.matched:
      case MatchStatus.unsure:
        final song = item.selected!;
        return '${song.title} · ${song.artistLabel}';
    }
  }

  Widget _buildThumbnail(ColorScheme colorScheme, SongCandidate? song) {
    final fallback = SizedBox(
      width: 44,
      height: 44,
      child: Icon(
        Icons.music_note_rounded,
        color: colorScheme.onSurfaceVariant,
      ),
    );
    if (song == null || song.thumbnailUrl.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: CachedImage.network(
        song.thumbnailUrl,
        width: 44,
        height: 44,
        cacheWidth: 88,
        cacheHeight: 88,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '';
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _buildChangeButton(ColorScheme colorScheme, ConversionItem item) {
    return PopupMenuButton<SongCandidate>(
      enabled: !_converter.isSaving,
      tooltip: '',
      constraints: const BoxConstraints(minWidth: 460, maxWidth: 460),
      icon: Icon(
        Icons.arrow_drop_down_circle_outlined,
        color: colorScheme.onSurfaceVariant,
      ),
      onSelected: (candidate) => _converter.choose(item, candidate),
      itemBuilder: (_) => [
        for (final candidate in item.candidates)
          PopupMenuItem<SongCandidate>(
            value: candidate,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: _buildThumbnail(colorScheme, candidate),
              title: Text(
                candidate.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                [
                  candidate.artistLabel,
                  _formatDuration(candidate.durationSeconds),
                ].where((part) => part.isNotEmpty).join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: candidate.videoId == item.selected?.videoId
                  ? Icon(Icons.check_rounded, color: colorScheme.primary)
                  : null,
            ),
          ),
      ],
    );
  }

  Widget _buildItem(ColorScheme colorScheme, ConversionItem item) {
    final isUnsure = item.status == MatchStatus.unsure;
    final isMissing =
        item.status == MatchStatus.notFound ||
        item.status == MatchStatus.failed;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        child: ListTile(
          leading: _buildThumbnail(colorScheme, item.selected),
          title: Text(
            '${item.source.title} · ${item.source.artistLabel}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colorScheme.onSurface),
          ),
          subtitle: Text(
            isUnsure
                ? 'Is this right?  ${_resultLabel(item)}'
                : _resultLabel(item),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isMissing
                  ? colorScheme.error
                  : isUnsure
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
          ),
          trailing: item.selected == null
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (item.candidates.length > 1)
                      _buildChangeButton(colorScheme, item),
                    Checkbox(
                      value: item.included,
                      onChanged: _converter.isSaving
                          ? null
                          : (value) =>
                                _converter.setIncluded(item, value ?? false),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildBody(ColorScheme colorScheme) {
    if (_converter.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _converter.error;
    if (error != null) return _buildMessage(colorScheme, error);

    final playlist = _converter.playlist;
    if (playlist == null) {
      return _buildMessage(
        colorScheme,
        'On Spotify, open a public playlist, choose Share, then "Copy link to '
        'playlist" and paste it above.\nPhamiJam finds the songs on YouTube '
        'Music and saves them as a new playlist.',
      );
    }

    final hasProblems = _converter.items.any(_isProblem);
    final visible = _onlyProblems && hasProblems
        ? _converter.items.where(_isProblem).toList()
        : _converter.items;
    return Column(
      children: [
        _buildSummary(colorScheme, playlist),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.only(bottom: FloatingPlayerInset.of(context)),
            itemCount: visible.length,
            itemBuilder: (_, index) => _buildItem(colorScheme, visible[index]),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: _showSoundiiz
          ? SoundiizView(onBack: () => setState(() => _showSoundiiz = false))
          : ListenableBuilder(
              listenable: _converter,
              builder: (context, _) => Column(
                children: [
                  _buildHeader(colorScheme),
                  const SizedBox(height: 10),
                  _buildLinkField(colorScheme),
                  const SizedBox(height: 14),
                  Expanded(child: _buildBody(colorScheme)),
                ],
              ),
            ),
    );
  }
}
