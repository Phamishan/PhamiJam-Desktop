import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phamijam/widgets/app_menu_item.dart';
import 'package:flutter/services.dart';
import 'package:marquee/marquee.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/widgets/artist_line.dart';
import 'package:phamijam/widgets/floating_player_inset.dart';
import 'package:phamijam/widgets/glass_surface.dart';
import 'package:phamijam/widgets/motion.dart';
import 'package:phamijam/widgets/page_design.dart';
import 'package:phamijam/widgets/repeat_count_menu.dart';
import 'package:phamijam/widgets/volume_hover.dart';

class PlaybackInterface extends StatefulWidget {
  final Duration progress;
  final Duration? duration;
  final bool isPlaying;
  final bool isMuted;
  final bool isShuffled;
  final PlayerRepeatMode repeatMode;
  final double currentSliderValue;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onPlayPauseToggle;
  final VoidCallback onPrevious;
  final VoidCallback onForward;
  final ValueChanged<double> onVolumeChange;
  final VoidCallback onCycleRepeat;
  final VoidCallback onShuffle;
  final VoidCallback onUnshuffle;
  final String artist;
  final String? videoId;
  final String songName;
  final List<dynamic> queue;
  final VoidCallback onQueuePressed;
  final bool isQueueOpen;
  final bool isLyricsOpen;
  final VoidCallback? onArtistTap;
  final VoidCallback? onLyricsPressed;
  final VoidCallback? onSleepTimerPressed;
  final VoidCallback? onSharePressed;
  final VoidCallback? onSharePlaylistPressed;
  final bool hasSleepTimer;
  final DateTime? sleepTimerEndsAt;
  final bool tinted;
  final String? remoteDeviceName;
  final bool playbackModesEnabled;
  final int? repeatCountTotal;
  final int repeatCountCurrent;
  final ValueChanged<int>? onRepeatCount;
  final VoidCallback? onCancelRepeatCount;

  const PlaybackInterface({
    super.key,
    required this.progress,
    required this.duration,
    required this.isPlaying,
    required this.isMuted,
    required this.currentSliderValue,
    required this.onSeek,
    required this.onPlayPauseToggle,
    required this.isShuffled,
    required this.repeatMode,
    required this.onPrevious,
    required this.onForward,
    required this.onVolumeChange,
    required this.onCycleRepeat,
    required this.onShuffle,
    required this.onUnshuffle,
    required this.artist,
    required this.songName,
    this.videoId,
    required this.queue,
    required this.onQueuePressed,
    this.isQueueOpen = false,
    this.isLyricsOpen = false,
    this.onArtistTap,
    this.onLyricsPressed,
    this.onSleepTimerPressed,
    this.onSharePressed,
    this.onSharePlaylistPressed,
    this.hasSleepTimer = false,
    this.sleepTimerEndsAt,
    this.tinted = false,
    this.remoteDeviceName,
    this.playbackModesEnabled = true,
    this.repeatCountTotal,
    this.repeatCountCurrent = 1,
    this.onRepeatCount,
    this.onCancelRepeatCount,
  });

  @override
  State<PlaybackInterface> createState() => _PlaybackInterfaceState();
}

class _PlaybackInterfaceState extends State<PlaybackInterface> {
  static const double _centreWidth = 440;
  static const double _controlsSideWidth = 170;
  static const double _minSideWidth = 136;
  static const double _horizontalPadding = 20;
  static const _remoteVolumeDelay = Duration(seconds: 2);

  double? _requestedVolume;
  Timer? _requestedVolumeTimer;

  double? oldVolume;
  late final TextEditingController _volumeController;
  late final FocusNode _volumeFocusNode;

  @override
  void initState() {
    super.initState();
    _volumeController = TextEditingController(
      text: widget.currentSliderValue.round().toString(),
    );
    _volumeFocusNode = FocusNode()..addListener(_handleVolumeFocus);
  }

  double get _volume =>
      (_requestedVolume ?? widget.currentSliderValue).clamp(0, 100).toDouble();

  void _changeVolume(double value) {
    if (widget.remoteDeviceName != null) {
      setState(() => _requestedVolume = value);
      _showVolumeInField();
      _requestedVolumeTimer?.cancel();
      _requestedVolumeTimer = Timer(_remoteVolumeDelay, () {
        setState(() => _requestedVolume = null);
        _showVolumeInField();
      });
    }
    widget.onVolumeChange(value);
    if (value > 0) oldVolume = value;
  }

  void _handleVolumeFocus() {
    if (_volumeFocusNode.hasFocus) {
      _volumeController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _volumeController.text.length,
      );
    } else {
      _showVolumeInField();
    }
  }

  void _showVolumeInField() {
    if (_volumeFocusNode.hasFocus) return;
    final text = _volume.round().toString();
    if (_volumeController.text != text) _volumeController.text = text;
  }

  @override
  void didUpdateWidget(covariant PlaybackInterface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.remoteDeviceName != widget.remoteDeviceName) {
      _requestedVolumeTimer?.cancel();
      _requestedVolume = null;
    }
    _showVolumeInField();
  }

  @override
  void dispose() {
    _requestedVolumeTimer?.cancel();
    _volumeController.dispose();
    _volumeFocusNode.dispose();
    super.dispose();
  }

  void handleToggleVolume() {
    if (_volume > 0) {
      oldVolume = _volume;
      _changeVolume(0);
    } else {
      final restoredVolume = (oldVolume != null && oldVolume! > 0)
          ? oldVolume!
          : 20.0;
      _changeVolume(restoredVolume);
    }
  }

  void handleSliderChange(double value) {
    _changeVolume(value);
  }

  void _applyTypedVolume() {
    final parsed = double.tryParse(_volumeController.text.trim());
    if (parsed == null || parsed == _volume.round()) {
      _volumeController.text = _volume.round().toString();
      return;
    }
    final value = parsed.clamp(0, 100).toDouble();
    _volumeController.text = value.round().toString();
    _changeVolume(value);
  }

  void toggleShuffled() {
    if (widget.isShuffled) {
      widget.onUnshuffle();
    } else {
      widget.onShuffle();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: kFloatingPlayerHeight,
      child: GlassSurface(
        borderRadius: BorderRadius.circular(32),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: widget.tinted
                ? LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      colorScheme.primary.withValues(alpha: 0.16),
                      colorScheme.primary.withValues(alpha: 0.04),
                    ],
                  )
                : null,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final inner = constraints.maxWidth - _horizontalPadding * 2;
              final centre = (inner - _minSideWidth * 2).clamp(
                0.0,
                _centreWidth,
              );
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _horizontalPadding,
                ),
                child: Row(
                  children: [
                    Expanded(child: _buildTrackInfo(colorScheme)),
                    const SizedBox(width: 12),
                    SizedBox(width: centre, child: _buildCentre(colorScheme)),
                    const SizedBox(width: 12),
                    Expanded(child: _buildRightControls(colorScheme)),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildTrackInfo(ColorScheme colorScheme) {
    final titleStyle = TextStyle(
      color: colorScheme.onSurface,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    );
    return TooltipVisibility(
      visible: true,
      child: Tooltip(
        message: '${widget.songName}\n${cleanArtistName(widget.artist)}',
        waitDuration: const Duration(milliseconds: 500),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: 22,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final painter = TextPainter(
                    text: TextSpan(text: widget.songName, style: titleStyle),
                    maxLines: 1,
                    textDirection: TextDirection.ltr,
                    textScaler: MediaQuery.textScalerOf(context),
                  )..layout();
                  final overflows = painter.width > constraints.maxWidth;
                  painter.dispose();
                  if (!overflows) {
                    return Text(
                      widget.songName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle,
                    );
                  }
                  return Marquee(
                    text: widget.songName,
                    style: titleStyle,
                    scrollAxis: Axis.horizontal,
                    blankSpace: 36,
                    velocity: 26,
                    pauseAfterRound: const Duration(milliseconds: 900),
                    accelerationDuration: const Duration(milliseconds: 600),
                    accelerationCurve: Curves.linear,
                    decelerationDuration: const Duration(milliseconds: 450),
                    decelerationCurve: Curves.easeOut,
                  );
                },
              ),
            ),
            const SizedBox(height: 2),
            ArtistLine(
              artist: widget.artist,
              title: widget.songName,
              videoId: widget.videoId,
              onTap: widget.onArtistTap,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCentre(ColorScheme colorScheme) {
    final modesTap = widget.playbackModesEnabled;
    Widget side(List<Widget> children, Alignment alignment) => SizedBox(
      width: _controlsSideWidth,
      child: Align(
        alignment: alignment,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignment,
          child: Row(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        side([
          ShuffleButton(
            dense: true,
            active: widget.isShuffled,
            onTap: modesTap ? toggleShuffled : null,
          ),
          const SizedBox(width: 6),
          _BarIconButton(
            icon: Icons.skip_previous_rounded,
            size: 40,
            iconSize: 28,
            color: colorScheme.onSurface,
            onPressed: widget.onPrevious,
          ),
          const SizedBox(width: 4),
        ], Alignment.centerRight),
        _PlayButton(
          isPlaying: widget.isPlaying,
          onPressed: widget.onPlayPauseToggle,
        ),
        side([
          const SizedBox(width: 4),
          _BarIconButton(
            icon: Icons.skip_next_rounded,
            size: 40,
            iconSize: 28,
            color: colorScheme.onSurface,
            onPressed: widget.onForward,
          ),
          const SizedBox(width: 6),
          RepeatCountTarget(
            activeTotal: widget.repeatCountTotal,
            activeCurrent: widget.repeatCountCurrent,
            onRepeat: modesTap ? widget.onRepeatCount : null,
            onCancel: widget.onCancelRepeatCount ?? () {},
            child: RepeatButton(
              dense: true,
              mode: widget.repeatMode,
              onTap: modesTap ? widget.onCycleRepeat : null,
            ),
          ),
        ], Alignment.centerLeft),
      ],
    );

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          height: 48,
          child: FittedBox(fit: BoxFit.scaleDown, child: controls),
        ),
        const SizedBox(height: 4),
        _SeekBar(
          progress: widget.progress,
          total: widget.duration ?? Duration.zero,
          onSeek: widget.onSeek,
        ),
      ],
    );
  }

  Widget _buildRightControls(ColorScheme colorScheme) {
    final iconColor = colorScheme.onSurfaceVariant;
    final hasShare =
        widget.onSharePressed != null || widget.onSharePlaylistPressed != null;
    final hasLyrics = widget.onLyricsPressed != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        const essentials = 134.0;
        final remote = width >= essentials + 90
            ? widget.remoteDeviceName
            : null;
        final remoteChipWidth = remote != null ? 170.0 : 0.0;
        final available = width - remoteChipWidth;
        final sleepWidth = widget.onSleepTimerPressed == null
            ? 0.0
            : widget.hasSleepTimer
            ? 90.0
            : 40.0;
        final showSlider = available - sleepWidth >= 300;
        final collapseExtras = available - sleepWidth < 170;
        final foldSleepTimer =
            sleepWidth > 0 && available - sleepWidth < essentials;
        final volume = _volume;

        final children = <Widget>[
          if (remote != null) Flexible(child: _RemoteChip(deviceName: remote)),
          if (widget.onSleepTimerPressed != null && !foldSleepTimer)
            _SleepTimerButton(
              hasSleepTimer: widget.hasSleepTimer,
              endsAt: widget.sleepTimerEndsAt,
              onPressed: widget.onSleepTimerPressed!,
            ),
          if (collapseExtras && (hasShare || hasLyrics || foldSleepTimer))
            _buildMoreMenu(
              foldSleepTimer && widget.hasSleepTimer
                  ? colorScheme.primary
                  : iconColor,
              withSleepTimer: foldSleepTimer,
            )
          else ...[
            if (hasShare) _buildShareButton(iconColor),
            if (hasLyrics)
              _BarIconButton(
                icon: widget.isLyricsOpen
                    ? Icons.lyrics_rounded
                    : Icons.lyrics_outlined,
                color: widget.isLyricsOpen ? colorScheme.primary : iconColor,
                onPressed: widget.onLyricsPressed,
              ),
          ],
          _BarIconButton(
            icon: Icons.queue_music_rounded,
            color: widget.isQueueOpen ? colorScheme.primary : iconColor,
            onPressed: widget.onQueuePressed,
          ),
          Container(
            width: 1,
            height: 24,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            color: colorScheme.onSurface.withValues(alpha: 0.12),
          ),
          VolumeHover(
            enabled: !showSlider,
            field: _buildVolumeField(colorScheme, inPopup: true),
            fieldFocus: _volumeFocusNode,
            value: volume,
            onChanged: handleSliderChange,
            child: _BarIconButton(
              icon: volume <= 0
                  ? Icons.volume_off_rounded
                  : volume < 50
                  ? Icons.volume_down_rounded
                  : Icons.volume_up_rounded,
              color: iconColor,
              onPressed: handleToggleVolume,
            ),
          ),
          if (showSlider) ...[
            SizedBox(
              width: 88,
              child: ThinSlider(
                value: volume,
                max: 100,
                onChanged: handleSliderChange,
              ),
            ),
            _buildVolumeField(colorScheme),
          ],
        ];

        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: children,
        );
      },
    );
  }

  Widget _buildVolumeField(ColorScheme colorScheme, {bool inPopup = false}) {
    final style = TextStyle(
      color: colorScheme.onSurfaceVariant,
      fontSize: 12,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return SizedBox(
      width: 48,
      child: TextField(
        controller: _volumeController,
        focusNode: _volumeFocusNode,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.right,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(3),
        ],
        style: style,
        decoration: InputDecoration(
          isDense: true,
          filled: inPopup,
          fillColor: colorScheme.onSurface.withValues(alpha: 0.08),
          suffixText: '%',
          suffixStyle: style,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 6,
          ),
          border: InputBorder.none,
          enabledBorder: inPopup
              ? OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                )
              : InputBorder.none,
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: colorScheme.primary.withValues(alpha: 0.6),
            ),
          ),
        ),
        onSubmitted: (_) => _applyTypedVolume(),
        onTapOutside: (_) {
          if (!_volumeFocusNode.hasFocus) return;
          _applyTypedVolume();
          _volumeFocusNode.unfocus();
        },
      ),
    );
  }

  Widget _buildShareButton(Color iconColor) {
    final shareSong = widget.onSharePressed;
    final sharePlaylist = widget.onSharePlaylistPressed;
    if (sharePlaylist == null) {
      return _BarIconButton(
        icon: Icons.ios_share_rounded,
        color: iconColor,
        onPressed: shareSong,
      );
    }
    return PopupMenuButton<String>(
      tooltip: '',
      icon: Icon(Icons.ios_share_rounded, color: iconColor, size: 20),
      style: _BarIconButton.styleFor(context, 36),
      position: PopupMenuPosition.over,
      onSelected: (value) {
        if (value == 'share_song') {
          shareSong?.call();
        } else if (value == 'share_playlist') {
          sharePlaylist.call();
        }
      },
      itemBuilder: (context) => [
        if (shareSong != null)
          const AppMenuItem(
            value: 'share_song',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.music_note_rounded),
              title: Text('Share song'),
            ),
          ),
        const AppMenuItem(
          value: 'share_playlist',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.queue_music_rounded),
            title: Text('Share playlist'),
          ),
        ),
      ],
    );
  }

  Widget _buildMoreMenu(Color iconColor, {required bool withSleepTimer}) {
    return PopupMenuButton<String>(
      tooltip: '',
      icon: Icon(Icons.more_horiz_rounded, color: iconColor, size: 20),
      style: _BarIconButton.styleFor(context, 36),
      position: PopupMenuPosition.over,
      onSelected: (value) {
        switch (value) {
          case 'share_song':
            widget.onSharePressed?.call();
          case 'share_playlist':
            widget.onSharePlaylistPressed?.call();
          case 'lyrics':
            widget.onLyricsPressed?.call();
          case 'sleep_timer':
            widget.onSleepTimerPressed?.call();
        }
      },
      itemBuilder: (context) => [
        if (widget.onLyricsPressed != null)
          const AppMenuItem(
            value: 'lyrics',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.lyrics_outlined),
              title: Text('Lyrics'),
            ),
          ),
        if (widget.onSharePressed != null)
          const AppMenuItem(
            value: 'share_song',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.music_note_rounded),
              title: Text('Share song'),
            ),
          ),
        if (widget.onSharePlaylistPressed != null)
          const AppMenuItem(
            value: 'share_playlist',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.queue_music_rounded),
              title: Text('Share playlist'),
            ),
          ),
        if (withSleepTimer)
          AppMenuItem(
            value: 'sleep_timer',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                widget.hasSleepTimer
                    ? Icons.bedtime_rounded
                    : Icons.bedtime_outlined,
              ),
              title: const Text('Sleep timer'),
            ),
          ),
      ],
    );
  }
}

class _BarIconButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;

  const _BarIconButton({
    required this.icon,
    required this.color,
    required this.onPressed,
    this.size = 36,
    this.iconSize = 20,
  });

  static ButtonStyle styleFor(BuildContext context, double size) {
    final colorScheme = Theme.of(context).colorScheme;
    return IconButton.styleFrom(
      fixedSize: Size.square(size),
      minimumSize: Size.square(size),
      padding: EdgeInsets.zero,
      hoverColor: colorScheme.onSurface.withValues(alpha: 0.08),
      highlightColor: colorScheme.onSurface.withValues(alpha: 0.12),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      style: styleFor(context, size),
      icon: Icon(icon, size: iconSize, color: color),
    );
  }
}

class _PlayButton extends StatelessWidget {
  final bool isPlaying;
  final VoidCallback onPressed;

  const _PlayButton({required this.isPlaying, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return PressBounce(
      child: Material(
        color: colorScheme.primary,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox.square(
            dimension: 48,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: Icon(
                isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                key: ValueKey(isPlaying),
                size: 30,
                color: colorScheme.onPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SleepTimerButton extends StatelessWidget {
  final bool hasSleepTimer;
  final DateTime? endsAt;
  final VoidCallback onPressed;

  const _SleepTimerButton({
    required this.hasSleepTimer,
    required this.endsAt,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (!hasSleepTimer) {
      return _BarIconButton(
        icon: Icons.bedtime_outlined,
        color: colorScheme.onSurfaceVariant,
        onPressed: onPressed,
      );
    }
    String? label;
    final ends = endsAt;
    if (ends != null) {
      final left = ends.difference(DateTime.now());
      label = left.inSeconds < 60
          ? '<1 min'
          : '${(left.inSeconds / 60).ceil()} min';
    }
    return Tooltip(
      message: label != null
          ? 'Sleep timer: $label left'
          : 'Sleep timer: end of song',
      child: Material(
        color: colorScheme.primary.withValues(alpha: 0.16),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: label != null ? 10 : 8),
            child: SizedBox(
              height: 34,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.bedtime_rounded,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                  if (label != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        color: colorScheme.primary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RemoteChip extends StatelessWidget {
  final String deviceName;

  const _RemoteChip({required this.deviceName});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 30,
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: ShapeDecoration(
        color: colorScheme.primary.withValues(alpha: 0.16),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cast_connected_rounded,
            size: 16,
            color: colorScheme.primary,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'Playing on $deviceName',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colorScheme.primary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SeekBar extends StatefulWidget {
  final Duration progress;
  final Duration total;
  final ValueChanged<Duration> onSeek;

  const _SeekBar({
    required this.progress,
    required this.total,
    required this.onSeek,
  });

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  bool _hovering = false;
  double? _dragMs;

  static String _format(Duration d) {
    final totalSeconds = d.inSeconds < 0 ? 0 : d.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
    }
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final totalMs = widget.total.inMilliseconds.toDouble();
    final enabled = totalMs > 0;
    final progressMs = widget.progress.inMilliseconds
        .clamp(0, enabled ? totalMs.toInt() : 0)
        .toDouble();
    final value = _dragMs ?? progressMs;
    final active = enabled && (_hovering || _dragMs != null);
    final timeStyle = TextStyle(
      color: colorScheme.onSurfaceVariant,
      fontSize: 11,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: SizedBox(
        height: 20,
        child: Row(
          children: [
            SizedBox(
              width: 40,
              child: Text(
                _format(Duration(milliseconds: value.round())),
                textAlign: TextAlign.right,
                style: timeStyle,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: active ? 6 : 4),
                duration: const Duration(milliseconds: 140),
                builder: (context, trackHeight, _) => SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: trackHeight,
                    activeTrackColor: colorScheme.primary,
                    inactiveTrackColor: colorScheme.onSurface.withValues(
                      alpha: 0.16,
                    ),
                    disabledActiveTrackColor: colorScheme.onSurface.withValues(
                      alpha: 0.16,
                    ),
                    disabledInactiveTrackColor: colorScheme.onSurface
                        .withValues(alpha: 0.16),
                    thumbColor: Colors.white,
                    thumbShape: RoundSliderThumbShape(
                      enabledThumbRadius: active ? 6 : 0,
                      disabledThumbRadius: 0,
                      elevation: active ? 2 : 0,
                    ),
                    overlayShape: SliderComponentShape.noOverlay,
                    trackShape: const _StableTrackShape(),
                    showValueIndicator: ShowValueIndicator.onlyForContinuous,
                    valueIndicatorColor: colorScheme.surfaceContainerHighest,
                    valueIndicatorTextStyle: TextStyle(
                      color: colorScheme.onSurface,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Slider(
                    value: value.clamp(0, enabled ? totalMs : 1),
                    max: enabled ? totalMs : 1,
                    label: _format(Duration(milliseconds: value.round())),
                    onChangeStart: enabled
                        ? (v) => setState(() => _dragMs = v)
                        : null,
                    onChanged: enabled
                        ? (v) => setState(() => _dragMs = v)
                        : null,
                    onChangeEnd: enabled
                        ? (v) {
                            widget.onSeek(Duration(milliseconds: v.round()));
                            setState(() => _dragMs = null);
                          }
                        : null,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 40,
              child: Text(_format(widget.total), style: timeStyle),
            ),
          ],
        ),
      ),
    );
  }
}

class _StableTrackShape extends RoundedRectSliderTrackShape {
  const _StableTrackShape();

  static const double _inset = 6;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final trackHeight = sliderTheme.trackHeight ?? 4;
    final top = offset.dy + (parentBox.size.height - trackHeight) / 2;
    return Rect.fromLTWH(
      offset.dx + _inset,
      top,
      parentBox.size.width - _inset * 2,
      trackHeight,
    );
  }
}
