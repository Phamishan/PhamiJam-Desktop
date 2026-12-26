import 'dart:async';

import 'package:media_kit/media_kit.dart';
import 'package:phamijam/services/log_service.dart';

class AppPlayerState {
  const AppPlayerState({required this.playing});

  final bool playing;
}

class AppAudioPlayer {
  AppAudioPlayer() {
    _player.stream.error.listen(
      (message) => Log.w('audio', 'player error: ${_redactUrls(message)}'),
    );
    _player.stream.log.listen((entry) {
      final text = entry.text.trim();
      if (text.isEmpty) return;
      Log.w('mpv', '${entry.prefix}: ${_redactUrls(text)}');
    });
  }

  static String _redactUrls(String message) => message.replaceAllMapped(
    RegExp(r'(https?://[^\s?]+)\?\S*'),
    (match) => '${match[1]}?<redacted>',
  );

  final _player = Player(
    configuration: const PlayerConfiguration(logLevel: MPVLogLevel.warn),
  );

  Player get mediaKitPlayer => _player;

  Duration get position => _player.state.position;

  Stream<Duration> createPositionStream({
    Duration? minPeriod,
    Duration? maxPeriod,
  }) {
    final period = maxPeriod ?? minPeriod ?? const Duration(milliseconds: 80);
    return Stream<Duration>.periodic(
      period,
      (_) => _player.state.position,
    ).asBroadcastStream();
  }

  Stream<AppPlayerState> get playerStateStream => _player.stream.playing
      .map((playing) => AppPlayerState(playing: playing))
      .asBroadcastStream();

  Stream<Duration?> get durationStream => _player.stream.duration
      .map((duration) => duration == Duration.zero ? null : duration)
      .asBroadcastStream();

  Stream<bool> get completedStream =>
      _player.stream.completed.asBroadcastStream();

  Future<void> setUrl(
    String url, {
    Map<String, String>? headers,
    Duration? start,
    String? externalAudioUrl,
  }) async {
    await _setExternalAudio(externalAudioUrl);
    await _player.open(
      Media(url, httpHeaders: headers, start: start),
      play: false,
    );
  }

  Future<void> setFilePath(String path, {Duration? start}) async {
    await _setExternalAudio(null);
    await _player.open(Media(path, start: start), play: false);
  }

  Future<void> _setExternalAudio(String? url) async {
    final platform = _player.platform;
    if (platform is! NativePlayer) {
      if (url != null) {
        throw UnsupportedError('external audio needs the native player');
      }
      return;
    }
    if (url != null && url.contains(';')) {
      throw ArgumentError.value(url, 'url', 'contains a list separator');
    }
    await platform.setProperty('audio-files', url ?? '');
  }

  Duration get currentDuration => _player.state.duration;

  Future<void> waitUntilLoaded(
    Duration previousDuration, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < timeout) {
      final d = _player.state.duration;
      if (d > Duration.zero && d != previousDuration) return;
      if (d > Duration.zero && watch.elapsedMilliseconds > 1500) return;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  Future<void> stop() => _player.stop();

  Future<void> play() => _player.play();

  Future<void> pause() => _player.pause();

  Future<void> seek(Duration position) => _player.seek(position);

  Future<void> setVolume(double volume) {
    final scaled = (volume * 100).clamp(0, 100).toDouble();
    return _player.setVolume(scaled);
  }

  Future<void> dispose() => _player.dispose();
}

final AppAudioPlayer player = AppAudioPlayer();
