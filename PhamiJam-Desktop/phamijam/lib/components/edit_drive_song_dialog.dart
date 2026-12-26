import 'package:flutter/material.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/drive_song_names.dart';
import 'package:phamijam/services/listening_stats.dart';
import 'package:phamijam/services/log_service.dart';

Future<bool> showEditDriveSongDialog(
  BuildContext context, {
  required String videoId,
  required String title,
  required String artist,
}) async {
  if (!videoId.startsWith('drive:')) return false;
  final changed = await showDialog<bool>(
    context: context,
    builder: (_) => _EditDriveSongDialog(
      fileId: videoId.substring('drive:'.length),
      title: title,
      artist: isUnknownArtist(artist) ? '' : artist,
    ),
  );
  return changed ?? false;
}

class _EditDriveSongDialog extends StatefulWidget {
  const _EditDriveSongDialog({
    required this.fileId,
    required this.title,
    required this.artist,
  });

  final String fileId;
  final String title;
  final String artist;

  @override
  State<_EditDriveSongDialog> createState() => _EditDriveSongDialogState();
}

class _EditDriveSongDialogState extends State<_EditDriveSongDialog> {
  late final _title = TextEditingController(text: widget.title);
  late final _artist = TextEditingController(text: widget.artist);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() change) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await change();
      ListeningStats.forget();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      Log.e('drive', 'saving a song name failed', error);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = "Couldn't save this. Check your connection and try again.";
      });
    }
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Enter a title.');
      return;
    }
    _run(
      () => DriveSongNames.instance.edit(widget.fileId, (
        title: title,
        artist: _artist.text.trim(),
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Edit artist and title'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              TextField(
                controller: _artist,
                autofocus: true,
                enabled: !_saving,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Artist'),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _title,
                enabled: !_saving,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _save(),
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              const SizedBox(height: 14),
              Text(
                _error ??
                    'Jamstats uses this for your earlier plays too. The file '
                        'in your Drive stays the same.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: _error != null
                      ? colorScheme.error
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (DriveSongNames.instance.isEdited(widget.fileId))
          TextButton(
            onPressed: _saving
                ? null
                : () => _run(
                    () => DriveSongNames.instance.resetEdit(widget.fileId),
                  ),
            style: TextButton.styleFrom(foregroundColor: colorScheme.error),
            child: const Text('Reset'),
          ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _saving ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
