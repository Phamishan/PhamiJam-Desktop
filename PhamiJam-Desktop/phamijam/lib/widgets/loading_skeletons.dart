import 'package:flutter/material.dart';
import 'package:skeletonizer/skeletonizer.dart';

const List<String> _fakeTitles = [
  'A song title here',
  'Another longer song title',
  'Short title',
  'Some song by someone',
  'A fairly long song name here',
  'Medium song title',
];

const List<String> _fakeArtists = [
  'Artist name',
  'Another artist',
  'Band name here',
  'Someone',
];

class TrackListSkeleton extends StatelessWidget {
  const TrackListSkeleton({
    super.key,
    this.count = 8,
    this.scrollable = false,
    this.padding = EdgeInsets.zero,
  });

  final int count;
  final bool scrollable;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final rows = [for (var i = 0; i < count; i++) _TrackRowShape(index: i)];
    return Skeletonizer(
      child: scrollable
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: padding,
              children: rows,
            )
          : Padding(
              padding: padding,
              child: Column(mainAxisSize: MainAxisSize.min, children: rows),
            ),
    );
  }
}

class _TrackRowShape extends StatelessWidget {
  const _TrackRowShape({required this.index});
  final int index;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(
        children: [
          const SizedBox(width: 26),
          const Bone.square(
            size: 40,
            borderRadius: BorderRadius.all(Radius.circular(4)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _fakeTitles[index % _fakeTitles.length],
                  maxLines: 1,
                  style: textTheme.bodyMedium,
                ),
                Text(
                  _fakeArtists[index % _fakeArtists.length],
                  maxLines: 1,
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Text('0:00', style: textTheme.bodySmall),
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class PlaylistCardsSkeleton extends StatelessWidget {
  const PlaylistCardsSkeleton({
    super.key,
    this.count = 4,
    this.height = 240,
    this.crossAxisCount,
  });

  final int count;
  final double height;
  final int? crossAxisCount;

  @override
  Widget build(BuildContext context) {
    final cards = [
      for (var i = 0; i < count; i++) _PlaylistCardShape(index: i),
    ];
    final columns = crossAxisCount;
    return Skeletonizer(
      child: columns == null
          ? SizedBox(
              height: height,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: count,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, i) =>
                    SizedBox(width: height * 0.75, child: cards[i]),
              ),
            )
          : GridView.count(
              crossAxisCount: columns,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: 0.82,
              physics: const AlwaysScrollableScrollPhysics(),
              children: cards,
            ),
    );
  }
}

class _PlaylistCardShape extends StatelessWidget {
  const _PlaylistCardShape({required this.index});
  final int index;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Expanded(
            child: Bone(
              width: double.infinity,
              borderRadius: BorderRadius.all(Radius.circular(8)),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _fakeTitles[(index + 2) % _fakeTitles.length],
            maxLines: 1,
            style: textTheme.titleSmall,
          ),
          Text('00 songs', maxLines: 1, style: textTheme.bodySmall),
        ],
      ),
    );
  }
}
