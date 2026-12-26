import 'package:flutter/material.dart';

enum PlaylistAction {
  createYoutube,
  createPhamijam,
  importYoutube,
  importSpotify,
}

Future<PlaylistAction?> showPlaylistActionsDialog(BuildContext context) {
  return showDialog<PlaylistAction>(
    context: context,
    builder: (dialogContext) {
      final colorScheme = Theme.of(dialogContext).colorScheme;

      Widget section(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
        child: Text(
          title,
          style: TextStyle(
            color: colorScheme.primary,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

      Widget option(
        PlaylistAction action,
        IconData icon,
        String title,
        String subtitle,
      ) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        leading: Icon(icon, color: colorScheme.onSurface),
        title: Text(title, style: TextStyle(color: colorScheme.onSurface)),
        subtitle: Text(
          subtitle,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
        onTap: () => Navigator.of(dialogContext).pop(action),
      );

      return AlertDialog(
        title: const Text('Add playlist'),
        contentPadding: const EdgeInsets.only(top: 8),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                section('Create new'),
                option(
                  PlaylistAction.createYoutube,
                  Icons.smart_display_rounded,
                  'YouTube playlist',
                  'Saved on your YouTube account',
                ),
                option(
                  PlaylistAction.createPhamijam,
                  Icons.library_music_rounded,
                  'PhamiJam playlist (mixed)',
                  'Mix YouTube and Google Drive songs',
                ),
                section('Import'),
                option(
                  PlaylistAction.importYoutube,
                  Icons.bookmark_add_outlined,
                  'YouTube playlist',
                  'Save a public playlist with its link',
                ),
                option(
                  PlaylistAction.importSpotify,
                  Icons.swap_horiz_rounded,
                  'Spotify playlist',
                  'Turn a public playlist into a PhamiJam playlist',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
        ],
      );
    },
  );
}
