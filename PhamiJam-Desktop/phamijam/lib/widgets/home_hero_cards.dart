import 'package:flutter/material.dart';
import 'package:phamijam/models/friend_activity_item.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/widgets/cached_image.dart';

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
