import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phamijam/components/playback_model.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _CountingStore extends InMemorySharedPreferencesStore {
  _CountingStore() : super.empty();

  final volumeSaves = <Object>[];

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (key.endsWith('playback_volume')) volumeSaves.add(value);
    return super.setValue(valueType, key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupFirebaseCoreMocks();

  test('dragging the volume is heard at once but saved once', () async {
    await Firebase.initializeApp();
    final store = _CountingStore();
    SharedPreferencesStorePlatform.instance = store;
    final heard = <double>[];
    final playback = PlaybackModel()
      ..bindYouTubeCallbacks(
        loadVideoById:
            (id, {target, startAt, autoPlay = true, silent = false}) async {},
        prefetchVideoById: (_) async {},
        play: () async {},
        pause: () async {},
        seek: (_) async {},
        setVolume: (value) async => heard.add(value),
      );
    await playback.playYouTubeVideoById('x');
    await Future<void>.delayed(const Duration(milliseconds: 600));
    heard.clear();
    store.volumeSaves.clear();

    for (var step = 1; step <= 40; step++) {
      await playback.applyVolume(step.toDouble());
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(heard, hasLength(40));
    expect(store.volumeSaves, isEmpty);

    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(store.volumeSaves, [40.0]);
    expect(playback.currentSliderValue, 40);
  });
}
