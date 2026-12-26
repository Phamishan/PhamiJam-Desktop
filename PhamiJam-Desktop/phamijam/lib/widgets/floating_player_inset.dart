import 'package:flutter/widgets.dart';

const double kFloatingPlayerHeight = 92;
const double kFloatingPlayerMargin = 20;

class FloatingPlayerInset extends InheritedWidget {
  final double inset;

  const FloatingPlayerInset({
    super.key,
    required this.inset,
    required super.child,
  });

  static double of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<FloatingPlayerInset>()
          ?.inset ??
      0;

  @override
  bool updateShouldNotify(FloatingPlayerInset oldWidget) =>
      oldWidget.inset != inset;
}
