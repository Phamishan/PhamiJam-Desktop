import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phamijam/components/playback_interface.dart';
import 'package:phamijam/components/playback_model.dart';
import 'package:phamijam/widgets/volume_hover.dart';

void main() {
  late double volume;

  // The default test font is far wider than the app's.
  setUpAll(() async {
    final font = Directory('assets')
        .listSync(recursive: true)
        .whereType<File>()
        .firstWhere(
          (f) => f.path.contains('Lexend') && f.path.endsWith('.ttf'),
        );
    final bytes = ByteData.sublistView(font.readAsBytesSync());
    await (FontLoader('Lexend')..addFont(Future.value(bytes))).load();
  });

  Future<void> pumpPlayer(
    WidgetTester tester,
    double width, {
    bool allButtons = false,
    bool sleepTimer = false,
    bool sharePlaylist = false,
    String? remote,
  }) async {
    volume = 40;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 620);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Lexend'),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: StatefulBuilder(
              builder: (context, setState) => PlaybackInterface(
                progress: Duration.zero,
                duration: const Duration(minutes: 3),
                isPlaying: false,
                isMuted: false,
                isShuffled: false,
                repeatMode: PlayerRepeatMode.values.first,
                currentSliderValue: volume,
                onSeek: (_) {},
                onPlayPauseToggle: () {},
                onPrevious: () {},
                onForward: () {},
                onVolumeChange: (v) => setState(() => volume = v),
                onCycleRepeat: () {},
                onShuffle: () {},
                onUnshuffle: () {},
                artist: 'Artist',
                songName: 'Song',
                queue: const [],
                onQueuePressed: () {},
                onLyricsPressed: allButtons ? () {} : null,
                onSharePressed: allButtons ? () {} : null,
                onSharePlaylistPressed: sharePlaylist ? () {} : null,
                onSleepTimerPressed: allButtons ? () {} : null,
                hasSleepTimer: sleepTimer,
                sleepTimerEndsAt: sleepTimer
                    ? DateTime.now().add(const Duration(minutes: 45))
                    : null,
                remoteDeviceName: remote,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<TestGesture> addMouse(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    return mouse;
  }

  final button = find.descendant(
    of: find.byType(VolumeHover),
    matching: find.byType(IconButton),
  );
  final slider = find.byType(ThinSlider);
  const wait = Duration(milliseconds: 400);

  testWidgets('hovering opens the slider, leaving closes it', (tester) async {
    await pumpPlayer(tester, 760);
    final mouse = await addMouse(tester);
    expect(slider, findsNothing);

    await mouse.moveTo(tester.getCenter(button));
    await tester.pump();
    expect(slider, findsOneWidget);
    final popup = tester.getRect(slider);
    expect(popup.bottom, lessThan(tester.getRect(button).top));
    expect(popup.center.dx, closeTo(tester.getCenter(button).dx, 0.5));

    // Moving up onto the slider keeps it open.
    await mouse.moveTo(tester.getRect(button).topCenter - const Offset(0, 3));
    await tester.pump(wait);
    await mouse.moveTo(popup.center);
    await tester.pump(wait);
    expect(slider, findsOneWidget);

    await mouse.moveTo(const Offset(10, 10));
    await tester.pump();
    await tester.pump(wait);
    expect(slider, findsNothing);
  });

  testWidgets('dragging up is louder and survives leaving', (tester) async {
    await pumpPlayer(tester, 760);
    final mouse = await addMouse(tester);
    await mouse.moveTo(tester.getCenter(button));
    await tester.pump();
    final popup = tester.getRect(slider);

    await mouse.moveTo(popup.center);
    await mouse.down(popup.center);
    await tester.pump();
    await mouse.moveTo(popup.center - const Offset(0, 30));
    await tester.pump();
    expect(volume, greaterThan(60));

    await mouse.moveTo(Offset(popup.center.dx - 200, popup.top - 60));
    await tester.pump();
    await tester.pump(wait);
    expect(slider, findsOneWidget);
    expect(volume, 100);

    await mouse.up();
    await tester.pump();
    await tester.pump(wait);
    expect(slider, findsNothing);
  });

  testWidgets('clicking the button still mutes and restores', (tester) async {
    await pumpPlayer(tester, 760);
    final mouse = await addMouse(tester);
    final center = tester.getCenter(button);
    await mouse.moveTo(center);
    await tester.pump();
    await mouse.down(center);
    await mouse.up();
    await tester.pump();
    expect(volume, 0);
    expect(slider, findsOneWidget);
    await mouse.down(center);
    await mouse.up();
    await tester.pump();
    expect(volume, 40);
    await mouse.moveTo(const Offset(10, 10));
    await tester.pump();
    await tester.pump(wait);
  });

  testWidgets('a wide window keeps its slider and opens no pop-up', (
    tester,
  ) async {
    await pumpPlayer(tester, 1500);
    final mouse = await addMouse(tester);
    expect(slider, findsOneWidget);
    await mouse.moveTo(tester.getCenter(button));
    await tester.pump(wait);
    expect(slider, findsOneWidget);
  });

  testWidgets('widening the window closes an open pop-up', (tester) async {
    await pumpPlayer(tester, 760);
    final mouse = await addMouse(tester);
    await mouse.moveTo(tester.getCenter(button));
    await tester.pump();
    tester.view.physicalSize = const Size(1500, 620);
    await tester.pump();
    await tester.pump(wait);
    expect(slider, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the volume button stays inside the player at every width', (
    tester,
  ) async {
    final problems = <String>[];
    for (var width = 600.0; width <= 1500; width += 20) {
      for (var i = 0; i < 8; i++) {
        final sleepTimer = i & 1 != 0;
        final sharePlaylist = i & 2 != 0;
        final remote = i & 4 != 0 ? 'Living room laptop' : null;
        await pumpPlayer(
          tester,
          width,
          allButtons: true,
          sleepTimer: sleepTimer,
          sharePlaylist: sharePlaylist,
          remote: remote,
        );
        final error = tester.takeException();
        final right = tester.getRect(button).right;
        if (error != null || right > width - 19) {
          problems.add(
            '$width timer:$sleepTimer playlist:$sharePlaylist '
            'remote:${remote != null} right:$right '
            '${'$error'.split('\n').first}',
          );
        }
      }
    }
    expect(problems, isEmpty);
    // Lets short timers from the last layout run out.
    await tester.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  final field = find.byType(TextField);

  testWidgets('a volume can be typed in the pop-up', (tester) async {
    await pumpPlayer(tester, 760);
    final mouse = await addMouse(tester);
    await mouse.moveTo(tester.getCenter(button));
    await tester.pump();
    expect(field, findsOneWidget);
    expect(tester.getRect(field).bottom, lessThan(tester.getRect(slider).top));

    final target = tester.getCenter(field);
    await mouse.moveTo(target);
    await mouse.down(target);
    await mouse.up();
    await tester.pump();

    // Typing keeps it open, wherever the pointer goes.
    await mouse.moveTo(const Offset(10, 10));
    await tester.pump();
    await tester.pump(wait);
    expect(field, findsOneWidget);

    tester.testTextInput.enterText('73');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(volume, 73);
    await tester.pump(wait);
    expect(slider, findsNothing);
  });

  testWidgets('a typed volume is limited to 100', (tester) async {
    await pumpPlayer(tester, 760);
    final mouse = await addMouse(tester);
    await mouse.moveTo(tester.getCenter(button));
    await tester.pump();
    await tester.enterText(field, '250');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(wait);
    expect(volume, 100);
    expect(find.text('100'), findsOneWidget);
  });

  testWidgets('the field follows the slider', (tester) async {
    await pumpPlayer(tester, 760);
    final mouse = await addMouse(tester);
    await mouse.moveTo(tester.getCenter(button));
    await tester.pump();
    await mouse.moveTo(tester.getCenter(slider));
    await mouse.down(tester.getCenter(slider));
    await tester.pump();
    await mouse.moveTo(tester.getCenter(slider) - const Offset(0, 25));
    await tester.pump();
    expect(find.text('${volume.round()}'), findsOneWidget);
    await mouse.up();
    await tester.pump(const Duration(seconds: 1));
  });
}
