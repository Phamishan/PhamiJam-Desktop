import 'package:flutter/material.dart';
import 'package:phamijam/widgets/glass_surface.dart';

class ScrimIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const ScrimIconButton({super.key, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isBack = icon == Icons.arrow_back_rounded || icon == kGlassBackIcon;
    return GlassIconButton(
      icon: isBack ? kGlassBackIcon : icon,
      iconSize: isBack ? 18 : 20,
      overImage: true,
      onPressed: onTap,
    );
  }
}
