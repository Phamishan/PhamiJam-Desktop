import 'package:another_flushbar/flushbar.dart';
import 'package:flutter/material.dart';
import 'package:phamijam/services/log_service.dart';

class AppFlushbar {
  const AppFlushbar._();

  static void show(
    BuildContext context,
    String message, {
    required IconData icon,
    required Color backgroundColor,
    required Color foregroundColor,
    Widget? mainButton,
    Duration duration = const Duration(seconds: 3),
    void Function(Flushbar<void> bar)? onCreated,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bar = Flushbar<void>(
      message: message,
      messageColor: colorScheme.onSurface,
      icon: Icon(icon, color: backgroundColor),
      duration: duration,
      flushbarPosition: FlushbarPosition.TOP,
      margin: const EdgeInsets.all(16),
      maxWidth: 560,
      borderRadius: BorderRadius.circular(22),
      barBlur: 24,
      backgroundColor: colorScheme.surfaceContainerHigh.withValues(
        alpha: isDark ? 0.78 : 0.86,
      ),
      borderColor: backgroundColor.withValues(alpha: 0.35),
      borderWidth: 0.8,
      mainButton: mainButton,
    );
    onCreated?.call(bar);
    bar.show(context);
  }

  static void success(BuildContext context, String message) {
    Log.i('ui', 'shown to user: $message');
    final colorScheme = Theme.of(context).colorScheme;
    show(
      context,
      message,
      icon: Icons.check_circle_rounded,
      backgroundColor: colorScheme.primary,
      foregroundColor: colorScheme.onPrimary,
    );
  }

  static void error(BuildContext context, String message) {
    Log.w('ui', 'error shown to user: $message');
    final colorScheme = Theme.of(context).colorScheme;
    show(
      context,
      message,
      icon: Icons.error_rounded,
      backgroundColor: colorScheme.error,
      foregroundColor: colorScheme.onError,
    );
  }

  static void undo(
    BuildContext context,
    String message, {
    required VoidCallback onUndo,
  }) {
    Log.i('ui', 'shown to user (with undo): $message');
    final colorScheme = Theme.of(context).colorScheme;
    late final Flushbar<void> created;
    show(
      context,
      message,
      icon: Icons.undo_rounded,
      backgroundColor: colorScheme.primary,
      foregroundColor: colorScheme.onPrimary,
      duration: const Duration(seconds: 7),
      onCreated: (bar) => created = bar,
      mainButton: TextButton(
        onPressed: () {
          created.dismiss();
          onUndo();
        },
        child: Text(
          'UNDO',
          style: TextStyle(
            color: colorScheme.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  static void info(BuildContext context, String message) {
    Log.i('ui', 'shown to user: $message');
    final colorScheme = Theme.of(context).colorScheme;
    show(
      context,
      message,
      icon: Icons.info_rounded,
      backgroundColor: colorScheme.secondary,
      foregroundColor: colorScheme.onSecondary,
    );
  }
}
