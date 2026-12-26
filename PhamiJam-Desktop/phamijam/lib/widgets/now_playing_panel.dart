import 'package:flutter/material.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/widgets/artwork_theme.dart';
import 'package:phamijam/widgets/glass_surface.dart';
import 'package:phamijam/widgets/lyrics_view.dart';
import 'package:phamijam/widgets/queue_view.dart';
import 'package:provider/provider.dart';

const double kNowPlayingPanelWidth = 380;

enum NowPlayingTab { queue, lyrics }

class NowPlayingPanel extends StatelessWidget {
  const NowPlayingPanel({
    super.key,
    required this.tab,
    required this.onTabChanged,
    required this.onClose,
  });

  final NowPlayingTab tab;
  final ValueChanged<NowPlayingTab> onTabChanged;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final artworkColors = context.select<SettingsProvider, bool>(
      (s) => s.artworkColors,
    );
    final videoId = context.select<PlaybackModel, String>((playback) {
      if (playback.isRemoteControlling) {
        return playback.remoteSession?.currentTrack?['videoId'] as String? ??
            '';
      }
      final path = playback.currentSongPath ?? '';
      return path.startsWith('yt:') ? path.substring(3) : '';
    });
    final hasCover = videoId.isNotEmpty && !videoId.startsWith('drive:');

    return ArtworkTheme(
      imageUrl: artworkColors && hasCover
          ? 'https://i.ytimg.com/vi/$videoId/mqdefault.jpg'
          : null,
      child: Builder(builder: _buildPanel),
    );
  }

  Widget _buildPanel(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return GlassSurface(
      borderRadius: BorderRadius.circular(28),
      tint: colors.surfaceContainer.withValues(alpha: 0.9),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              colors.primary.withValues(alpha: 0.14),
              colors.primary.withValues(alpha: 0.02),
            ],
          ),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 10, 8),
              child: Row(
                children: [
                  _TabPill(
                    icon: Icons.queue_music_rounded,
                    label: 'Queue',
                    selected: tab == NowPlayingTab.queue,
                    onTap: () => onTabChanged(NowPlayingTab.queue),
                  ),
                  const SizedBox(width: 6),
                  _TabPill(
                    icon: Icons.lyrics_rounded,
                    label: 'Lyrics',
                    selected: tab == NowPlayingTab.lyrics,
                    onTap: () => onTabChanged(NowPlayingTab.lyrics),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: onClose,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: tab == NowPlayingTab.queue
                  ? const QueueView()
                  : const LyricsView(),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = selected ? colors.onPrimary : colors.onSurfaceVariant;
    return Material(
      color: selected
          ? colors.primary
          : colors.onSurface.withValues(alpha: 0.06),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: selected ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: foreground),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  color: foreground,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PanelMessage extends StatelessWidget {
  const PanelMessage({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 28, color: colors.primary),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.onSurface,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (detail != null) ...[
              const SizedBox(height: 6),
              Text(
                detail!,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}
