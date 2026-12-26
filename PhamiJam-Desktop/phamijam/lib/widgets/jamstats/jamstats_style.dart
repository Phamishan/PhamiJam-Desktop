import 'package:flutter/material.dart';
import 'package:phamijam/theme/app_theme.dart';
import 'package:phamijam/widgets/cached_image.dart';

abstract final class JamColors {
  static const gold = kBrandGold;
  static const ink = Color(0xFF17130C);
  static const cream = Color(0xFFFBEFD5);
  static const brick = Color(0xFF9E3322);
  static const green = Color(0xFF1E4A40);
  static const plum = Color(0xFF3B1F3A);
}

TextStyle jamDisplay(double size, Color color) => TextStyle(
  color: color,
  fontSize: size,
  fontWeight: FontWeight.w700,
  height: 1.02,
  letterSpacing: size * -0.025,
);

TextStyle jamText(double size, Color color, {bool strong = false}) => TextStyle(
  color: color,
  fontSize: size,
  fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
  height: 1.3,
);

String jamNumber(int value) => value.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (match) => '${match[1]},',
);

String jamCount(int value, String singular) =>
    '${jamNumber(value)} $singular${value == 1 ? '' : 's'}';

class JamArt extends StatelessWidget {
  const JamArt({super.key, required this.url, this.large = false});

  final String url;
  final bool large;

  static final _youtube = RegExp(r'ytimg\.com/vi/([^/]+)/');
  static final _sized = RegExp(r'=w\d+-h\d+');

  static List<String> sources(String url, {required bool large}) {
    if (url.isEmpty) return const [];
    final id = _youtube.firstMatch(url)?.group(1);
    if (id != null) {
      return [
        if (large) 'https://i.ytimg.com/vi/$id/maxresdefault.jpg',
        'https://i.ytimg.com/vi/$id/mqdefault.jpg',
      ];
    }
    return [
      if (large && _sized.hasMatch(url)) url.replaceFirst(_sized, '=w800-h800'),
      url,
    ];
  }

  static Future<void> preload(BuildContext context, String url) async {
    for (final source in sources(url, large: true)) {
      if (!context.mounted) return;
      var failed = false;
      await precacheImage(
        CachedImage.provider(source),
        context,
        onError: (_, _) => failed = true,
      );
      if (!failed) return;
    }
  }

  @override
  Widget build(BuildContext context) => _build(sources(url, large: large));

  Widget _build(List<String> urls) {
    if (urls.isEmpty) {
      return const ColoredBox(
        color: Color(0xFF4A3D24),
        child: FractionallySizedBox(
          widthFactor: 0.4,
          heightFactor: 0.4,
          child: FittedBox(
            child: Icon(Icons.music_note_rounded, color: JamColors.gold),
          ),
        ),
      );
    }
    return CachedImage.network(
      urls.first,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => _build(urls.sublist(1)),
    );
  }
}

class JamReveal extends StatelessWidget {
  const JamReveal({
    super.key,
    required this.builder,
    this.duration = const Duration(milliseconds: 1100),
  });

  final Widget Function(BuildContext context, double t) builder;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return builder(context, 1);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => builder(context, t),
    );
  }
}
