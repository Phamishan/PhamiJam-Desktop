import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:phamijam/widgets/motion.dart';

const IconData kGlassBackIcon = Icons.arrow_back_ios_new_rounded;

class GlassSurface extends StatelessWidget {
  final BorderRadius borderRadius;
  final Widget child;
  final Color? tint;
  final double blur;

  const GlassSurface({
    super.key,
    required this.borderRadius,
    required this.child,
    this.tint,
    this.blur = 28,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final edge = tint != null || isDark ? Colors.white : Colors.black;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            color: tint,
            gradient: tint != null
                ? null
                : LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      colorScheme.surfaceContainerHigh.withValues(
                        alpha: isDark ? 0.66 : 0.74,
                      ),
                      colorScheme.surfaceContainer.withValues(
                        alpha: isDark ? 0.58 : 0.64,
                      ),
                    ],
                  ),
            border: Border.all(
              color: edge.withValues(
                alpha: tint != null || isDark ? 0.12 : 0.06,
              ),
              width: 0.8,
            ),
          ),
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ),
    );
  }
}

class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final bool overImage;
  final double size;
  final double iconSize;
  final Color? iconColor;

  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.overImage = false,
    this.size = 40,
    this.iconSize = 20,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        iconColor ??
        (overImage ? Colors.white : Theme.of(context).colorScheme.onSurface);
    Widget button = Semantics(
      button: true,
      child: PressBounce(
        child: SizedBox.square(
          dimension: size,
          child: GlassSurface(
            borderRadius: BorderRadius.circular(size / 2),
            tint: overImage ? Colors.black.withValues(alpha: 0.3) : null,
            blur: 20,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: Center(
                child: Icon(icon, size: iconSize, color: color),
              ),
            ),
          ),
        ),
      ),
    );
    return button;
  }
}

class GlassBackButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final bool overImage;

  const GlassBackButton({super.key, this.onPressed, this.overImage = false});

  @override
  Widget build(BuildContext context) {
    return GlassIconButton(
      icon: kGlassBackIcon,
      iconSize: 18,
      overImage: overImage,
      onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
    );
  }
}
