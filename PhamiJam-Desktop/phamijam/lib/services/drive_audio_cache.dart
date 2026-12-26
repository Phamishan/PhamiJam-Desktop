import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:phamijam/services/google_drive_service.dart';
import 'package:phamijam/services/log_service.dart';

class DriveDownloadException implements Exception {
  final String message;
  DriveDownloadException(this.message);

  @override
  String toString() => message;
}

class DriveAudioCache {
  DriveAudioCache._();

  static const int _maxFiles = 12;
  static const String _dirName = 'drive_audio';
  static final Map<String, Future<File>> _inFlight = {};
  static Directory? _dir;

  static Future<Directory> _directory() async {
    final existing = _dir;
    if (existing != null) return existing;
    final base = await getTemporaryDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}$_dirName');
    await dir.create(recursive: true);
    return _dir = dir;
  }

  static Future<File?> cachedFile(String fileId) async {
    final dir = await _directory();
    await for (final entry in dir.list()) {
      if (entry is! File) continue;
      final name = entry.uri.pathSegments.last;
      if (name.startsWith('$fileId.') && !name.endsWith('.part')) {
        unawaited(_touch(entry));
        return entry;
      }
    }
    return null;
  }

  static Future<File>? pending(String fileId) => _inFlight[fileId];

  static Future<File> fetch(String fileId) {
    final running = _inFlight[fileId];
    if (running != null) return running;
    final future = _fetch(fileId).whenComplete(() => _inFlight.remove(fileId));
    _inFlight[fileId] = future;
    return future;
  }

  static Future<File> _fetch(String fileId) async {
    final cached = await cachedFile(fileId);
    if (cached != null) return cached;

    final dir = await _directory();
    final headers = await GoogleDriveService.streamHeaders(fileId);
    final request = http.Request('GET', GoogleDriveService.streamUri(fileId))
      ..headers.addAll(headers);
    final client = http.Client();
    final part = File('${dir.path}${Platform.pathSeparator}$fileId.part');
    final stopwatch = Stopwatch()..start();
    try {
      final response = await client.send(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.stream.drain<void>();
        throw DriveDownloadException(
          'Google Drive refused the download (${response.statusCode}).',
        );
      }

      final sink = part.openWrite();
      final head = <int>[];
      try {
        await for (final chunk in response.stream) {
          if (head.length < 16) head.addAll(chunk.take(16 - head.length));
          sink.add(chunk);
        }
      } finally {
        await sink.close();
      }

      final extension = extensionFor(head, response.headers['content-type']);
      final done = await part.rename(
        '${dir.path}${Platform.pathSeparator}$fileId.$extension',
      );
      Log.i(
        'drive',
        'cached Drive file $fileId (${(await done.length()) ~/ 1024} KB) '
            'in ${stopwatch.elapsedMilliseconds} ms',
      );
      unawaited(_prune());
      return done;
    } catch (_) {
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
      rethrow;
    } finally {
      client.close();
    }
  }

  @visibleForTesting
  static String extensionFor(List<int> head, String? contentType) {
    bool startsWith(String magic, [int offset = 0]) {
      if (head.length < offset + magic.length) return false;
      for (var i = 0; i < magic.length; i++) {
        if (head[offset + i] != magic.codeUnitAt(i)) return false;
      }
      return true;
    }

    if (startsWith('ID3')) return 'mp3';
    if (startsWith('ftyp', 4)) return 'm4a';
    if (startsWith('RIFF')) return 'wav';
    if (startsWith('fLaC')) return 'flac';
    if (startsWith('OggS')) return 'ogg';
    if (head.length >= 2 && head[0] == 0xFF && (head[1] & 0xF6) == 0xF0) {
      return 'aac';
    }
    if (head.length >= 2 && head[0] == 0xFF && (head[1] & 0xE0) == 0xE0) {
      return 'mp3';
    }

    final type = (contentType ?? '').toLowerCase();
    if (type.contains('mp4') || type.contains('m4a')) return 'm4a';
    if (type.contains('wav')) return 'wav';
    if (type.contains('flac')) return 'flac';
    if (type.contains('aac')) return 'aac';
    if (type.contains('ogg')) return 'ogg';
    return 'mp3';
  }

  static Future<void> _touch(File file) async {
    try {
      await file.setLastModified(DateTime.now());
    } catch (_) {}
  }

  static Future<void> _prune() async {
    try {
      final dir = await _directory();
      final files = <File, DateTime>{};
      await for (final entry in dir.list()) {
        if (entry is File && !entry.path.endsWith('.part')) {
          files[entry] = await entry.lastModified();
        }
      }
      if (files.length <= _maxFiles) return;
      final oldestFirst = files.keys.toList()
        ..sort((a, b) => files[a]!.compareTo(files[b]!));
      for (final file in oldestFirst.take(files.length - _maxFiles)) {
        await file.delete();
      }
    } catch (error) {
      Log.w('drive', 'pruning cached Drive files failed', error);
    }
  }

  static Future<void> clear() async {
    try {
      final dir = await _directory();
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (error) {
      Log.w('drive', 'clearing cached Drive files failed', error);
    } finally {
      _dir = null;
    }
  }
}
