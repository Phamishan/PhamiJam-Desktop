import 'package:flutter_test/flutter_test.dart';
import 'package:phamijam/models/play_event.dart';
import 'package:phamijam/services/discover_service.dart';

void main() {
  Map<String, dynamic> runs(String text) => {
    'runs': [
      {'text': text},
    ],
  };
  Map<String, dynamic> card(String title, String browseId) => {
    'musicTwoRowItemRenderer': {
      'title': runs(title),
      'navigationEndpoint': {
        'browseEndpoint': {'browseId': browseId},
      },
    },
  };
  Map<String, dynamic> country(String key, String name) => {
    'musicMultiSelectMenuItemRenderer': {
      'title': runs(name),
      'formItemEntityKey': key,
    },
  };
  Map<String, dynamic> choice(String key, String code, bool selected) => {
    'musicFormBooleanChoice': {
      'id': key,
      'opaqueToken': code,
      'selected': selected,
    },
  };

  test('reads charts, countries and the selected country', () {
    final page = DiscoverService.parseCharts({
      'contents': [
        country('k1', 'Global'),
        country('k2', 'Denmark'),
        card('Trending 20 Denmark', 'VLABC'),
        card('Daily Top Music Videos - Denmark', 'VLDEF'),
        card('An artist', 'UC123'),
      ],
      'frameworkUpdates': [choice('k1', 'ZZ', false), choice('k2', 'DK', true)],
    });
    expect(page.selectedCountry, 'DK');
    expect(page.countries, [
      (code: 'ZZ', name: 'Global'),
      (code: 'DK', name: 'Denmark'),
    ]);
    expect(page.charts, [
      (title: 'Trending 20', playlistId: 'ABC'),
      (title: 'Daily Top Music Videos', playlistId: 'DEF'),
    ]);
  });

  test('an unknown page gives no charts instead of crashing', () {
    final page = DiscoverService.parseCharts({'contents': <dynamic>[]});
    expect(page.charts, isEmpty);
    expect(page.countries, isEmpty);
  });

  test('mixes start from the top song of each top artist', () {
    final now = DateTime(2026, 12, 25);
    PlayEvent play(String id, String artist, {int daysAgo = 1}) => PlayEvent(
      videoId: id,
      title: id,
      artist: artist,
      thumbnailUrl: '',
      startedAt: now.subtract(Duration(days: daysAgo)),
      listenedMs: 1000,
    );
    final seeds = DiscoverService.pickMixSeeds([
      play('b1', 'Second'),
      play('a1', 'First'),
      play('a2', 'First - Topic'),
      play('a2', 'First'),
      for (var i = 0; i < 9; i++) play('old', 'Old', daysAgo: 90),
      for (var i = 0; i < 9; i++) play('drive:x', 'Drive'),
      play('b1', 'Second'),
    ], since: now.subtract(const Duration(days: 60)));
    expect(seeds.map((s) => s.videoId), ['a2', 'b1']);
  });
}
