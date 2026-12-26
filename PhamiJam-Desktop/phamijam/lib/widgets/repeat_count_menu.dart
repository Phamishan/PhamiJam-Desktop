import 'package:flutter/material.dart';
import 'package:phamijam/widgets/app_menu_item.dart';

const List<int> kRepeatCountPresets = [2, 3, 5, 10];

Future<void> showRepeatCountMenu({
  required BuildContext context,
  required Offset globalPosition,
  required int? activeTotal,
  required int activeCurrent,
  required ValueChanged<int> onRepeat,
  required VoidCallback onCancel,
}) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final position = RelativeRect.fromRect(
    Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
    Offset.zero & overlay.size,
  );
  final colors = Theme.of(context).colorScheme;
  final choice = await showMenu<int>(
    context: context,
    position: position,
    items: [
      AppMenuItem<int>(
        enabled: false,
        height: 36,
        child: Text(
          activeTotal != null
              ? 'Playing $activeCurrent of $activeTotal'
              : 'Repeat this song',
          style: TextStyle(
            color: activeTotal != null
                ? colors.primary
                : colors.onSurfaceVariant,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      for (final times in kRepeatCountPresets)
        AppMenuItem<int>(
          value: times,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(
              activeTotal == times
                  ? Icons.check_rounded
                  : Icons.repeat_one_rounded,
            ),
            title: Text('$times times, then move on'),
          ),
        ),
      if (activeTotal != null) ...[
        const PopupMenuDivider(),
        const AppMenuItem<int>(
          value: 0,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(Icons.close_rounded),
            title: Text('Stop repeating'),
          ),
        ),
      ],
    ],
  );
  if (choice == null) return;
  if (choice == 0) {
    onCancel();
  } else {
    onRepeat(choice);
  }
}

class RepeatCountTarget extends StatelessWidget {
  const RepeatCountTarget({
    super.key,
    required this.child,
    required this.activeTotal,
    required this.activeCurrent,
    required this.onRepeat,
    required this.onCancel,
  });

  final Widget child;
  final int? activeTotal;
  final int activeCurrent;
  final ValueChanged<int>? onRepeat;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final repeat = onRepeat;
    void open(Offset position) {
      if (repeat == null) return;
      showRepeatCountMenu(
        context: context,
        globalPosition: position,
        activeTotal: activeTotal,
        activeCurrent: activeCurrent,
        onRepeat: repeat,
        onCancel: onCancel,
      );
    }

    return GestureDetector(
      onSecondaryTapUp: (details) => open(details.globalPosition),
      onLongPressStart: (details) => open(details.globalPosition),
      child: Badge(
        isLabelVisible: activeTotal != null,
        backgroundColor: colors.primary,
        textColor: colors.onPrimary,
        offset: const Offset(4, -4),
        label: Text('$activeCurrent/${activeTotal ?? 0}'),
        child: child,
      ),
    );
  }
}
