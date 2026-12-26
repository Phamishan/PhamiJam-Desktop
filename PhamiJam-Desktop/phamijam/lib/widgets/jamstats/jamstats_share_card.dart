import 'package:flutter/material.dart';
import 'package:phamijam/services/wrapped_stats.dart';
import 'package:phamijam/widgets/jamstats/jamstats_style.dart';

class JamstatsShareCard extends StatelessWidget {
  const JamstatsShareCard({
    super.key,
    required this.stats,
    required this.periodLabel,
  });

  static const double width = 360;
  static const double height = 640;

  final WrappedStats stats;
  final String periodLabel;

  @override
  Widget build(BuildContext context) {
    final covers = [for (final track in stats.topTracks) track.thumbnailUrl];
    return SizedBox(
      width: width,
      height: height,
      child: ColoredBox(
        color: JamColors.ink,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: 216, child: _covers(covers)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Jamstats, ${_inSentence(periodLabel)}',
                      style: jamText(15, JamColors.cream, strong: true),
                    ),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: 84,
                      width: double.infinity,
                      child: FittedBox(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          jamNumber(stats.totalMinutes),
                          style: jamDisplay(84, JamColors.gold),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      stats.totalMinutes == 1
                          ? 'minute listened'
                          : 'minutes listened',
                      style: jamText(15, JamColors.cream),
                    ),
                    const Spacer(),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _list('Top songs', stats.topTracks),
                        if (stats.topArtists.isNotEmpty) ...[
                          const SizedBox(width: 20),
                          _list('Top artists', stats.topArtists),
                        ],
                      ],
                    ),
                    const Spacer(),
                    Text(
                      'PhamiJam',
                      style: jamText(14, JamColors.gold, strong: true),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _inSentence(String label) =>
      label.startsWith(RegExp(r'\d')) ? label : label.toLowerCase();

  Widget _covers(List<String> covers) {
    final first = JamArt(url: covers.firstOrNull ?? '', large: true);
    if (covers.length < 5) return first;
    Widget pair(int a) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: JamArt(url: covers[a], large: true)),
          Expanded(child: JamArt(url: covers[a + 1], large: true)),
        ],
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: 216, child: first),
        pair(1),
        pair(3),
      ],
    );
  }

  Widget _list(String title, List<WrappedEntry> entries) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: jamText(13, JamColors.gold, strong: true)),
        const SizedBox(height: 6),
        for (final (i, entry) in entries.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(
              '${i + 1}  ${entry.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: jamText(13.5, JamColors.cream),
            ),
          ),
      ],
    ),
  );
}
