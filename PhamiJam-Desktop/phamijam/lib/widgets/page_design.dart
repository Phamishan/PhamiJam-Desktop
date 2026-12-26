import 'package:flutter/material.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/widgets/cached_image.dart';

class TintedHeader extends StatelessWidget {
  const TintedHeader({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(24, 18, 24, 26),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOut,
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: colors.onPrimaryContainer),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: colors.onPrimaryContainer),
          child: child,
        ),
      ),
    );
  }
}

class OverlineLabel extends StatelessWidget {
  const OverlineLabel(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        color: color,
        fontSize: 12,
        letterSpacing: 1.5,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(
    this.title, {
    super.key,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: colors.onSurface,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurfaceVariant,
              ),
              child: Text(actionLabel ?? 'See all'),
            ),
        ],
      ),
    );
  }
}

class CoverCard extends StatelessWidget {
  const CoverCard({
    super.key,
    required this.imageUrl,
    required this.title,
    this.subtitle,
    this.onTap,
    this.round = false,
    this.placeholderIcon = Icons.album_rounded,
  });

  final String imageUrl;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool round;
  final IconData placeholderIcon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(round ? 999 : 12);
    final placeholder = Container(
      color: colors.surfaceContainerHighest,
      child: Icon(placeholderIcon, color: colors.onSurfaceVariant, size: 36),
    );
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            crossAxisAlignment: round
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: ClipRRect(
                  borderRadius: radius,
                  child: imageUrl.isEmpty
                      ? placeholder
                      : CachedImage.network(
                          imageUrl,
                          fit: BoxFit.cover,
                          cacheWidth: 400,
                          errorBuilder: (_, _, _) => placeholder,
                        ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: round ? TextAlign.center : TextAlign.start,
                style: TextStyle(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: round ? TextAlign.center : TextAlign.start,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class CoverGrid extends StatelessWidget {
  const CoverGrid({
    super.key,
    required this.children,
    this.minItemWidth = 170,
    this.spacing = 14,
    this.maxRows,
  });

  final List<Widget> children;
  final double minItemWidth;
  final double spacing;
  final int? maxRows;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = ((width + spacing) / (minItemWidth + spacing))
            .floor()
            .clamp(2, 8);
        final itemWidth = (width - spacing * (columns - 1)) / columns;
        final shown = maxRows == null
            ? children
            : children.take(columns * maxRows!).toList();
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in shown) SizedBox(width: itemWidth, child: child),
          ],
        );
      },
    );
  }
}

class YourPlaysChip extends StatelessWidget {
  const YourPlaysChip({super.key, required this.plays, required this.label});
  final Future<int> plays;
  final String Function(int count) label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FutureBuilder<int>(
      future: plays,
      builder: (context, snapshot) {
        final count = snapshot.data ?? 0;
        if (count <= 0) return const SizedBox.shrink();
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: colors.onPrimaryContainer.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label(count),
            style: TextStyle(color: colors.onPrimaryContainer, fontSize: 13),
          ),
        );
      },
    );
  }
}

class PlaybackModeButton extends StatelessWidget {
  const PlaybackModeButton({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.tooltip,
    this.onTinted = false,
    this.dense = false,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool onTinted;
  final bool dense;

  static const _duration = Duration(milliseconds: 260);
  static const _curve = Curves.easeOutCubic;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final Color background;
    var foreground = Colors.transparent;
    if (dense) {
      background = active
          ? colors.primary.withValues(alpha: 0.16)
          : colors.onSurface.withValues(alpha: 0.06);
      foreground = active ? colors.primary : colors.onSurfaceVariant;
    } else if (onTinted) {
      background = active
          ? colors.onPrimaryContainer
          : colors.onPrimaryContainer.withValues(alpha: 0.14);
      foreground = active ? colors.primaryContainer : colors.onPrimaryContainer;
    } else {
      background = active ? colors.primary : colors.surfaceContainerHigh;
      foreground = active ? colors.onPrimary : colors.onSurface;
    }
    if (onTap == null) foreground = foreground.withValues(alpha: 0.4);

    return Tooltip(
      message: tooltip ?? '',
      child: Semantics(
        button: true,
        toggled: active,
        label: label,
        child: AnimatedContainer(
          duration: _duration,
          curve: _curve,
          height: dense ? 34 : 44,
          decoration: ShapeDecoration(
            color: background,
            shape: const StadiumBorder(),
          ),
          child: Material(
            type: MaterialType.transparency,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: AnimatedPadding(
                duration: _duration,
                curve: _curve,
                padding: EdgeInsets.symmetric(
                  horizontal: dense ? (active ? 8 : 12) : (active ? 11 : 16),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: _duration,
                      child: Icon(
                        icon,
                        key: ValueKey(icon),
                        size: dense ? 18 : 22,
                        color: foreground,
                      ),
                    ),
                    ExcludeSemantics(
                      child: ClipRect(
                        child: AnimatedAlign(
                          duration: _duration,
                          curve: _curve,
                          alignment: Alignment.centerLeft,
                          widthFactor: active ? 0 : 1,
                          child: AnimatedOpacity(
                            duration: _duration,
                            opacity: active ? 0 : 1,
                            child: Padding(
                              padding: EdgeInsets.only(left: dense ? 6 : 8),
                              child: Text(
                                label,
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  color: foreground,
                                  fontWeight: FontWeight.w600,
                                  fontSize: dense ? 13 : 14,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ShuffleButton extends StatelessWidget {
  const ShuffleButton({
    super.key,
    required this.active,
    required this.onTap,
    this.onTinted = false,
    this.dense = false,
  });

  final bool active;
  final VoidCallback? onTap;
  final bool onTinted;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return PlaybackModeButton(
      icon: Icons.shuffle_rounded,
      label: 'Shuffle',
      tooltip: active ? 'Shuffle on' : 'Shuffle off',
      active: active,
      onTap: onTap,
      onTinted: onTinted,
      dense: dense,
    );
  }
}

class RepeatButton extends StatelessWidget {
  const RepeatButton({
    super.key,
    required this.mode,
    required this.onTap,
    this.onTinted = false,
    this.dense = false,
  });

  final PlayerRepeatMode mode;
  final VoidCallback? onTap;
  final bool onTinted;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return PlaybackModeButton(
      icon: mode == PlayerRepeatMode.one
          ? Icons.repeat_one_rounded
          : Icons.repeat_rounded,
      label: 'Repeat',
      tooltip: switch (mode) {
        PlayerRepeatMode.off => 'Repeat off',
        PlayerRepeatMode.all => 'Repeat all',
        PlayerRepeatMode.one => 'Repeat one',
      },
      active: mode != PlayerRepeatMode.off,
      onTap: onTap,
      onTinted: onTinted,
      dense: dense,
    );
  }
}
