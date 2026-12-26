import 'dart:async';

import 'package:flutter/material.dart';

class VolumeHover extends StatefulWidget {
  const VolumeHover({
    super.key,
    required this.enabled,
    required this.value,
    required this.onChanged,
    required this.field,
    required this.fieldFocus,
    required this.child,
  });

  final bool enabled;
  final double value;
  final ValueChanged<double> onChanged;
  final Widget field;
  final FocusNode fieldFocus;
  final Widget child;

  @override
  State<VolumeHover> createState() => _VolumeHoverState();
}

class _VolumeHoverState extends State<VolumeHover> {
  static const _closeDelay = Duration(milliseconds: 250);

  final _link = LayerLink();
  final _popup = OverlayPortalController();
  Timer? _closeTimer;
  bool _hovering = false;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    widget.fieldFocus.addListener(_handleFieldFocus);
  }

  void _handleFieldFocus() {
    if (!widget.fieldFocus.hasFocus && !_hovering) _closeSoon();
  }

  void _enter() {
    _hovering = true;
    _closeTimer?.cancel();
    if (widget.enabled && !_popup.isShowing) _popup.show();
  }

  void _exit() {
    _hovering = false;
    _closeSoon();
  }

  void _endDrag() {
    _dragging = false;
    if (!_hovering) _closeSoon();
  }

  void _closeSoon() {
    if (_dragging || widget.fieldFocus.hasFocus) return;
    _closeTimer?.cancel();
    _closeTimer = Timer(_closeDelay, () {
      if (mounted && _popup.isShowing) _popup.hide();
    });
  }

  @override
  void didUpdateWidget(covariant VolumeHover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fieldFocus != widget.fieldFocus) {
      oldWidget.fieldFocus.removeListener(_handleFieldFocus);
      widget.fieldFocus.addListener(_handleFieldFocus);
    }
    if (oldWidget.enabled && !widget.enabled && _popup.isShowing) {
      _dragging = false;
      _closeSoon();
    }
  }

  @override
  void dispose() {
    widget.fieldFocus.removeListener(_handleFieldFocus);
    _closeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _popup,
        overlayChildBuilder: (context) => widget.enabled
            ? Positioned(
                left: 0,
                top: 0,
                child: CompositedTransformFollower(
                  link: _link,
                  targetAnchor: Alignment.topCenter,
                  followerAnchor: Alignment.bottomCenter,
                  child: _buildPopup(context),
                ),
              )
            : const SizedBox.shrink(),
        child: MouseRegion(
          onEnter: (_) => _enter(),
          onExit: (_) => _exit(),
          child: widget.child,
        ),
      ),
    );
  }

  Widget _buildPopup(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final menu = theme.popupMenuTheme;
    return MouseRegion(
      onEnter: (_) => _enter(),
      onExit: (_) => _exit(),
      child: Listener(
        onPointerDown: (_) => _dragging = true,
        onPointerUp: (_) => _endDrag(),
        onPointerCancel: (_) => _endDrag(),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Material(
            color: menu.color ?? colorScheme.surfaceContainerHigh,
            surfaceTintColor: Colors.transparent,
            elevation: menu.elevation ?? 12,
            shadowColor: menu.shadowColor,
            shape: menu.shape,
            child: SizedBox(
              width: 64,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    widget.field,
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 120,
                      child: RotatedBox(
                        quarterTurns: 3,
                        child: ThinSlider(
                          value: widget.value,
                          max: 100,
                          onChanged: widget.onChanged,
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

class ThinSlider extends StatelessWidget {
  const ThinSlider({
    super.key,
    required this.value,
    required this.max,
    required this.onChanged,
  });

  final double value;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 4,
        activeTrackColor: colorScheme.primary,
        inactiveTrackColor: colorScheme.onSurface.withValues(alpha: 0.16),
        thumbColor: Colors.white,
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 5,
          elevation: 1,
        ),
        overlayShape: SliderComponentShape.noOverlay,
        trackShape: const RoundedRectSliderTrackShape(),
      ),
      child: Slider(value: value, max: max, onChanged: onChanged),
    );
  }
}
