import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

abstract final class CachedImage {
  static final CacheManager _cache = CacheManager(
    Config(
      'phamijamImages',
      stalePeriod: const Duration(days: 30),
      maxNrOfCacheObjects: 2000,
    ),
  );

  static ImageProvider provider(String url) =>
      CachedNetworkImageProvider(url, cacheManager: _cache);

  static final RegExp _letterboxedYouTube = RegExp(
    r'^https?://i\d*\.ytimg\.com/vi(?:_webp)?/[^/?]+/'
    r'(?:default|hqdefault|sddefault|0)\.(?:jpg|webp)$',
  );

  static bool isLetterboxedYouTube(String url) =>
      _letterboxedYouTube.hasMatch(url);

  static ImageProvider _sized(
    String src,
    int? cacheWidth,
    int? cacheHeight,
    BoxFit? fit,
  ) {
    final image = provider(src);
    if (cacheWidth == null || cacheHeight == null) {
      return ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, image);
    }
    final scale = fit == BoxFit.cover ? 2 : 1;
    return ResizeImage(
      image,
      width: cacheWidth * scale,
      height: cacheHeight * scale,
      policy: ResizeImagePolicy.fit,
    );
  }

  static Widget network(
    String src, {
    Key? key,
    ImageFrameBuilder? frameBuilder,
    ImageLoadingBuilder? loadingBuilder,
    ImageErrorWidgetBuilder? errorBuilder,
    String? semanticLabel,
    bool excludeFromSemantics = false,
    double? width,
    double? height,
    Color? color,
    Animation<double>? opacity,
    BlendMode? colorBlendMode,
    BoxFit? fit,
    AlignmentGeometry alignment = Alignment.center,
    ImageRepeat repeat = ImageRepeat.noRepeat,
    bool gaplessPlayback = false,
    FilterQuality filterQuality = FilterQuality.medium,
    bool isAntiAlias = false,
    int? cacheWidth,
    int? cacheHeight,
  }) {
    if (fit == BoxFit.cover && isLetterboxedYouTube(src)) {
      return _withoutBars(
        src,
        key: key,
        frameBuilder: frameBuilder,
        loadingBuilder: loadingBuilder,
        errorBuilder: errorBuilder,
        semanticLabel: semanticLabel,
        excludeFromSemantics: excludeFromSemantics,
        width: width,
        height: height,
        color: color,
        opacity: opacity,
        colorBlendMode: colorBlendMode,
        gaplessPlayback: gaplessPlayback,
        filterQuality: filterQuality,
        isAntiAlias: isAntiAlias,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
      );
    }
    return Image(
      key: key,
      image: _sized(src, cacheWidth, cacheHeight, fit),
      frameBuilder: frameBuilder,
      loadingBuilder: loadingBuilder,
      errorBuilder: errorBuilder,
      semanticLabel: semanticLabel,
      excludeFromSemantics: excludeFromSemantics,
      width: width,
      height: height,
      color: color,
      opacity: opacity,
      colorBlendMode: colorBlendMode,
      fit: fit,
      alignment: alignment,
      repeat: repeat,
      gaplessPlayback: gaplessPlayback,
      filterQuality: filterQuality,
      isAntiAlias: isAntiAlias,
    );
  }

  static Widget _withoutBars(
    String src, {
    Key? key,
    ImageFrameBuilder? frameBuilder,
    ImageLoadingBuilder? loadingBuilder,
    ImageErrorWidgetBuilder? errorBuilder,
    String? semanticLabel,
    required bool excludeFromSemantics,
    double? width,
    double? height,
    Color? color,
    Animation<double>? opacity,
    BlendMode? colorBlendMode,
    required bool gaplessPlayback,
    required FilterQuality filterQuality,
    required bool isAntiAlias,
    int? cacheWidth,
    int? cacheHeight,
  }) {
    return SizedBox(
      key: key,
      width: width,
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final boxWidth = constraints.maxWidth;
          final boxHeight = constraints.maxHeight;
          if (!boxWidth.isFinite || !boxHeight.isFinite) {
            return Image(
              image: _sized(src, cacheWidth, cacheHeight, BoxFit.cover),
              fit: BoxFit.cover,
              frameBuilder: frameBuilder,
              loadingBuilder: loadingBuilder,
              errorBuilder: errorBuilder,
              semanticLabel: semanticLabel,
              excludeFromSemantics: excludeFromSemantics,
              color: color,
              opacity: opacity,
              colorBlendMode: colorBlendMode,
              gaplessPlayback: gaplessPlayback,
              filterQuality: filterQuality,
              isAntiAlias: isAntiAlias,
            );
          }
          final pictureWidth = boxWidth > boxHeight * 16 / 9
              ? boxWidth
              : boxHeight * 16 / 9;
          final imageWidth = pictureWidth;
          final imageHeight = pictureWidth * 3 / 4;
          final decodeWidth = cacheWidth == null
              ? null
              : (cacheWidth * imageWidth / boxWidth).ceil();
          return ClipRect(
            child: OverflowBox(
              minWidth: imageWidth,
              maxWidth: imageWidth,
              minHeight: imageHeight,
              maxHeight: imageHeight,
              child: Image(
                image: ResizeImage.resizeIfNeeded(
                  decodeWidth,
                  null,
                  provider(src),
                ),
                width: imageWidth,
                height: imageHeight,
                fit: BoxFit.fill,
                frameBuilder: frameBuilder,
                loadingBuilder: loadingBuilder,
                errorBuilder: errorBuilder,
                semanticLabel: semanticLabel,
                excludeFromSemantics: excludeFromSemantics,
                color: color,
                opacity: opacity,
                colorBlendMode: colorBlendMode,
                gaplessPlayback: gaplessPlayback,
                filterQuality: filterQuality,
                isAntiAlias: isAntiAlias,
              ),
            ),
          );
        },
      ),
    );
  }
}
