import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum ShortcutAction {
  playPause,
  next,
  previous,
  seekForward,
  seekBack,
  shuffle,
  repeat,
  volumeUp,
  volumeDown,
  mute,
  like,
  fullscreenVideo,
  search,
  showShortcuts,
  leaveFullscreen,
}

class AppShortcut {
  const AppShortcut({
    required this.action,
    required this.label,
    required this.keys,
    this.activators = const [],
    this.repeats = false,
  });

  final ShortcutAction action;
  final String label;
  final List<String> keys;
  final List<ShortcutActivator> activators;
  final bool repeats;
}

class ShortcutSection {
  const ShortcutSection(this.title, this.icon, this.shortcuts);
  final String title;
  final IconData icon;
  final List<AppShortcut> shortcuts;
}

const List<ShortcutSection> kShortcutSections = [
  ShortcutSection('Playback', Icons.play_circle_outline_rounded, [
    AppShortcut(
      action: ShortcutAction.playPause,
      label: 'Play / pause',
      keys: ['Space'],
      activators: [SingleActivator(LogicalKeyboardKey.space)],
    ),
    AppShortcut(
      action: ShortcutAction.next,
      label: 'Next song',
      keys: ['Ctrl', '→'],
      activators: [
        SingleActivator(LogicalKeyboardKey.arrowRight, control: true),
      ],
    ),
    AppShortcut(
      action: ShortcutAction.previous,
      label: 'Previous song',
      keys: ['Ctrl', '←'],
      activators: [
        SingleActivator(LogicalKeyboardKey.arrowLeft, control: true),
      ],
    ),
    AppShortcut(
      action: ShortcutAction.seekForward,
      label: 'Forward 5 seconds',
      keys: ['→'],
      activators: [SingleActivator(LogicalKeyboardKey.arrowRight)],
      repeats: true,
    ),
    AppShortcut(
      action: ShortcutAction.seekBack,
      label: 'Back 5 seconds',
      keys: ['←'],
      activators: [SingleActivator(LogicalKeyboardKey.arrowLeft)],
      repeats: true,
    ),
    AppShortcut(
      action: ShortcutAction.shuffle,
      label: 'Shuffle on / off',
      keys: ['S'],
      activators: [SingleActivator(LogicalKeyboardKey.keyS)],
    ),
    AppShortcut(
      action: ShortcutAction.repeat,
      label: 'Repeat off / all / one',
      keys: ['R'],
      activators: [SingleActivator(LogicalKeyboardKey.keyR)],
    ),
  ]),
  ShortcutSection('Volume', Icons.volume_up_rounded, [
    AppShortcut(
      action: ShortcutAction.volumeUp,
      label: 'Volume up',
      keys: ['↑'],
      activators: [SingleActivator(LogicalKeyboardKey.arrowUp)],
      repeats: true,
    ),
    AppShortcut(
      action: ShortcutAction.volumeDown,
      label: 'Volume down',
      keys: ['↓'],
      activators: [SingleActivator(LogicalKeyboardKey.arrowDown)],
      repeats: true,
    ),
    AppShortcut(
      action: ShortcutAction.mute,
      label: 'Mute / unmute',
      keys: ['M'],
      activators: [SingleActivator(LogicalKeyboardKey.keyM)],
    ),
  ]),
  ShortcutSection('Song', Icons.music_note_rounded, [
    AppShortcut(
      action: ShortcutAction.like,
      label: 'Like / unlike',
      keys: ['L'],
      activators: [SingleActivator(LogicalKeyboardKey.keyL)],
    ),
    AppShortcut(
      action: ShortcutAction.fullscreenVideo,
      label: 'Fullscreen video',
      keys: ['F'],
      activators: [SingleActivator(LogicalKeyboardKey.keyF)],
    ),
    AppShortcut(
      action: ShortcutAction.leaveFullscreen,
      label: 'Leave fullscreen',
      keys: ['Esc'],
    ),
  ]),
  ShortcutSection('App', Icons.keyboard_rounded, [
    AppShortcut(
      action: ShortcutAction.search,
      label: 'Search',
      keys: ['Ctrl', 'F'],
      activators: [SingleActivator(LogicalKeyboardKey.keyF, control: true)],
    ),
    AppShortcut(
      action: ShortcutAction.showShortcuts,
      label: 'Show this list',
      keys: ['Ctrl', '/'],
      activators: [
        SingleActivator(LogicalKeyboardKey.slash, control: true),
        CharacterActivator('?'),
      ],
    ),
  ]),
];

AppShortcut? matchShortcut(KeyEvent event) {
  if (event is! KeyDownEvent && event is! KeyRepeatEvent) return null;
  final keyboard = HardwareKeyboard.instance;
  for (final section in kShortcutSections) {
    for (final shortcut in section.shortcuts) {
      if (event is KeyRepeatEvent && !shortcut.repeats) continue;
      for (final activator in shortcut.activators) {
        if (activator.accepts(event, keyboard)) return shortcut;
      }
    }
  }
  return null;
}

Future<void> showKeyboardShortcutsDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: SingleChildScrollView(
          child: KeyboardShortcutsSheet(
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      ),
    ),
  );
}

class KeyboardShortcutsSheet extends StatelessWidget {
  const KeyboardShortcutsSheet({super.key, this.onClose});

  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final left = [kShortcutSections[0]];
    final right = kShortcutSections.sublist(1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.keyboard_alt_rounded,
                  color: colors.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Keyboard shortcuts',
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      "They work anywhere in PhamiJam except while you're typing.",
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              if (onClose != null)
                IconButton(
                  onPressed: onClose,
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _SectionColumn(sections: left)),
              const SizedBox(width: 28),
              Expanded(child: _SectionColumn(sections: right)),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.headphones_rounded,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Media keys on your keyboard or headset work too, even '
                    'when PhamiJam is in the background.',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 13,
                    ),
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

class _SectionColumn extends StatelessWidget {
  const _SectionColumn({required this.sections});

  final List<ShortcutSection> sections;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, section) in sections.indexed) ...[
          if (index > 0) const SizedBox(height: 18),
          Row(
            children: [
              Icon(section.icon, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Text(
                section.title.toUpperCase(),
                style: TextStyle(
                  color: colors.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final shortcut in section.shortcuts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      shortcut.label,
                      style: TextStyle(color: colors.onSurface, fontSize: 14),
                    ),
                  ),
                  for (final (keyIndex, key) in shortcut.keys.indexed) ...[
                    if (keyIndex > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '+',
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    _Keycap(label: key),
                  ],
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _Keycap extends StatelessWidget {
  const _Keycap({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 30),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(7),
        border: Border(
          top: BorderSide(color: colors.outlineVariant),
          left: BorderSide(color: colors.outlineVariant),
          right: BorderSide(color: colors.outlineVariant),
          bottom: BorderSide(color: colors.outlineVariant, width: 3),
        ),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: colors.onSurface,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
