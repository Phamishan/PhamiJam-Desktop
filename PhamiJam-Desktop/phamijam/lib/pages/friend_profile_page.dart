import 'package:firebase_auth/firebase_auth.dart';
import 'package:phamijam/widgets/floating_player_inset.dart';
import 'package:flutter/material.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/models/friend_request.dart';
import 'package:phamijam/models/user_profile.dart';
import 'package:phamijam/providers/friends_provider.dart';
import 'package:phamijam/services/listen_along_service.dart';
import 'package:phamijam/services/presence_service.dart';
import 'package:phamijam/services/profile_service.dart';
import 'package:phamijam/widgets/profile.dart';
import 'package:phamijam/widgets/profile_grid/profile_grid_view.dart';
import 'package:provider/provider.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/widgets/cached_image.dart';

class FriendProfilePage extends StatelessWidget {
  const FriendProfilePage({super.key, required this.uid, this.onTabSelected});

  final String uid;
  final void Function(String, {Map<String, dynamic>? extra})? onTabSelected;

  void _openPlaylist(String playlistId, String title, String? thumbnailUrl) {
    onTabSelected?.call(
      'playlist_inspect',
      extra: {
        'playlistId': playlistId,
        'playlistTitle': title,
        'thumbnailUrl': thumbnailUrl,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (uid.isEmpty) return const SizedBox.shrink();
    if (uid == FirebaseAuth.instance.currentUser?.uid) {
      return ProfilePage(onTabSelected: onTabSelected);
    }

    return Padding(
      padding: const EdgeInsets.all(12),
      child: FutureBuilder<UserProfile>(
        future: ProfileService.fetchProfile(uid),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final profile = snapshot.data!;
          final displayName =
              (profile.displayNameOverride?.trim().isNotEmpty ?? false)
              ? profile.displayNameOverride!.trim()
              : 'PhamiJam User';

          return SingleChildScrollView(
            padding: EdgeInsets.only(bottom: FloatingPlayerInset.of(context)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _FriendHeader(
                  uid: uid,
                  profile: profile,
                  displayName: displayName,
                ),
                const SizedBox(height: 12),
                _RelationshipActionRow(
                  uid: uid,
                  displayName: displayName,
                  photoUrl: profile.avatarUrl,
                ),
                const SizedBox(height: 16),
                if (profile.gridLayout.isEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        "$displayName hasn't set up their profile yet.",
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  ProfileGridView(
                    profileUid: uid,
                    editable: false,
                    tiles: profile.gridLayout,
                    onOpenPlaylist: _openPlaylist,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _FriendHeader extends StatelessWidget {
  const _FriendHeader({
    required this.uid,
    required this.profile,
    required this.displayName,
  });

  final String uid;
  final UserProfile profile;
  final String displayName;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final avatarUrl = profile.avatarUrl;
    return StreamBuilder<FriendPresence>(
      stream: PresenceService.watchPresence(uid),
      initialData: FriendPresence.offline,
      builder: (context, presenceSnapshot) {
        final presence = presenceSnapshot.data ?? FriendPresence.offline;

        return StreamBuilder<FriendNowPlaying?>(
          stream: ListenAlongService.watchFriendNowPlaying(uid),
          builder: (context, nowPlayingSnapshot) {
            final nowPlaying = nowPlayingSnapshot.data;
            final isActivelyPlaying =
                presence.online &&
                nowPlaying != null &&
                nowPlaying.isLive &&
                nowPlaying.isPlaying &&
                nowPlaying.currentTrack != null;

            String statusText;
            if (isActivelyPlaying) {
              final track = nowPlaying.currentTrack!;
              final song = (track['songName'] as String?) ?? '';
              final artist = cleanArtistName(
                (track['artistName'] as String?) ?? '',
              );
              statusText = song.isEmpty
                  ? 'Listening to music'
                  : 'Listening to $song${artist.isEmpty ? '' : ' · $artist'}';
            } else {
              statusText = presence.online ? 'Online' : 'Offline';
            }

            return Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: colorScheme.primary,
                      backgroundImage:
                          (avatarUrl != null && avatarUrl.isNotEmpty)
                          ? CachedImage.provider(avatarUrl)
                          : null,
                      child: (avatarUrl == null || avatarUrl.isEmpty)
                          ? Icon(
                              Icons.person_rounded,
                              color: colorScheme.onPrimary,
                              size: 28,
                            )
                          : null,
                    ),
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: presence.online
                              ? Colors.green
                              : colorScheme.outlineVariant,
                          border: Border.all(
                            color: colorScheme.surface,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isActivelyPlaying
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                      if ((profile.bio ?? '').trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          profile.bio!.trim(),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
                if (isActivelyPlaying)
                  Consumer<PlaybackModel>(
                    builder: (context, playback, _) {
                      final isListeningToThisFriend =
                          playback.isListeningAlong &&
                          playback.listenAlongFriendUid == uid;
                      return IconButton.filledTonal(
                        icon: Icon(
                          isListeningToThisFriend
                              ? Icons.headphones_rounded
                              : Icons.headphones_outlined,
                        ),
                        onPressed: () {
                          if (isListeningToThisFriend) {
                            playback.stopListenAlong();
                          } else {
                            playback.startListenAlong(
                              uid,
                              friendDisplayName: displayName,
                            );
                          }
                        },
                      );
                    },
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _RelationshipActionRow extends StatefulWidget {
  const _RelationshipActionRow({
    required this.uid,
    required this.displayName,
    this.photoUrl,
  });

  final String uid;
  final String displayName;
  final String? photoUrl;

  @override
  State<_RelationshipActionRow> createState() => _RelationshipActionRowState();
}

class _RelationshipActionRowState extends State<_RelationshipActionRow> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, String errorMessage) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      Log.e('friends', 'run failed', error);
      if (mounted) AppFlushbar.error(context, '$errorMessage: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    final friendsProvider = context.watch<FriendsProvider>();

    if (friendsProvider.isFriend(widget.uid)) {
      return OutlinedButton.icon(
        onPressed: null,
        icon: const Icon(Icons.check_rounded),
        label: const Text('Friends'),
      );
    }

    if (friendsProvider.hasReceivedRequestFrom(widget.uid)) {
      final request = friendsProvider.received.firstWhere(
        (r) => r.otherUid == widget.uid,
        orElse: () => FriendRequest(
          otherUid: widget.uid,
          otherDisplayName: widget.displayName,
          otherPhotoUrl: widget.photoUrl,
        ),
      );
      return Row(
        children: [
          FilledButton(
            onPressed: () => _run(
              () =>
                  context.read<FriendsProvider>().acceptFriendRequest(request),
              "Couldn't accept request",
            ),
            child: const Text('Accept'),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: () => _run(
              () => context.read<FriendsProvider>().declineFriendRequest(
                widget.uid,
              ),
              "Couldn't decline request",
            ),
            child: const Text('Decline'),
          ),
        ],
      );
    }

    if (friendsProvider.hasSentRequestTo(widget.uid)) {
      return OutlinedButton(
        onPressed: () => _run(
          () => context.read<FriendsProvider>().cancelSentRequest(widget.uid),
          "Couldn't cancel request",
        ),
        child: const Text('Request sent · Cancel'),
      );
    }

    return FilledButton.icon(
      onPressed: () => _run(
        () => context.read<FriendsProvider>().sendFriendRequest(
          widget.uid,
          toDisplayName: widget.displayName,
          toPhotoUrl: widget.photoUrl,
        ),
        "Couldn't send friend request",
      ),
      icon: const Icon(Icons.person_add_rounded),
      label: const Text('Add Friend'),
    );
  }
}
