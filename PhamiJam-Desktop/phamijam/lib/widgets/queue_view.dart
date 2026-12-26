import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/widgets/cached_image.dart';
import 'package:phamijam/widgets/now_playing_panel.dart';
import 'package:provider/provider.dart';

class QueueView extends StatelessWidget {
  const QueueView({super.key});

  @override
  Widget build(BuildContext context) {
    final (localQueue, remote) = context.select(
      (PlaybackModel p) =>
          (p.queue, p.isRemoteControlling ? p.remoteSession : null),
    );
    final playback = context.read<PlaybackModel>();
    final colors = Theme.of(context).colorScheme;

    final editable = remote == null;
    final queue = remote == null
        ? localQueue
        : remote.queue.skip(remote.queueIndex).toList();

    if (queue.isEmpty) {
      return const PanelMessage(
        icon: Icons.queue_music_rounded,
        title: 'Your queue is empty',
        detail: 'Play a song and what comes next shows up here.',
      );
    }

    final shown = queue.length - 1;
    final total = editable ? playback.upNextItems.length : shown;
    final hidden = total - shown;

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _NowPlayingCard(item: queue.first)),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 10, 0),
              child: Row(
                children: [
                  Text(
                    'Up next',
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (total > 0) ...[
                    const SizedBox(width: 8),
                    Text(
                      total == 1 ? '1 song' : '$total songs',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (editable && shown > 0)
                    TextButton(
                      onPressed: () => _clear(context, playback),
                      child: const Text('Clear'),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (shown == 0)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Text(
                editable
                    ? 'Nothing after this song. Right-click a song and pick '
                          'Add to queue to line it up.'
                    : 'Nothing after this song.',
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
              ),
            ),
          )
        else if (editable)
          SliverReorderableList(
            itemCount: shown,
            onReorderItem: (from, to) =>
                playback.reorderQueue(from + 1, to + 1),
            proxyDecorator: (child, _, _) => Material(
              color: colors.surfaceContainerHighest,
              elevation: 8,
              borderRadius: BorderRadius.circular(14),
              child: child,
            ),
            itemBuilder: (context, offset) => _QueueRow(
              key: ValueKey('queue-item-$offset'),
              item: queue[offset + 1],
              dragIndex: offset,
              onTap: () => _play(playback, offset + 1),
              onRemove: () => _remove(context, playback, offset + 1),
            ),
          )
        else
          SliverList.builder(
            itemCount: shown,
            itemBuilder: (context, offset) =>
                _QueueRow(item: queue[offset + 1]),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
            child: hidden > 0
                ? Text(
                    hidden == 1
                        ? '1 more song after these'
                        : '$hidden more songs after these',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12.5,
                    ),
                  )
                : null,
          ),
        ),
      ],
    );
  }

  Future<void> _play(PlaybackModel playback, int index) async {
    try {
      await playback.playQueueIndex(index);
    } catch (error) {
      Log.w('queue', "couldn't play queue position $index", error);
    }
  }

  void _clear(BuildContext context, PlaybackModel playback) {
    final cleared = playback.upNextItems;
    playback.clearUpNextQueue();
    AppFlushbar.undo(
      context,
      'Queue cleared',
      onUndo: () => playback.appendAllToQueue(cleared),
    );
  }

  void _remove(BuildContext context, PlaybackModel playback, int index) {
    if (index >= playback.queue.length) return;
    final removed = playback.queue[index];
    playback.removeFromQueue(index);
    AppFlushbar.undo(
      context,
      'Removed from queue',
      onUndo: () {
        playback.addToQueue(removed);
        playback.reorderQueue(1, index);
      },
    );
  }
}

String _title(dynamic item) {
  if (item is! Map) return item.toString();
  return (item['songName'] ?? item['title'] ?? item['name'] ?? 'Unknown song')
      .toString();
}

String _artist(dynamic item) {
  if (item is! Map) return '';
  return cleanArtistName(
    (item['artistName'] ?? item['artist'] ?? item['author'] ?? '').toString(),
  );
}

String _length(dynamic item) {
  final seconds = item is Map ? item['durationSeconds'] : null;
  if (seconds is! int || seconds <= 0) return '';
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final rest = (seconds % 60).toString().padLeft(2, '0');
  return hours > 0
      ? '$hours:${minutes.toString().padLeft(2, '0')}:$rest'
      : '$minutes:$rest';
}

class _NowPlayingCard extends StatelessWidget {
  const _NowPlayingCard({required this.item});

  final dynamic item;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final artist = _artist(item);
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          _Cover(item: item, size: 64, radius: 12),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Now playing',
                  style: TextStyle(
                    color: colors.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _title(item),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (artist.isNotEmpty)
                  Text(
                    artist,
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
        ],
      ),
    );
  }
}

class _QueueRow extends StatefulWidget {
  const _QueueRow({
    super.key,
    required this.item,
    this.dragIndex,
    this.onTap,
    this.onRemove,
  });

  final dynamic item;
  final int? dragIndex;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;

  @override
  State<_QueueRow> createState() => _QueueRowState();
}

class _QueueRowState extends State<_QueueRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final artist = _artist(widget.item);
    final length = _length(widget.item);
    final muted = TextStyle(color: colors.onSurfaceVariant, fontSize: 12.5);
    final controlColor = colors.onSurfaceVariant.withValues(
      alpha: _hovered ? 1 : 0.45,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          hoverColor: colors.onSurface.withValues(alpha: 0.06),
          onTap: widget.onTap,
          onHover: (hovered) => setState(() => _hovered = hovered),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
            child: Row(
              children: [
                _Cover(item: widget.item, size: 44, radius: 8),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _title(widget.item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurface,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: muted,
                            ),
                          ),
                          if (length.isNotEmpty)
                            Text(
                              artist.isEmpty ? length : '  ·  $length',
                              style: muted,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (widget.onRemove != null)
                  IconButton(
                    onPressed: widget.onRemove,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: controlColor,
                    ),
                  ),
                if (widget.dragIndex != null)
                  ReorderableDragStartListener(
                    index: widget.dragIndex!,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          size: 20,
                          color: controlColor,
                        ),
                      ),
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

class _Cover extends StatelessWidget {
  const _Cover({required this.item, required this.size, required this.radius});

  final dynamic item;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: colors.onSurface.withValues(alpha: 0.08),
      child: Icon(
        Icons.music_note_rounded,
        size: size * 0.45,
        color: colors.onSurfaceVariant,
      ),
    );

    final data = item is Map ? item as Map : const {};
    final bytes = data['coverImageBytes'];
    final videoId = (data['videoId'] ?? '').toString();
    final url = videoId.isEmpty || videoId.startsWith('drive:')
        ? (data['thumbnailUrl'] ?? '').toString()
        : 'https://i.ytimg.com/vi/$videoId/mqdefault.jpg';

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: bytes is Uint8List
            ? Image.memory(bytes, fit: BoxFit.cover)
            : url.isEmpty
            ? placeholder
            : CachedImage.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}
