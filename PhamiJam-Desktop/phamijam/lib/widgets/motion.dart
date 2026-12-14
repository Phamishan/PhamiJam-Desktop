import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

class PressBounce extends StatefulWidget {
  const PressBounce({super.key, required this.child, this.scale = 0.88});

  final Widget child;
  final double scale;

  @override
  State<PressBounce> createState() => _PressBounceState();
}

class _PressBounceState extends State<PressBounce> {
  bool _pressed = false;

  void _set(bool pressed) {
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    if (_reduceMotion(context)) return widget.child;
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: widget.child
          .animate(target: _pressed ? 1 : 0)
          .scaleXY(end: widget.scale, duration: 120.ms, curve: Curves.easeOut),
    );
  }
}

class PopOnChange extends StatefulWidget {
  const PopOnChange({super.key, required this.trigger, required this.child});

  final Object? trigger;
  final Widget child;

  @override
  State<PopOnChange> createState() => _PopOnChangeState();
}

class _PopOnChangeState extends State<PopOnChange> {
  int _changes = 0;

  @override
  void didUpdateWidget(covariant PopOnChange oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trigger != widget.trigger) _changes++;
  }

  @override
  Widget build(BuildContext context) {
    if (_changes == 0 || _reduceMotion(context)) return widget.child;
    return widget.child
        .animate(key: ValueKey(_changes))
        .scaleXY(
          begin: 0.6,
          end: 1,
          duration: 380.ms,
          curve: Curves.elasticOut,
        );
  }
}

extension AppearAnimation on Widget {
  Widget appear(BuildContext context, {int index = 0}) {
    if (_reduceMotion(context)) return this;
    final step = index.clamp(0, 8);
    return animate(delay: (40 * step).ms)
        .fadeIn(duration: 260.ms, curve: Curves.easeOut)
        .slideY(begin: 0.06, end: 0, duration: 260.ms, curve: Curves.easeOut);
  }
}
