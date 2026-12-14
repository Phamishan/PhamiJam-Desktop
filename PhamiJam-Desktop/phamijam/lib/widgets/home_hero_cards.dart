import 'package:flutter/material.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/models/friend_activity_item.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/wrapped_stats.dart';
import 'package:phamijam/widgets/artwork_theme.dart';
import 'package:phamijam/widgets/cached_image.dart';
import 'package:phamijam/widgets/page_design.dart';
import 'package:provider/provider.dart';

class ContinueListeningCard extends StatelessWidget {
  const ContinueListeningCard({
    super.key,
    required this.onPlayPause,
    required this.onOpenQueue,
  });

  final VoidCallback onPlayPause;
  final VoidCallback onOpenQueue;

  @override
  Widget build(BuildContext context) {
    final playback = context.watch<PlaybackModel>();
    final artworkColors = context.select<SettingsProvider, bool>(
      (s) => s.artworkColors,
    );
    final path = playback.currentSongPath ?? '';
    if (path.isEmpty) return const SizedBox.shrink();

    final videoId =
        playback.currentYouTubeVideoId ??
        (path.startsWith('yt:') ? path.substring(3) : null);
    final coverUrl = (videoId == null || videoId.isEmpty)
        ? null
        : 'https://i.ytimg.com/vi/$videoId/mqdefault.jpg';
    final coverBytes = playback.coverImageBytes;
    final duration = playback.duration ?? Duration.zero;
    final progress = playback.displayedProgress;
    final fraction = duration.inMilliseconds <= 0
        ? 0.0
        : (progress.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);

    return ArtworkTheme(
      imageUrl: artworkColors ? coverUrl : null,
      child: Builder(
        builder: (context) {
          final colors = Theme.of(context).colorScheme;
          final cover = ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 148,
              height: 148,
              child: coverUrl != null
                  ? CachedImage.network(
                      coverUrl,
                      fit: BoxFit.cover,
                      cacheWidth: 300,
                      errorBuilder: (_, _, _) => _coverPlaceholder(colors),
                    )
                  : (coverBytes != null && coverBytes.isNotEmpty)
                  ? Image.memory(coverBytes, fit: BoxFit.cover)
                  : _coverPlaceholder(colors),
            ),
          );
          return TintedHeader(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                cover,
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OverlineLabel(
                        playback.isPlaying
                            ? 'Now playing'
                            : 'Continue listening',
                        color: colors.onPrimaryContainer.withValues(alpha: 0.8),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        playback.songName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        cleanArtistName(playback.artistName),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          color: colors.onPrimaryContainer.withValues(
                            alpha: 0.85,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: fraction,
                          minHeight: 4,
                          color: colors.onPrimaryContainer,
                          backgroundColor: colors.onPrimaryContainer.withValues(
                            alpha: 0.2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: onPlayPause,
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.onPrimaryContainer,
                              foregroundColor: colors.primaryContainer,
                            ),
                            icon: Icon(
                              playback.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                            label: Text(
                              playback.isPlaying ? 'Pause' : 'Resume',
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: onOpenQueue,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colors.onPrimaryContainer,
                              side: BorderSide(
                                color: colors.onPrimaryContainer.withValues(
                                  alpha: 0.4,
                                ),
                              ),
                            ),
                            icon: const Icon(Icons.queue_music_rounded),
                            label: const Text('Open queue'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  static Widget _coverPlaceholder(ColorScheme colors) => Container(
    color: colors.onPrimaryContainer.withValues(alpha: 0.12),
    child: Icon(
      Icons.music_note_rounded,
      size: 48,
      color: colors.onPrimaryContainer,
    ),
  );
}

class RecentFavouritesCard extends StatelessWidget {
  const RecentFavouritesCard({
    super.key,
    required this.stats,
    required this.onOpenJamstats,
  });

  final Future<WrappedStats> stats;
  final VoidCallback onOpenJamstats;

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
        return Material(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onOpenJamstats,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: OverlineLabel(
                          'Jamstats ✨ last 7 days',
                          color: colors.primary,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (artist != null)
                    _FavouriteRow(
                      imageUrl: artist.thumbnailUrl,
                      round: true,
                      caption: 'Top artist · ${artist.plays} plays',
                      title: artist.name,
                    ),
                  if (artist != null && song != null)
                    const SizedBox(height: 12),
                  if (song != null)
                    _FavouriteRow(
                      imageUrl: song.thumbnailUrl,
                      round: false,
                      caption: 'Top song · ${song.plays} plays',
                      title: song.name,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FavouriteRow extends StatelessWidget {
  const _FavouriteRow({
    required this.imageUrl,
    required this.round,
    required this.caption,
    required this.title,
  });

  final String imageUrl;
  final bool round;
  final String caption;
  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = Container(
      color: colors.surfaceContainerHighest,
      child: Icon(
        round ? Icons.person_rounded : Icons.music_note_rounded,
        color: colors.onSurfaceVariant,
      ),
    );
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(round ? 999 : 10),
          child: SizedBox(
            width: 56,
            height: 56,
            child: imageUrl.isEmpty
                ? placeholder
                : CachedImage.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    cacheWidth: 112,
                    errorBuilder: (_, _, _) => placeholder,
                  ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                caption,
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
              ),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class FriendsListeningPanel extends StatelessWidget {
  const FriendsListeningPanel({
    super.key,
    required this.feed,
    required this.onOpenFriend,
    required this.onSeeAll,
  });

  final Future<List<FriendActivityItem>> feed;
  final void Function(String uid) onOpenFriend;
  final VoidCallback onSeeAll;

  static String _ago(DateTime when) {
    final diff = DateTime.now().difference(when);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FutureBuilder<List<FriendActivityItem>>(
      future: feed,
      builder: (context, snapshot) {
        final seen = <String>{};
        final latest = [
          for (final item in snapshot.data ?? const <FriendActivityItem>[])
            if (seen.add(item.friend.uid)) item,
        ].take(4).toList();
        if (latest.isEmpty) return const SizedBox.shrink();
        return Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Friends listening',
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: onSeeAll,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.onSurfaceVariant,
                    ),
                    child: const Text('See all'),
                  ),
                ],
              ),
              for (final item in latest)
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onOpenFriend(item.friend.uid),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: colors.surfaceContainerHighest,
                          foregroundImage: (item.friend.photoUrl ?? '').isEmpty
                              ? null
                              : CachedImage.provider(item.friend.photoUrl!),
                          child: Text(
                            item.friend.displayName.isEmpty
                                ? '?'
                                : item.friend.displayName[0].toUpperCase(),
                            style: TextStyle(color: colors.onSurface),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.friend.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${item.event.title} · '
                                '${cleanArtistName(item.event.artist)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _ago(item.event.startedAt),
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
