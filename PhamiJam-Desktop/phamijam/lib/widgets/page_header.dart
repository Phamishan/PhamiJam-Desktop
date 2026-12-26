import 'package:flutter/material.dart';

const double kPageHeaderHeight = 40;

class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.leading,
    this.trailing = const [],
  });

  final String title;
  final Widget? leading;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: kPageHeaderHeight,
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 8)],
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          for (var i = 0; i < trailing.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            trailing[i],
          ],
        ],
      ),
    );
  }
}

ButtonStyle pageHeaderButtonStyle(BuildContext context) {
  final base = ElevatedButton.styleFrom(
    foregroundColor: Colors.white,
    minimumSize: const Size(64, 36),
    fixedSize: const Size(64, 36),
    padding: EdgeInsets.zero,
  );
  final themed = Theme.of(context).elevatedButtonTheme.style;
  final defaults = const ElevatedButton(
    onPressed: null,
    child: SizedBox.shrink(),
  ).defaultStyleOf(context);
  return base.merge(themed).merge(defaults);
}

class PageHeaderButton extends StatelessWidget {
  const PageHeaderButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: ElevatedButton(
        onPressed: onPressed,
        style: pageHeaderButtonStyle(context),
        child: Icon(icon, size: 20, color: color),
      ),
    );
  }
}

class PageSearchField extends StatelessWidget {
  const PageSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        controller: controller,
        onChanged: onChanged,
        style: TextStyle(color: colorScheme.onSurface),
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: TextStyle(
            color: colorScheme.onSurface.withValues(alpha: 0.6),
            fontSize: 14,
          ),
          prefixIcon: Icon(
            Icons.search_rounded,
            color: colorScheme.onSurfaceVariant,
          ),
          suffixIcon: value.text.isEmpty
              ? null
              : IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
          filled: true,
          fillColor: colorScheme.onSurface.withValues(alpha: 0.26),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        ),
      ),
    );
  }
}

const double kPageHeaderGap = 8;
const double kPageSearchGap = 10;
