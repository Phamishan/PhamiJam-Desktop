import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:phamijam/services/log_service.dart';

class MediaControlsState {
  const MediaControlsState({
    required this.title,
    required this.artist,
    required this.album,
    required this.artwork,
    required this.playing,
    required this.canPrevious,
    required this.canNext,
    required this.position,
    required this.duration,
  });

  final String title;
  final String artist;
  final String album;
  final String artwork;
  final bool playing;
  final bool canPrevious;
  final bool canNext;
  final Duration position;
  final Duration duration;

  String get _signature => [
    title,
    artist,
    album,
    artwork,
    playing,
    canPrevious,
    canNext,
    duration.inSeconds,
  ].join('\u001f');
}

class WindowsMediaControls {
  WindowsMediaControls({
    required this.onPlay,
    required this.onPause,
    required this.onNext,
    required this.onPrevious,
    required this.onSeek,
  });

  static const _channel = MethodChannel('phamijam/media_controls');
  static const _positionTolerance = Duration(seconds: 2);

  final FutureOr<void> Function() onPlay;
  final FutureOr<void> Function() onPause;
  final FutureOr<void> Function() onNext;
  final FutureOr<void> Function() onPrevious;
  final FutureOr<void> Function(Duration position) onSeek;

  bool _started = false;
  bool _unsupported = false;
  String? _sentSignature;
  Duration _sentPosition = Duration.zero;
  DateTime _sentAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _sentPlaying = false;
  bool _sending = false;
  MediaControlsState? _pending;

  void start() {
    if (_started || !Platform.isWindows) return;
    _started = true;
    _channel.setMethodCallHandler(_handleCall);
  }

  void dispose() {
    if (!_started) return;
    _channel.setMethodCallHandler(null);
    unawaited(_invoke(null));
  }

  void update(MediaControlsState? state) {
    if (!_started || _unsupported) return;
    if (state == null) {
      if (_sentSignature == null) return;
      _sentSignature = null;
      _pending = null;
      unawaited(_invoke(null));
      return;
    }
    if (state._signature == _sentSignature && !_positionJumped(state)) return;
    _pending = state;
    if (!_sending) unawaited(_flush());
  }

  bool _positionJumped(MediaControlsState state) {
    final elapsed = _sentPlaying
        ? DateTime.now().difference(_sentAt)
        : Duration.zero;
    final expected = _sentPosition + elapsed;
    return (state.position - expected).abs() > _positionTolerance;
  }

  Future<void> _flush() async {
    _sending = true;
    try {
      while (_pending != null) {
        final state = _pending!;
        _pending = null;
        _sentSignature = state._signature;
        _sentPosition = state.position;
        _sentAt = DateTime.now();
        _sentPlaying = state.playing;
        await _invoke({
          'title': state.title,
          'artist': state.artist,
          'album': state.album,
          'artwork': state.artwork,
          'playing': state.playing,
          'canPrevious': state.canPrevious,
          'canNext': state.canNext,
          'positionMs': state.position.inMilliseconds,
          'durationMs': state.duration.inMilliseconds,
        });
      }
    } finally {
      _sending = false;
    }
  }

  Future<void> _invoke(Map<String, Object?>? arguments) async {
    try {
      final supported = await _channel.invokeMethod<bool>('update', arguments);
      if (supported == false) {
        _unsupported = true;
        Log.i('media_controls', 'Windows media controls unavailable');
      }
    } on MissingPluginException {
      _unsupported = true;
    } catch (error) {
      Log.w('media_controls', 'update failed', error);
    }
  }

  Future<void> _handleCall(MethodCall call) async {
    if (call.method != 'button') return;
    final args = (call.arguments as Map?) ?? const {};
    final action = args['action'] as String?;
    Log.i('media_controls', 'button: $action');
    try {
      switch (action) {
        case 'play':
          await onPlay();
        case 'pause':
        case 'stop':
          await onPause();
        case 'next':
          await onNext();
        case 'previous':
          await onPrevious();
        case 'seek':
          final ms = (args['positionMs'] as num?)?.toInt();
          if (ms != null) await onSeek(Duration(milliseconds: ms));
      }
    } catch (error, stackTrace) {
      Log.e('media_controls', 'button "$action" failed', error, stackTrace);
    }
  }

  static Future<String?> coverFileFor(Uint8List bytes) async {
    try {
      const prefix = 'phamijam_media_cover_';
      final dir = await getTemporaryDirectory();
      final name =
          '$prefix${bytes.length}_${Object.hashAll(bytes.take(256))}.img';
      final file = File('${dir.path}${Platform.pathSeparator}$name');
      if (!await file.exists()) {
        await file.writeAsBytes(bytes, flush: true);
        await for (final entry in dir.list()) {
          final entryName = entry.uri.pathSegments.last;
          if (entry is File &&
              entryName.startsWith(prefix) &&
              entryName != name) {
            unawaited(entry.delete().then((_) {}, onError: (_) {}));
          }
        }
      }
      return file.path;
    } catch (error) {
      Log.w('media_controls', 'could not save cover for Windows', error);
      return null;
    }
  }
}
