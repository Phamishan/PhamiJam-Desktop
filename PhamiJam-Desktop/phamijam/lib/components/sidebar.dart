import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_context_menu/flutter_context_menu.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/components/remote_control_badge.dart';
import 'package:phamijam/providers/playlist_pin_provider.dart';
import 'package:phamijam/widgets/cached_image.dart';
import 'package:phamijam/widgets/glass_surface.dart';
import 'package:phamijam/widgets/quick_access_row.dart';
import 'package:phamijam/widgets/scrim_icon_button.dart';
import 'package:provider/provider.dart';

class Sidebar extends StatelessWidget {
  const Sidebar({
    super.key,
    required this.onTabSelected,
    this.pinnedPlaylists = const [],
    this.videoCover,
    this.onOpenFullscreenVideo,
  });

  final ValueChanged<String> onTabSelected;
  final List<PinnedPlaylist> pinnedPlaylists;
  final Widget? videoCover;
  final VoidCallback? onOpenFullscreenVideo;

  Widget _tab(
    ColorScheme colorScheme,
    IconData icon,
    String label,
    String tab,
  ) {
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        leading: Icon(icon, color: colorScheme.onSurface),
        title: Text(label, style: TextStyle(color: colorScheme.onSurface)),
        onTap: () => onTabSelected(tab),
      ),
    );
  }

  Widget _pinnedPlaylist(
    BuildContext context,
    ColorScheme colorScheme,
    PinnedPlaylist playlist,
  ) {
    final fallback = Container(
      color: colorScheme.primary.withValues(alpha: 0.2),
      child: Icon(
        playlist.mixed
            ? Icons.library_music_rounded
            : Icons.playlist_play_rounded,
        color: colorScheme.primary,
        size: 18,
      ),
    );
    return ContextMenuRegion<String>(
      contextMenu: ContextMenu(
        borderRadius: BorderRadius.circular(12),
        entries: const [
          MenuItem<String>(
            value: 'unpin',
            icon: Icon(Icons.push_pin_outlined),
            label: Text('Unpin playlist'),
          ),
        ],
      ),
      onItemSelected: (value) {
        if (value != 'unpin') return;
        context.read<PlaylistPinProvider>().togglePin(playlist.pinKey);
      },
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: 32,
              height: 32,
              child: playlist.coverUrl.isEmpty
                  ? fallback
                  : CachedImage.network(
                      playlist.coverUrl,
                      fit: BoxFit.cover,
                      cacheHeight: 64,
                      errorBuilder: (_, _, _) => fallback,
                    ),
            ),
          ),
          title: Text(
            playlist.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colorScheme.onSurface),
          ),
          onTap: playlist.onTap,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 0, 10),
      child: GlassSurface(
        borderRadius: BorderRadius.circular(28),
        child: SizedBox(
          width: 200,
          height: double.infinity,
          child: ListTileTheme(
            shape: const StadiumBorder(),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            horizontalTitleGap: 12,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(8, 20, 8, 12),
                    children: [
                      _tab(
                        colorScheme,
                        Icons.library_music_rounded,
                        'Library',
                        'playlists',
                      ),
                      _tab(
                        colorScheme,
                        Icons.favorite_rounded,
                        'Liked Songs',
                        'liked',
                      ),
                      _tab(
                        colorScheme,
                        Icons.folder_rounded,
                        'Google Drive',
                        'google_drive',
                      ),
                      _tab(
                        colorScheme,
                        Icons.explore_rounded,
                        'Discover',
                        'discover',
                      ),
                      _tab(
                        colorScheme,
                        Icons.bar_chart_rounded,
                        'Jamstats',
                        'jamstats',
                      ),
                      Divider(
                        color: colorScheme.onSurface.withValues(alpha: 0.12),
                        thickness: 1,
                        indent: 12,
                        endIndent: 12,
                      ),
                      if (pinnedPlaylists.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                          child: Text(
                            'Quick access',
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        for (final playlist in pinnedPlaylists)
                          _pinnedPlaylist(context, colorScheme, playlist),
                      ],
                    ],
                  ),
                ),
                Selector<
                  PlaybackModel,
                  (Uint8List?, PlaybackEngine, bool, String?)
                >(
                  selector: (context, playback) => (
                    playback.coverImageBytes,
                    playback.engine,
                    playback.isRemoteControlling,
                    playback.remoteSession?.deviceName,
                  ),
                  builder: (context, data, child) {
                    final coverBytes = data.$1;
                    final engine = data.$2;
                    final isRemoteControlling = data.$3;
                    final remoteDeviceName = data.$4;
                    final showingVideo =
                        engine == PlaybackEngine.youtube && videoCover != null;
                    final canOpenFullscreen =
                        showingVideo &&
                        !isRemoteControlling &&
                        onOpenFullscreenVideo != null;
                    return Container(
                      margin: EdgeInsets.only(bottom: 20),
                      width: 160,
                      height: 160,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: SizedBox(
                              width: 160,
                              height: 160,
                              child: showingVideo
                                  ? FittedBox(
                                      fit: BoxFit.cover,
                                      child: SizedBox(
                                        width: 284,
                                        height: 160,
                                        child: videoCover!,
                                      ),
                                    )
                                  : DecoratedBox(
                                      decoration: BoxDecoration(
                                        image: DecorationImage(
                                          image: coverBytes != null
                                              ? MemoryImage(coverBytes)
                                              : AssetImage(
                                                      'assets/images/p-trans.png',
                                                    )
                                                    as ImageProvider,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                      child: const SizedBox.expand(),
                                    ),
                            ),
                          ),
                          if (isRemoteControlling)
                            Positioned(
                              right: 6,
                              bottom: 6,
                              child: RemoteControlBadge(
                                deviceName: remoteDeviceName ?? 'device',
                                size: 28,
                              ),
                            ),
                          if (canOpenFullscreen)
                            Positioned(
                              right: 6,
                              top: 6,
                              child: ScrimIconButton(
                                icon: Icons.fullscreen_rounded,
                                onTap: onOpenFullscreenVideo!,
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
