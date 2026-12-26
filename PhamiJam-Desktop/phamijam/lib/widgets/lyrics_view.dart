import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/services/lyrics_service.dart';
import 'package:provider/provider.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/widgets/now_playing_panel.dart';

class LyricsView extends StatefulWidget {
  const LyricsView({super.key});

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  late final PlaybackModel _playback;
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};

  static const double _activeLineAlignment = 0.35;

  String? _videoId;
  SongLyrics? _lyrics;
  bool _loading = true;
  String? _error;
  int _syncOffsetMs = 0;
  int _lastActiveIndex = -1;
  bool _userScrolling = false;
  bool _isAutoScrolling = false;
  Timer? _resumeAutoScrollTimer;

  @override
  void initState() {
    super.initState();
    _playback = context.read<PlaybackModel>();
    _playback.addListener(_handlePlaybackChanged);
    _load();
  }

  @override
  void dispose() {
    _playback.removeListener(_handlePlaybackChanged);
    _resumeAutoScrollTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (_isAutoScrolling) return false;
    if (notification is ScrollStartNotification) {
      _resumeAutoScrollTimer?.cancel();
      _userScrolling = true;
    } else if (notification is ScrollEndNotification) {
      _resumeAutoScrollTimer?.cancel();
      _resumeAutoScrollTimer = Timer(const Duration(seconds: 4), () {
        _userScrolling = false;
        _scrollToActive(animate: true);
      });
    }
    return false;
  }

  String? get _currentVideoId =>
      _playback.isRemoteControlling ? null : _playback.currentYouTubeVideoId;

  void _handlePlaybackChanged() {
    final videoId = _currentVideoId;
    if (videoId != _videoId) {
      _load();
      return;
    }
    _maybeAutoScroll();
  }

  Future<void> _load() async {
    final videoId = _currentVideoId;
    _videoId = videoId;
    _lineKeys.clear();
    setState(() {
      _loading = true;
      _error = null;
      _lyrics = null;
      _lastActiveIndex = -1;
    });

    if (videoId == null || videoId.isEmpty) {
      setState(() {
        _loading = false;
        _error = _playback.isRemoteControlling
            ? "Lyrics don't work while you control another device."
            : 'Lyrics only work for YouTube songs.';
      });
      return;
    }

    try {
      final lyrics = await LyricsService.fetchFor(
        videoId,
        title: _playback.songName,
        artist: _playback.artistName,
        durationSeconds: _playback.duration?.inSeconds,
      );
      final offset = await LyricsService.getSyncOffsetMs(videoId);
      if (!mounted || _currentVideoId != videoId) return;
      setState(() {
        _lyrics = lyrics;
        _syncOffsetMs = offset;
        _loading = false;
        _error = (lyrics == null || !lyrics.hasAny)
            ? 'No lyrics found for this song.'
            : null;
        _lastActiveIndex = _activeLineIndex();
      });
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToActive(animate: false),
      );
    } catch (error) {
      Log.w('lyrics', 'load failed', error);
      if (!mounted || _currentVideoId != videoId) return;
      setState(() {
        _loading = false;
        _error = "Couldn't load lyrics.";
      });
    }
  }

  Duration get _effectivePosition =>
      _playback.progress + Duration(milliseconds: _syncOffsetMs);

  int _activeLineIndex() {
    final synced = _lyrics?.synced;
    if (synced == null || synced.isEmpty) return -1;
    final position = _effectivePosition;
    for (var i = synced.length - 1; i >= 0; i--) {
      if (position >= synced[i].start) return i;
    }
    return -1;
  }

  void _maybeAutoScroll() {
    final synced = _lyrics?.synced;
    if (synced == null || synced.isEmpty) return;
    final index = _activeLineIndex();
    if (index < 0 || index == _lastActiveIndex) return;
    _lastActiveIndex = index;
    if (!mounted) return;
    setState(() {});
    _scrollToActive(animate: true);
  }

  void _scrollToActive({required bool animate}) {
    if (!mounted || _userScrolling || _lastActiveIndex < 0) return;
    final lineContext = _lineKeys[_lastActiveIndex]?.currentContext;
    if (lineContext == null) return;
    _isAutoScrolling = true;
    Scrollable.ensureVisible(
      lineContext,
      duration: animate ? const Duration(milliseconds: 300) : Duration.zero,
      curve: Curves.easeOut,
      alignment: _activeLineAlignment,
    ).whenComplete(() => _isAutoScrolling = false);
  }

  Future<void> _adjustOffset(int deltaMs) async {
    final videoId = _videoId;
    if (videoId == null) return;
    final next = _syncOffsetMs + deltaMs;
    setState(() => _syncOffsetMs = next);
    await LyricsService.setSyncOffsetMs(videoId, next);
  }

  void _seekToLine(LyricLine line) {
    final target = line.start - Duration(milliseconds: _syncOffsetMs);
    _playback.seekTo(target < Duration.zero ? Duration.zero : target);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final lyrics = _lyrics;
    if (_error != null || lyrics == null) {
      return PanelMessage(
        icon: Icons.lyrics_rounded,
        title: _error ?? 'No lyrics found for this song.',
        action: (_videoId ?? '').isEmpty
            ? null
            : FilledButton.tonal(
                onPressed: _load,
                child: const Text('Try again'),
              ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.black,
                Colors.black,
                Colors.transparent,
              ],
              stops: [0, 0.07, 0.86, 1],
            ).createShader(bounds),
            child: lyrics.hasSynced
                ? _buildSynced(context, lyrics.synced!)
                : _buildPlain(context, lyrics.plainText ?? ''),
          ),
        ),
        _buildFooter(context, lyrics),
      ],
    );
  }

  Widget _buildSynced(BuildContext context, List<LyricLine> lines) {
    final activeIndex = _activeLineIndex();
    return LayoutBuilder(
      builder: (context, constraints) =>
          NotificationListener<ScrollNotification>(
            onNotification: _handleScrollNotification,
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: EdgeInsets.fromLTRB(
                12,
                24,
                12,
                constraints.maxHeight * (1 - _activeLineAlignment),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, line) in lines.indexed)
                    _LyricLineTile(
                      key: _lineKeys.putIfAbsent(i, GlobalKey.new),
                      text: line.text.trim().isEmpty ? '♪' : line.text,
                      state: i == activeIndex
                          ? _LineState.active
                          : i < activeIndex
                          ? _LineState.sung
                          : _LineState.upcoming,
                      onTap: () => _seekToLine(line),
                    ),
                ],
              ),
            ),
          ),
    );
  }

  Widget _buildPlain(BuildContext context, String text) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 48),
      child: SizedBox(
        width: double.infinity,
        child: SelectableText(
          text,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontSize: 17,
            fontWeight: FontWeight.w500,
            height: 1.65,
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(BuildContext context, SongLyrics lyrics) {
    final colors = Theme.of(context).colorScheme;
    final muted = TextStyle(color: colors.onSurfaceVariant, fontSize: 12);
    final source = (lyrics.source ?? '')
        .replaceFirst(RegExp(r'^source:\s*', caseSensitive: false), '')
        .trim();
    final offset = _syncOffsetMs / 1000;

    return SizedBox(
      height: 48,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 10, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                !lyrics.hasSynced
                    ? [
                        'Not synced',
                        if (source.isNotEmpty) source,
                      ].join('  ·  ')
                    : source,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: muted,
              ),
            ),
            if (lyrics.hasSynced) ...[
              _SyncButton(
                icon: Icons.remove_rounded,
                onPressed: () => _adjustOffset(-250),
              ),
              if (_syncOffsetMs == 0)
                Text('Timing', style: muted)
              else
                TextButton(
                  onPressed: () => _adjustOffset(-_syncOffsetMs),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.zero,
                    textStyle: const TextStyle(
                      fontFamily: 'Lexend',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(
                    'Reset ${offset > 0 ? '+' : ''}${offset.toStringAsFixed(2)} s',
                  ),
                ),
              _SyncButton(
                icon: Icons.add_rounded,
                onPressed: () => _adjustOffset(250),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SyncButton extends StatelessWidget {
  const _SyncButton({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      visualDensity: VisualDensity.compact,
      icon: Icon(
        icon,
        size: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

enum _LineState { sung, active, upcoming }

class _LyricLineTile extends StatefulWidget {
  const _LyricLineTile({
    super.key,
    required this.text,
    required this.state,
    required this.onTap,
  });

  final String text;
  final _LineState state;
  final VoidCallback onTap;

  @override
  State<_LyricLineTile> createState() => _LyricLineTileState();
}

class _LyricLineTileState extends State<_LyricLineTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final alpha = switch (widget.state) {
      _LineState.active => 1.0,
      _ when _hovered => 0.8,
      _LineState.sung => 0.32,
      _LineState.upcoming => 0.5,
    };
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 220),
            style: DefaultTextStyle.of(context).style.copyWith(
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: alpha),
              fontSize: 22,
              fontWeight: FontWeight.w700,
              height: 1.28,
            ),
            child: Text(widget.text),
          ),
        ),
      ),
    );
  }
}
