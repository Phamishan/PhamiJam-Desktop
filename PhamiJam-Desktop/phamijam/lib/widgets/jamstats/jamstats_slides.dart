import 'dart:math';

import 'package:flutter/material.dart';
import 'package:phamijam/services/wrapped_stats.dart';
import 'package:phamijam/widgets/jamstats/jamstats_charts.dart';
import 'package:phamijam/widgets/jamstats/jamstats_share_card.dart';
import 'package:phamijam/widgets/jamstats/jamstats_style.dart';

class JamPeriod {
  const JamPeriod({
    required this.key,
    required this.label,
    required this.phrase,
    required this.intro,
    required this.empty,
  });

  final String key;
  final String label;
  final String phrase;
  final String intro;
  final String empty;
}

class JamSlide {
  const JamSlide({
    required this.background,
    required this.foreground,
    required this.child,
    this.backdrop,
  });

  final Color background;
  final Color foreground;
  final Widget child;
  final Widget? backdrop;
}

List<JamSlide> buildJamSlides({
  required WrappedStats stats,
  required JamPeriod period,
  required List<ListeningBucket> timeline,
  required Map<String, String> artistPhotos,
  required Color coverColor,
  required bool saving,
  required VoidCallback onSave,
  required VoidCallback onRestart,
}) {
  String photoOf(WrappedEntry artist) =>
      artistPhotos[artist.name] ?? artist.thumbnailUrl;

  final tracks = stats.topTracks;
  final artists = stats.topArtists;
  return [
    JamSlide(
      background: JamColors.gold,
      foreground: JamColors.ink,
      child: _IntroSlide(stats: stats, period: period),
    ),
    JamSlide(
      background: JamColors.ink,
      foreground: JamColors.cream,
      child: _MinutesSlide(stats: stats, timeline: timeline),
    ),
    if (tracks.isNotEmpty)
      JamSlide(
        background: coverColor,
        foreground: JamColors.cream,
        child: _TopSongSlide(song: tracks.first),
      ),
    if (tracks.length > 1)
      JamSlide(
        background: JamColors.cream,
        foreground: JamColors.ink,
        child: _SongRankingSlide(songs: tracks),
      ),
    if (artists.isNotEmpty)
      JamSlide(
        background: JamColors.brick,
        foreground: JamColors.cream,
        backdrop: _ArtistPhoto(url: photoOf(artists.first)),
        child: _TopArtistSlide(
          artist: artists.first,
          percent: stats.topArtistPercent,
          period: period,
        ),
      ),
    if (artists.length > 1)
      JamSlide(
        background: JamColors.green,
        foreground: JamColors.cream,
        child: _LineupSlide(artists: artists, photoOf: photoOf),
      ),
    JamSlide(
      background: JamColors.plum,
      foreground: JamColors.cream,
      child: _HabitsSlide(stats: stats),
    ),
    JamSlide(
      background: JamColors.gold,
      foreground: JamColors.ink,
      child: _SummarySlide(
        stats: stats,
        period: period,
        saving: saving,
        onSave: onSave,
        onRestart: onRestart,
      ),
    ),
  ];
}

class JamCanvas extends StatelessWidget {
  const JamCanvas({super.key, required this.child});

  static const Size _smallest = Size(1100, 560);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final scale = min(
          size.width / _smallest.width,
          size.height / _smallest.height,
        );
        if (scale <= 0) return const SizedBox.shrink();
        return FittedBox(
          child: SizedBox.fromSize(size: size / scale, child: child),
        );
      },
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.value,
    required this.label,
    required this.color,
  });

  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: jamDisplay(44, color)),
        Text(label, style: jamText(18, color.withValues(alpha: 0.85))),
      ],
    );
  }
}

class _IntroSlide extends StatelessWidget {
  const _IntroSlide({required this.stats, required this.period});

  final WrappedStats stats;
  final JamPeriod period;

  @override
  Widget build(BuildContext context) {
    final covers = stats.topTracks;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Jamstats', style: jamDisplay(44, JamColors.ink)),
              Expanded(
                child: FittedBox(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    period.label.replaceFirst(' ', '\n'),
                    style: jamDisplay(
                      300,
                      JamColors.ink,
                    ).copyWith(height: 0.95),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(period.intro, style: jamText(23, JamColors.ink)),
            ],
          ),
        ),
        const SizedBox(width: 56),
        SizedBox(
          width: 290,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, track) in covers.indexed) ...[
                if (i > 0) const SizedBox(height: 8),
                Expanded(
                  flex: i == 0 ? 2 : 1,
                  child: JamReveal(
                    duration: Duration(milliseconds: 700 + i * 160),
                    builder: (context, t) => Transform.translate(
                      offset: Offset(420 * (1 - t), 0),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: JamArt(url: track.thumbnailUrl, large: true),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _MinutesSlide extends StatelessWidget {
  const _MinutesSlide({required this.stats, required this.timeline});

  final WrappedStats stats;
  final List<ListeningBucket> timeline;

  String get _asTime {
    final hours = stats.totalMinutes ~/ 60;
    if (hours < 2) return '';
    if (hours < 48) return "That's $hours hours of music. ";
    final rest = hours % 24;
    return "That's ${jamCount(hours ~/ 24, 'day')}"
        '${rest == 0 ? '' : ' and ${jamCount(rest, 'hour')}'} of music. ';
  }

  @override
  Widget build(BuildContext context) {
    final busiest = timeline.isEmpty
        ? null
        : timeline.reduce((best, b) => b.ms > best.ms ? b : best);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            JamReveal(
              builder: (context, t) => Text(
                jamNumber((stats.totalMinutes * t).round()),
                style: jamDisplay(150, JamColors.gold),
              ),
            ),
            const SizedBox(width: 18),
            Text(
              stats.totalMinutes == 1 ? 'minute' : 'minutes',
              style: jamDisplay(44, JamColors.cream),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          '$_asTime${jamCount(stats.totalPlays, 'play')} of '
          '${stats.uniqueTracks == 1 ? '1 song' : '${jamNumber(stats.uniqueTracks)} different songs'}.',
          style: jamText(22, JamColors.cream),
        ),
        const SizedBox(height: 28),
        if (busiest != null && timeline.length > 1) ...[
          Text(
            'You listened most ${busiest.phrase}',
            style: jamText(20, JamColors.cream, strong: true),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: JamColumns(
              bars: [
                for (final bucket in timeline)
                  JamBar(label: bucket.label, name: bucket.name, ms: bucket.ms),
              ],
              color: JamColors.gold,
              textColor: JamColors.cream,
              surface: JamColors.ink,
            ),
          ),
        ],
      ],
    );
  }
}

class _TopSongSlide extends StatelessWidget {
  const _TopSongSlide({required this.song});

  final WrappedEntry song;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _Record(url: song.thumbnailUrl, size: 400),
        const SizedBox(width: 52),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your top song',
                style: jamText(22, JamColors.cream, strong: true),
              ),
              const SizedBox(height: 12),
              Text(
                song.name,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: jamDisplay(
                  song.name.length > 34 ? 42 : 58,
                  JamColors.cream,
                ),
              ),
              if (song.subtitle.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  song.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: jamText(24, JamColors.cream),
                ),
              ],
              const SizedBox(height: 36),
              _PlaysAndMinutes(entry: song),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlaysAndMinutes extends StatelessWidget {
  const _PlaysAndMinutes({required this.entry});

  final WrappedEntry entry;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _Figure(
          value: jamNumber(entry.plays),
          label: entry.plays == 1 ? 'play' : 'plays',
          color: JamColors.cream,
        ),
        const SizedBox(width: 44),
        _Figure(
          value: jamNumber(entry.minutes),
          label: entry.minutes == 1 ? 'minute' : 'minutes',
          color: JamColors.cream,
        ),
      ],
    );
  }
}

class _Record extends StatefulWidget {
  const _Record({required this.url, required this.size});

  final String url;
  final double size;

  @override
  State<_Record> createState() => _RecordState();
}

class _RecordState extends State<_Record> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _spin.stop();
    } else if (!_spin.isAnimating) {
      _spin.repeat();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final disc = size * 0.94;
    return SizedBox(
      width: size * 1.4,
      height: size,
      child: JamReveal(
        duration: const Duration(milliseconds: 1400),
        builder: (context, t) => Stack(
          children: [
            Positioned(
              left: size * 0.03 + size * 0.42 * t,
              top: (size - disc) / 2,
              width: disc,
              height: disc,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: const _GroovePainter(),
                  child: Center(
                    child: RotationTransition(
                      turns: _spin,
                      child: ClipOval(
                        child: SizedBox.square(
                          dimension: disc * 0.36,
                          child: JamArt(url: widget.url),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Container(
              width: size,
              height: size,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x66000000),
                    blurRadius: 24,
                    offset: Offset(6, 8),
                  ),
                ],
              ),
              child: JamArt(url: widget.url, large: true),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroovePainter extends CustomPainter {
  const _GroovePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final bounds = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(center, radius, Paint()..color = const Color(0xFF0E0D0C));
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x1AFFFFFF);
    for (var r = radius * 0.42; r < radius * 0.97; r += 5) {
      canvas.drawCircle(center, r, groove);
    }
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const SweepGradient(
          colors: [
            Color(0x00FFFFFF),
            Color(0x2EFFFFFF),
            Color(0x00FFFFFF),
            Color(0x00FFFFFF),
            Color(0x2EFFFFFF),
            Color(0x00FFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: [0.02, 0.1, 0.18, 0.52, 0.6, 0.68, 1],
        ).createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(_GroovePainter old) => false;
}

class _SongRankingSlide extends StatelessWidget {
  const _SongRankingSlide({required this.songs});

  final List<WrappedEntry> songs;

  @override
  Widget build(BuildContext context) {
    final most = songs.fold(1, (best, song) => max(best, song.plays));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'The songs you kept playing',
          style: jamDisplay(52, JamColors.ink),
        ),
        const SizedBox(height: 20),
        for (final (i, song) in songs.indexed)
          Expanded(
            child: Row(
              children: [
                SizedBox(
                  width: 58,
                  child: Text(
                    '${i + 1}',
                    style: jamDisplay(46, JamColors.brick),
                  ),
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: SizedBox.square(
                    dimension: 70,
                    child: JamArt(url: song.thumbnailUrl),
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  flex: 5,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jamText(22, JamColors.ink, strong: true),
                      ),
                      if (song.subtitle.isNotEmpty)
                        Text(
                          song.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: jamText(
                            17,
                            JamColors.ink.withValues(alpha: 0.75),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 24),
                Expanded(
                  flex: 5,
                  child: JamReveal(
                    duration: Duration(milliseconds: 800 + i * 120),
                    builder: (context, t) => Row(
                      children: [
                        Flexible(
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: max(0.01, song.plays / most * t),
                            child: Container(
                              height: 24,
                              decoration: const BoxDecoration(
                                color: JamColors.brick,
                                borderRadius: BorderRadius.horizontal(
                                  right: Radius.circular(5),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        SizedBox(
                          width: 104,
                          child: Text(
                            jamCount(song.plays, 'play'),
                            maxLines: 1,
                            style: jamText(18, JamColors.ink, strong: true),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ArtistPhoto extends StatelessWidget {
  const _ArtistPhoto({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Spacer(flex: 56),
        Expanded(
          flex: 44,
          child: SizedBox.expand(
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x99000000), Color(0x00000000)],
                  stops: [0, 0.22],
                ),
              ),
              child: JamArt(url: url, large: true),
            ),
          ),
        ),
      ],
    );
  }
}

class _TopArtistSlide extends StatelessWidget {
  const _TopArtistSlide({
    required this.artist,
    required this.percent,
    required this.period,
  });

  final WrappedEntry artist;
  final int percent;
  final JamPeriod period;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: 0.52,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your top artist',
              style: jamText(22, JamColors.cream, strong: true),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 150,
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  artist.name,
                  maxLines: 1,
                  style: jamDisplay(140, JamColors.cream),
                ),
              ),
            ),
            const SizedBox(height: 20),
            JamReveal(
              builder: (context, t) => ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: LinearProgressIndicator(
                  value: percent / 100 * t,
                  minHeight: 16,
                  color: JamColors.gold,
                  backgroundColor: JamColors.cream.withValues(alpha: 0.22),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              percent == 0
                  ? 'Less than 1% of your listening ${period.phrase}'
                  : '$percent% of your listening ${period.phrase}',
              style: jamText(22, JamColors.cream),
            ),
            const SizedBox(height: 36),
            _PlaysAndMinutes(entry: artist),
          ],
        ),
      ),
    );
  }
}

class _LineupSlide extends StatelessWidget {
  const _LineupSlide({required this.artists, required this.photoOf});

  static const _sizes = [250.0, 205.0, 178.0, 156.0, 138.0];

  final List<WrappedEntry> artists;
  final String Function(WrappedEntry artist) photoOf;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Your festival line-up', style: jamDisplay(52, JamColors.cream)),
        const Spacer(),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (i, artist) in artists.indexed)
              SizedBox(
                width: _sizes[i],
                child: JamReveal(
                  duration: Duration(milliseconds: 700 + i * 150),
                  builder: (context, t) => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Transform.scale(
                        scale: 0.7 + 0.3 * t,
                        alignment: Alignment.bottomLeft,
                        child: ClipOval(
                          child: SizedBox.square(
                            dimension: _sizes[i],
                            child: JamArt(url: photoOf(artist), large: true),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 100,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              artist.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: jamDisplay(
                                i == 0 ? 30 : 23,
                                JamColors.cream,
                              ).copyWith(height: 1.15),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              jamCount(artist.plays, 'play'),
                              style: jamText(
                                18,
                                JamColors.cream.withValues(alpha: 0.85),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const Spacer(),
      ],
    );
  }
}

class _HabitsSlide extends StatelessWidget {
  const _HabitsSlide({required this.stats});

  final WrappedStats stats;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: JamClock(
                msByHour: stats.msByHour,
                color: JamColors.gold,
                textColor: JamColors.cream,
              ),
            ),
          ),
        ),
        const SizedBox(width: 56),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Spacer(),
              Text(
                '${stats.busiestDay} is your day',
                maxLines: 1,
                style: jamDisplay(44, JamColors.cream),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 260,
                child: JamColumns(
                  bars: [
                    for (final (i, ms) in stats.msByWeekday.indexed)
                      JamBar(
                        label: WrappedStats.dayNames[i].substring(0, 3),
                        name: WrappedStats.dayNames[i],
                        ms: ms,
                      ),
                  ],
                  color: JamColors.gold,
                  textColor: JamColors.cream,
                  surface: JamColors.plum,
                ),
              ),
              const SizedBox(height: 36),
              Row(
                children: [
                  _Figure(
                    value: jamCount(stats.longestStreakDays, 'day'),
                    label: 'longest streak',
                    color: JamColors.cream,
                  ),
                  if (stats.uniqueArtists > 0) ...[
                    const SizedBox(width: 44),
                    _Figure(
                      value: jamNumber(stats.uniqueArtists),
                      label: stats.uniqueArtists == 1 ? 'artist' : 'artists',
                      color: JamColors.cream,
                    ),
                  ],
                ],
              ),
              const Spacer(),
            ],
          ),
        ),
      ],
    );
  }
}

class _SummarySlide extends StatelessWidget {
  const _SummarySlide({
    required this.stats,
    required this.period,
    required this.saving,
    required this.onSave,
    required this.onRestart,
  });

  final WrappedStats stats;
  final JamPeriod period;
  final bool saving;
  final VoidCallback onSave;
  final VoidCallback onRestart;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          flex: 5,
          child: Center(
            child: FittedBox(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x59000000),
                      blurRadius: 28,
                      offset: Offset(0, 12),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: JamstatsShareCard(
                    stats: stats,
                    periodLabel: period.label,
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          flex: 6,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'All of it on one card',
                style: jamDisplay(64, JamColors.ink),
              ),
              const SizedBox(height: 16),
              Text(
                'Sized for a story, and saved to your Downloads folder.',
                style: jamText(23, JamColors.ink),
              ),
              const SizedBox(height: 32),
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: saving ? null : onSave,
                    style: FilledButton.styleFrom(
                      backgroundColor: JamColors.ink,
                      foregroundColor: JamColors.cream,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 22,
                      ),
                    ),
                    icon: const Icon(Icons.download_rounded, size: 24),
                    label: Text(
                      saving ? 'Saving' : 'Save image',
                      style: const TextStyle(fontSize: 19),
                    ),
                  ),
                  const SizedBox(width: 12),
                  TextButton(
                    onPressed: onRestart,
                    style: TextButton.styleFrom(
                      foregroundColor: JamColors.ink,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 22,
                      ),
                    ),
                    child: const Text(
                      'Watch again',
                      style: TextStyle(fontSize: 19),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
