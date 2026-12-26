import 'package:flutter/material.dart';
import 'package:flutter_context_menu/flutter_context_menu.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/providers/liked_songs_provider.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:provider/provider.dart';

const String kToggleLikeMenuValue = 'toggle_like';

MenuItem<String> likeMenuItem(BuildContext context, String videoId) {
  final liked =
      videoId.isNotEmpty &&
      context.watch<LikedSongsProvider>().isLiked(videoId);
  return MenuItem<String>(
    value: kToggleLikeMenuValue,
    icon: Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded),
    label: Text(liked ? 'Remove from Liked Songs' : 'Add to Liked Songs'),
  );
}

Future<void> toggleLikeFromMenu(
  BuildContext context, {
  required String videoId,
  required String title,
  required String artist,
  String? artistId,
  String? thumbnailUrl,
}) async {
  if (videoId.isEmpty) {
    AppFlushbar.error(context, 'This song is unavailable.');
    return;
  }
  final liked = context.read<LikedSongsProvider>();
  final wasLiked = liked.isLiked(videoId);
  try {
    await liked.toggleLike({
      'videoId': videoId,
      'title': title,
      'artist': artist,
      'artistId': ?artistId,
      'thumbnailUrl': (thumbnailUrl == null || thumbnailUrl.isEmpty)
          ? 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg'
          : thumbnailUrl,
    });
    if (!context.mounted) return;
    AppFlushbar.success(
      context,
      wasLiked ? 'Removed from Liked Songs' : 'Added to Liked Songs',
    );
  } catch (error) {
    Log.w('library', 'like from menu failed', error);
    if (!context.mounted) return;
    AppFlushbar.error(context, 'Couldn\'t update Liked Songs. Try again.');
  }
}
