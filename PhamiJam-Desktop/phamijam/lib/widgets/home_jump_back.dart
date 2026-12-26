import 'package:flutter/material.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/services/wrapped_stats.dart';
import 'package:phamijam/widgets/artwork_theme.dart';
import 'package:phamijam/widgets/cached_image.dart';
import 'package:phamijam/widgets/page_design.dart';
import 'package:provider/provider.dart';

class HomeStatsStrip extends StatelessWidget {
  const HomeStatsStrip({super.key, required this.stats, required this.onTap});

  final Future<WrappedStats>? stats;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FutureBuilder<WrappedStats>(
      future: stats,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null || data.isEmpty) return const SizedBox.shrink();
        final artist = data.topArtists.isEmpty ? null : data.topArtists.first;
        final song = data.topTracks.isEmpty ? null : data.topTracks.first;
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Material(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _StatText(
                        caption: 'Last 7 days',
                        value: '${data.totalMinutes} min',
                        accent: true,
                      ),
                    ),
                    if (artist != null)
                      Expanded(
                        flex: 5,
                        child: _StatWithImage(
                          imageUrl: artist.thumbnailUrl,
                          round: true,
                          caption: 'Top artist',
                          value: artist.name,
                        ),
                      ),
                    if (song != null)
                      Expanded(
                        flex: 5,
                        child: _StatWithImage(
                          imageUrl: song.thumbnailUrl,
                          round: false,
                          caption: 'Top song',
                          value: song.name,
                        ),
                      ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StatWithImage extends StatelessWidget {
  const _StatWithImage({
    required this.imageUrl,
    required this.round,
    required this.caption,
    required this.value,
  });

  final String imageUrl;
  final bool round;
  final String caption;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = Container(
      color: colors.surfaceContainerHighest,
      child: Icon(
        round ? Icons.person_rounded : Icons.music_note_rounded,
        size: 18,
        color: colors.onSurfaceVariant,
      ),
    );
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(round ? 999 : 8),
          child: SizedBox(
            width: 40,
            height: 40,
            child: imageUrl.isEmpty
                ? placeholder
                : CachedImage.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    cacheWidth: 96,
                    errorBuilder: (_, _, _) => placeholder,
                  ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatText(caption: caption, value: value),
        ),
        const SizedBox(width: 8),
      ],
    );
  }
}

class _StatText extends StatelessWidget {
  const _StatText({
    required this.caption,
    required this.value,
    this.accent = false,
  });

  final String caption;
  final String value;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          caption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: accent ? colors.primary : colors.onSurface,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class JumpBackPlaylist {
  const JumpBackPlaylist({
    required this.key,
    required this.title,
    required this.coverUrl,
    required this.songCount,
  });

  final String key;
  final String title;
  final String coverUrl;
  final int songCount;
}

class JumpBackCard extends StatelessWidget {
  const JumpBackCard({
    super.key,
    required this.playlist,
    required this.onOpen,
    required this.onStart,
    required this.onPlayPause,
  });

  final JumpBackPlaylist playlist;
  final VoidCallback onOpen;
  final VoidCallback onStart;
  final VoidCallback onPlayPause;

  @override
  Widget build(BuildContext context) {
    final artworkColors = context.select<SettingsProvider, bool>(
      (s) => s.artworkColors,
    );
    final state = context.select<PlaybackModel, _PlayerState>(
      (p) => _PlayerState(
        isCurrent:
            (p.currentSongPath ?? '').isNotEmpty &&
            p.queuePlaylistKey == playlist.key,
        currentTitle: p.songName,
        isPlaying: p.isPlaying,
        shuffle: p.isShuffled,
        repeatMode: p.repeatMode,
      ),
    );
    final playback = context.read<PlaybackModel>();
    final isCurrent = state.isCurrent;
    final isPlaying = isCurrent && state.isPlaying;
    final subtitle = isCurrent && state.currentTitle.isNotEmpty
        ? state.currentTitle
        : '${playlist.songCount} ${playlist.songCount == 1 ? 'song' : 'songs'}';
    final coverUrl = playlist.coverUrl;

    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: ArtworkTheme(
        imageUrl: artworkColors && coverUrl.isNotEmpty ? coverUrl : null,
        child: Builder(
          builder: (context) {
            final colors = Theme.of(context).colorScheme;
            final onCard = colors.onPrimaryContainer;
            final placeholder = Container(
              color: onCard.withValues(alpha: 0.12),
              child: Icon(Icons.queue_music_rounded, size: 36, color: onCard),
            );
            final cover = ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: 88,
                height: 88,
                child: coverUrl.isEmpty
                    ? placeholder
                    : CachedImage.network(
                        coverUrl,
                        fit: BoxFit.cover,
                        cacheWidth: 200,
                        errorBuilder: (_, _, _) => placeholder,
                      ),
              ),
            );
            final info = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                OverlineLabel(
                  isPlaying ? 'Playing from' : 'Jump back in',
                  color: onCard.withValues(alpha: 0.8),
                ),
                const SizedBox(height: 4),
                Text(
                  playlist.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: onCard,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: onCard.withValues(alpha: 0.8),
                    fontSize: 14,
                  ),
                ),
              ],
            );
            Widget skip(IconData icon, Future<void> Function() action) =>
                IconButton(
                  tooltip: '',
                  iconSize: 30,
                  onPressed: isCurrent ? action : null,
                  icon: Icon(
                    icon,
                    color: isCurrent ? onCard : onCard.withValues(alpha: 0.35),
                  ),
                );
            final transport = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                skip(Icons.skip_previous_rounded, playback.playPrevious),
                const SizedBox(width: 4),
                IconButton.filled(
                  tooltip: '',
                  iconSize: 32,
                  style: IconButton.styleFrom(
                    fixedSize: const Size.square(56),
                    backgroundColor: onCard,
                    foregroundColor: colors.primaryContainer,
                  ),
                  onPressed: isCurrent ? onPlayPause : onStart,
                  icon: Icon(
                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  ),
                ),
                const SizedBox(width: 4),
                skip(Icons.skip_next_rounded, playback.playNext),
              ],
            );
            final modes = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ShuffleButton(
                  dense: true,
                  onTinted: true,
                  active: state.shuffle,
                  onTap: playback.toggleShuffle,
                ),
                const SizedBox(width: 8),
                RepeatButton(
                  dense: true,
                  onTinted: true,
                  mode: state.repeatMode,
                  onTap: playback.cycleRepeatMode,
                ),
              ],
            );
            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: onOpen,
                child: TintedHeader(
                  padding: const EdgeInsets.all(18),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth < 720) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                cover,
                                const SizedBox(width: 16),
                                Expanded(child: info),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: modes,
                                  ),
                                ),
                                transport,
                              ],
                            ),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          cover,
                          const SizedBox(width: 18),
                          Expanded(child: info),
                          const SizedBox(width: 16),
                          modes,
                          const SizedBox(width: 20),
                          transport,
                        ],
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PlayerState {
  const _PlayerState({
    required this.isCurrent,
    required this.currentTitle,
    required this.isPlaying,
    required this.shuffle,
    required this.repeatMode,
  });

  final bool isCurrent;
  final String currentTitle;
  final bool isPlaying;
  final bool shuffle;
  final PlayerRepeatMode repeatMode;

  @override
  bool operator ==(Object other) =>
      other is _PlayerState &&
      other.isCurrent == isCurrent &&
      other.currentTitle == currentTitle &&
      other.isPlaying == isPlaying &&
      other.shuffle == shuffle &&
      other.repeatMode == repeatMode;

  @override
  int get hashCode =>
      Object.hash(isCurrent, currentTitle, isPlaying, shuffle, repeatMode);
}
