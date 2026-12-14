import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/widgets/cached_image.dart';
import 'package:provider/provider.dart';

class ArtworkTheme extends StatefulWidget {
  const ArtworkTheme({super.key, required this.imageUrl, required this.child});

  final String? imageUrl;
  final Widget child;

  @override
  State<ArtworkTheme> createState() => _ArtworkThemeState();
}

class _ArtworkThemeState extends State<ArtworkTheme> {
  static final LinkedHashMap<String, ColorScheme> _cache =
      LinkedHashMap<String, ColorScheme>();
  static const int _cacheSize = 40;

  ColorScheme? _scheme;
  String? _key;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant ArtworkTheme oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) _resolve();
  }

  Future<void> _resolve() async {
    final url = widget.imageUrl;
    final brightness = Theme.of(context).brightness;
    if (url == null || url.isEmpty) {
      _key = null;
      if (_scheme != null) setState(() => _scheme = null);
      return;
    }
    final key = '${brightness.name}|$url';
    if (key == _key) return;
    _key = key;
    final cached = _cache[key];
    if (cached != null) {
      if (cached != _scheme) setState(() => _scheme = cached);
      return;
    }
    try {
      final scheme = await ColorScheme.fromImageProvider(
        provider: CachedImage.provider(url),
        brightness: brightness,
        dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
      );
      _cache.remove(key);
      _cache[key] = scheme;
      while (_cache.length > _cacheSize) {
        _cache.remove(_cache.keys.first);
      }
      if (mounted && _key == key) setState(() => _scheme = scheme);
    } catch (error) {
      Log.w('artwork', "couldn't read colors from cover", error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final scheme = _scheme;
    return AnimatedTheme(
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOut,
      data: scheme == null ? base : base.copyWith(colorScheme: scheme),
      child: widget.child,
    );
  }
}

class ArtworkScope extends StatefulWidget {
  const ArtworkScope({super.key, required this.child});

  final Widget child;

  static void setImageUrl(BuildContext context, String? url) {
    context.findAncestorStateOfType<_ArtworkScopeState>()?._set(url);
  }

  @override
  State<ArtworkScope> createState() => _ArtworkScopeState();
}

class _ArtworkScopeState extends State<ArtworkScope> {
  String? _url;

  void _set(String? url) {
    final next = (url == null || url.isEmpty) ? null : url;
    if (next == _url) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _url != next) setState(() => _url = next);
    });
  }

  @override
  Widget build(BuildContext context) {
    final enabled = context.select<SettingsProvider, bool>(
      (s) => s.artworkColors,
    );
    return ArtworkTheme(imageUrl: enabled ? _url : null, child: widget.child);
  }
}
