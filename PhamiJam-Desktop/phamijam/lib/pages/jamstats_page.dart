import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:phamijam/widgets/app_menu_item.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:phamijam/components/app_flushbar.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/services/listening_history_service.dart';
import 'package:phamijam/services/wrapped_stats.dart';
import 'package:phamijam/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/models/play_event.dart';
import 'package:phamijam/providers/settings_provider.dart';
import 'package:phamijam/services/artist_profile_service.dart';
import 'package:phamijam/widgets/artwork_theme.dart';
import 'package:phamijam/widgets/jamstats/jamstats_share_card.dart';
import 'package:phamijam/widgets/jamstats/jamstats_slides.dart';
import 'package:phamijam/widgets/jamstats/jamstats_style.dart';

enum _JamstatsRange { week, month, year, allTime }

class JamstatsPage extends StatefulWidget {
  const JamstatsPage({super.key});

  @override
  State<JamstatsPage> createState() => _JamstatsPageState();
}

class _JamstatsPageState extends State<JamstatsPage> {
  WrappedStats? _stats;
  List<ListeningBucket> _timeline = const [];
  final Map<String, String> _artistPhotos = {};
  int _direction = 1;
  String? _loadError;
  int _slideIndex = 0;
  int _year = DateTime.now().year;
  int _earliestYear = DateTime.now().year;
  _JamstatsRange _range = _JamstatsRange.year;
  int _loadToken = 0;
  bool _triedLastYear = false;

  JamPeriod get _period {
    final now = DateTime.now();
    switch (_range) {
      case _JamstatsRange.week:
        return const JamPeriod(
          key: 'week',
          label: 'Last 7 days',
          phrase: 'this week',
          intro: 'Your week in PhamiJam.',
          empty: 'No listening in the last 7 days.',
        );
      case _JamstatsRange.month:
        return const JamPeriod(
          key: 'month',
          label: 'Last 30 days',
          phrase: 'this month',
          intro: 'Your month in PhamiJam.',
          empty: 'No listening in the last 30 days.',
        );
      case _JamstatsRange.allTime:
        return const JamPeriod(
          key: 'all-time',
          label: 'All time',
          phrase: 'overall',
          intro: 'Everything you have played on PhamiJam.',
          empty: 'No listening logged yet.',
        );
      case _JamstatsRange.year:
        final isCurrent = _year == now.year;
        return JamPeriod(
          key: '$_year',
          label: '$_year',
          phrase: isCurrent ? 'this year' : 'in $_year',
          intro: 'Your year in PhamiJam.',
          empty: isCurrent
              ? 'Play some music and your stats show up here.'
              : 'No listening logged for $_year.',
        );
    }
  }

  Future<(List<PlayEvent>, List<ListeningBucket>)> _loadRange() async {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final List<PlayEvent> events;
    var from = DateTime(_year);
    var to = tomorrow;
    switch (_range) {
      case _JamstatsRange.year:
        to = DateTime(_year + 1);
        events = await ListeningHistoryService.eventsSince(from, until: to);
      case _JamstatsRange.week:
        from = DateTime(now.year, now.month, now.day - 6);
        events = await ListeningHistoryService.eventsInRange(from, to);
      case _JamstatsRange.month:
        from = DateTime(now.year, now.month, now.day - 29);
        events = await ListeningHistoryService.eventsInRange(from, to);
      case _JamstatsRange.allTime:
        from = DateTime(await ListeningHistoryService.earliestEventYear());
        events = await ListeningHistoryService.eventsInRange(from, to);
        if (events.isNotEmpty) {
          final first = events.first.startedAt;
          from = DateTime(first.year, first.month, first.day);
        }
    }
    return (events, ListeningBucket.over(events, from, to));
  }

  void _selectRange(_JamstatsRange value) {
    if (value == _range) return;
    Log.i('jamstats', 'range -> ${value.name}');
    setState(() {
      _range = value;
      _slideIndex = 0;
    });
    _loadStats();
  }

  PlaybackModel? _playback;
  Timer? _slowLoadTimer;
  bool _sharing = false;
  bool _showSlowLoadHint = false;
  static const Duration _slowLoadHintDelay = Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    _loadStats();
    _loadEarliestYear();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_playback == null) {
      _playback = context.read<PlaybackModel>();
      final playback = _playback!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        playback.hideSidebarVideo();
      });
    }
  }

  @override
  void dispose() {
    _slowLoadTimer?.cancel();
    final playback = _playback;
    if (playback != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        playback.showSidebarVideo();
      });
    }
    super.dispose();
  }

  Future<void> _loadEarliestYear() async {
    final year = await ListeningHistoryService.earliestEventYear();
    if (!mounted) return;
    setState(() => _earliestYear = year);
  }

  Future<void> _loadStats() async {
    _slowLoadTimer?.cancel();
    _slowLoadTimer = Timer(_slowLoadHintDelay, () {
      if (mounted) setState(() => _showSlowLoadHint = true);
    });
    final token = ++_loadToken;
    setState(() {
      _stats = null;
      _loadError = null;
      _showSlowLoadHint = false;
    });
    try {
      final (events, timeline) = await _loadRange();
      if (!mounted || token != _loadToken) return;

      final now = DateTime.now();
      if (_range == _JamstatsRange.year &&
          _year == now.year &&
          now.month == 1 &&
          events.isEmpty &&
          !_triedLastYear) {
        _triedLastYear = true;
        final earliest = await ListeningHistoryService.earliestEventYear();
        if (!mounted || token != _loadToken) return;
        if (earliest < _year) {
          setState(() => _year = _year - 1);
          unawaited(_loadStats());
          return;
        }
      }

      final stats = WrappedStats.fromEvents(events);
      setState(() {
        _stats = stats;
        _timeline = timeline;
      });
      _loadArtistPhotos(stats);
    } catch (error, stackTrace) {
      Log.e('jamstats', 'failed to load stats', error, stackTrace);
      if (!mounted || token != _loadToken) return;
      setState(() => _loadError = "Couldn't load Jamstats.");
    } finally {
      if (token == _loadToken) _slowLoadTimer?.cancel();
    }
  }

  void _selectYear(int year) {
    if (year == _year) return;
    setState(() {
      _year = year;
      _slideIndex = 0;
    });
    _loadStats();
  }

  List<int> get _availableYears => [
    for (var y = DateTime.now().year; y >= _earliestYear; y--) y,
  ];

  void _loadArtistPhotos(WrappedStats stats) {
    for (final artist in stats.topArtists) {
      final name = artist.name;
      if (_artistPhotos.containsKey(name)) continue;
      unawaited(
        ArtistProfileService.resolve(artist.channelId ?? '', name).then((
          profile,
        ) {
          final photo = profile?.thumbnailUrl ?? '';
          if (photo.isEmpty || !mounted) return;
          setState(() => _artistPhotos[name] = photo);
        }),
      );
    }
  }

  Future<void> _shareCard(WrappedStats stats) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    final key = GlobalKey();
    final overlay = Overlay.of(context);
    await Future.wait([
      for (final track in stats.topTracks)
        JamArt.preload(context, track.thumbnailUrl),
    ]).timeout(const Duration(seconds: 8), onTimeout: () => const []);
    if (!mounted) return;
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: -4000,
        top: 0,
        width: JamstatsShareCard.width,
        height: JamstatsShareCard.height,
        child: Material(
          type: MaterialType.transparency,
          child: RepaintBoundary(
            key: key,
            child: JamstatsShareCard(stats: stats, periodLabel: _period.label),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('share card not rendered');
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('could not encode image');
      final dir =
          await getDownloadsDirectory() ??
          await getApplicationDocumentsDirectory();
      final file = File(
        '${dir.path}${Platform.pathSeparator}jamstats_${_period.key}.png',
      );
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      if (mounted) {
        AppFlushbar.success(context, 'Saved Jamstats card to ${file.path}');
      }
      if (Platform.isWindows) {
        await Process.run('explorer.exe', ['/select,', file.path]);
      } else {
        await launchUrl(Uri.directory(dir.path));
      }
    } catch (error) {
      Log.e('jamstats', 'share card failed', error);
      debugPrint('JamstatsPage: share failed: $error');
      if (mounted) {
        AppFlushbar.error(context, "Couldn't save your Jamstats card");
      }
    } finally {
      entry.remove();
      if (mounted) setState(() => _sharing = false);
    }
  }

  void _goTo(int index, int slideCount) {
    final next = index.clamp(0, slideCount - 1);
    if (next == _slideIndex) return;
    setState(() {
      _direction = next > _slideIndex ? 1 : -1;
      _slideIndex = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    final artworkColors = context.select<SettingsProvider, bool>(
      (s) => s.artworkColors,
    );
    final cover = JamArt.sources(
      stats?.topTracks.firstOrNull?.thumbnailUrl ?? '',
      large: false,
    ).firstOrNull;
    return Theme(
      data: AppTheme.dark(),
      child: ArtworkTheme(
        imageUrl: artworkColors ? cover : null,
        child: Builder(
          builder: (context) {
            final scheme = Theme.of(context).colorScheme;
            final hsl = HSLColor.fromColor(scheme.primaryContainer);
            return _buildPage(
              hsl
                  .withSaturation(hsl.saturation.clamp(0.0, 0.6))
                  .withLightness(hsl.lightness.clamp(0.14, 0.27))
                  .toColor(),
            );
          },
        ),
      ),
    );
  }

  Widget _buildPage(Color coverColor) {
    final stats = _stats;
    final hasStats = stats != null && !stats.isEmpty && _loadError == null;
    final slides = hasStats
        ? buildJamSlides(
            stats: stats,
            period: _period,
            timeline: _timeline,
            artistPhotos: _artistPhotos,
            coverColor: coverColor,
            saving: _sharing,
            onSave: () => _shareCard(stats),
            onRestart: () => _goTo(0, 1),
          )
        : const <JamSlide>[];
    final index = hasStats ? _slideIndex.clamp(0, slides.length - 1) : 0;
    final foreground = hasStats ? slides[index].foreground : JamColors.ink;

    void previous() => _goTo(index - 1, slides.length);
    void next() => _goTo(index + 1, slides.length);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): next,
        const SingleActivator(LogicalKeyboardKey.space): next,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): previous,
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: JamColors.gold,
          body: Stack(
            children: [
              Positioned.fill(
                child: hasStats
                    ? _buildSlide(slides[index], index, previous, next)
                    : _buildMessage(),
              ),
              if (hasStats)
                Positioned(
                  top: 12,
                  left: 20,
                  right: 20,
                  child: Row(
                    children: [
                      for (var i = 0; i < slides.length; i++)
                        Expanded(
                          child: Container(
                            height: 4,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: foreground.withValues(
                                alpha: i <= index ? 1 : 0.25,
                              ),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              Positioned(
                top: 26,
                left: 20,
                right: 14,
                child: Row(
                  children: [
                    if (_range == _JamstatsRange.year &&
                        _availableYears.length > 1)
                      _YearPicker(
                        year: _year,
                        years: _availableYears,
                        onSelected: _selectYear,
                      ),
                    const Spacer(),
                    if (hasStats)
                      IconButton(
                        onPressed: _sharing ? null : () => _shareCard(stats),
                        icon: Icon(Icons.download_rounded, color: foreground),
                      ),
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(Icons.close_rounded, color: foreground),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 20,
                right: 20,
                bottom: 16,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _RangePicker(range: _range, onSelected: _selectRange),
                    if (hasStats)
                      _Pill(
                        children: [
                          _ArrowButton(
                            icon: Icons.chevron_left_rounded,
                            onPressed: index == 0 ? null : previous,
                          ),
                          _ArrowButton(
                            icon: Icons.chevron_right_rounded,
                            onPressed: index == slides.length - 1 ? null : next,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSlide(
    JamSlide slide,
    int index,
    VoidCallback previous,
    VoidCallback next,
  ) {
    final key = ValueKey('$_loadToken-$index');
    final direction = _direction;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) =>
          details.globalPosition.dx < MediaQuery.sizeOf(context).width / 3
          ? previous()
          : next(),
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 480),
        switchInCurve: Curves.easeInOutCubic,
        switchOutCurve: Curves.easeInOutCubic,
        layoutBuilder: (current, previous) =>
            Stack(fit: StackFit.expand, children: [...previous, ?current]),
        transitionBuilder: (child, animation) => SlideTransition(
          position: Tween(
            begin: child.key == key
                ? Offset(direction.toDouble(), 0)
                : Offset(-0.25 * direction, 0),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
        child: ColoredBox(
          key: key,
          color: slide.background,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ?slide.backdrop,
              Padding(
                padding: const EdgeInsets.fromLTRB(48, 80, 48, 80),
                child: JamCanvas(child: slide.child),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessage() {
    final loadError = _loadError;
    final loading = loadError == null && _stats == null;
    final text =
        loadError ??
        (loading
            ? (_showSlowLoadHint
                  ? 'Still counting. Long histories take a moment.'
                  : 'Counting your plays')
            : _period.empty);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Jamstats', style: jamDisplay(64, JamColors.ink)),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: jamText(19, JamColors.ink),
            ),
            const SizedBox(height: 24),
            if (loading)
              SizedBox(
                width: 220,
                child: LinearProgressIndicator(
                  color: JamColors.ink,
                  backgroundColor: JamColors.ink.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              )
            else if (loadError != null)
              FilledButton(
                onPressed: _loadStats,
                style: FilledButton.styleFrom(
                  backgroundColor: JamColors.ink,
                  foregroundColor: JamColors.cream,
                ),
                child: const Text('Try again'),
              ),
          ],
        ),
      ),
    );
  }
}

class _YearPicker extends StatelessWidget {
  final int year;
  final List<int> years;
  final ValueChanged<int> onSelected;

  const _YearPicker({
    required this.year,
    required this.years,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return NoSelectedMenuFill(
      child: PopupMenuButton<int>(
        tooltip: '',
        initialValue: year,
        onSelected: onSelected,
        color: const Color(0xFF2A2210),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: kBrandGold.withValues(alpha: 0.3)),
        ),
        itemBuilder: (context) => [
          for (final y in years)
            AppMenuItem(
              value: y,
              selected: y == year,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 18,
                    child: y == year
                        ? Icon(Icons.check_rounded, color: kBrandGold, size: 18)
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$y',
                    style: TextStyle(
                      color: y == year ? kBrandGold : Colors.white,
                      fontWeight: y == year ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
        ],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: JamColors.ink.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$year',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.expand_more_rounded,
                color: Colors.white,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: JamColors.ink.withValues(alpha: 0.72),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class _ArrowButton extends StatelessWidget {
  const _ArrowButton({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      color: JamColors.cream,
      disabledColor: JamColors.cream.withValues(alpha: 0.3),
      constraints: const BoxConstraints.tightFor(width: 40, height: 30),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        minimumSize: const Size(40, 30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(icon, size: 24),
    );
  }
}

class _RangePicker extends StatelessWidget {
  const _RangePicker({required this.range, required this.onSelected});

  final _JamstatsRange range;
  final ValueChanged<_JamstatsRange> onSelected;

  static const _labels = {
    _JamstatsRange.week: 'Week',
    _JamstatsRange.month: 'Month',
    _JamstatsRange.year: 'Year',
    _JamstatsRange.allTime: 'All time',
  };

  @override
  Widget build(BuildContext context) {
    return _Pill(
      children: [
        for (final MapEntry(key: value, value: label) in _labels.entries)
          Material(
            color: value == range ? JamColors.gold : Colors.transparent,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onSelected(value),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Text(
                  label,
                  style: jamText(
                    14,
                    value == range ? JamColors.ink : JamColors.cream,
                    strong: true,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
