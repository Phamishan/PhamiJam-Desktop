import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/audio_duration_probe.dart';
import 'package:phamijam/services/drive_duration_cache_service.dart';
import 'package:phamijam/services/drive_folder_service.dart';
import 'package:phamijam/services/drive_song_names.dart';
import 'package:phamijam/services/google_drive_auth_service.dart';

const String _driveApiBase = 'https://www.googleapis.com/drive/v3';
const String driveTrackIdPrefix = 'drive:';
const String phamiJamFolderName = 'PhamiJam';

class GoogleDriveService {
  GoogleDriveService._();

  static String get _apiKey => dotenv.env['DRIVE_API_KEY'] ?? '';

  static Future<Map<String, String>> _authHeaders() async {
    final requiresAuth = await DriveFolderService.getRequiresAuth();
    if (!requiresAuth) return const {};
    final token = await GoogleDriveAuthService.ensureAccessToken();
    if (token == null || token.isEmpty) {
      Log.w(
        'drive',
        'folder needs sign-in but no Drive access token available',
      );
      return const {};
    }
    return {'Authorization': 'Bearer $token'};
  }

  static Future<List<Map<String, dynamic>>?> listAudioFiles() async {
    final folderId = await DriveFolderService.getFolderId();
    if (folderId == null) return null;

    final headers = await _authHeaders();
    final uri = Uri.parse('$_driveApiBase/files').replace(
      queryParameters: {
        'q':
            "'$folderId' in parents and trashed = false and mimeType contains 'audio/'",
        'fields': 'files(id,name,createdTime)',
        'pageSize': '200',
        'key': _apiKey,
      },
    );

    final response = await http.get(uri, headers: headers);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      Log.e(
        'drive',
        'listing folder failed (${response.statusCode}, '
            'auth ${headers.isEmpty ? 'none' : 'token'})',
        response.body.length > 300
            ? response.body.substring(0, 300)
            : response.body,
      );
      throw Exception(
        'Failed to list Google Drive folder (${response.statusCode}).',
      );
    }

    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    final files = (payload['files'] as List? ?? const [])
        .whereType<Map<String, dynamic>>();
    Log.i('drive', 'folder listing returned ${files.length} audio files');

    final names = DriveSongNames.instance;
    await names.load();
    names.rememberFiles({
      for (final file in files)
        if (file case {'id': final String id, 'name': final String name})
          id: _stripExtension(name),
    });

    return Future.wait(files.map(_songFromFile));
  }

  static Future<String> findOrCreatePhamiJamFolder(String accessToken) async {
    final headers = {'Authorization': 'Bearer $accessToken'};

    final listUri = Uri.parse('$_driveApiBase/files').replace(
      queryParameters: {
        'q':
            "name = '$phamiJamFolderName' and mimeType = 'application/vnd.google-apps.folder' and trashed = false",
        'fields': 'files(id,name)',
        'pageSize': '1',
      },
    );
    final listResponse = await http.get(listUri, headers: headers);
    if (listResponse.statusCode < 200 || listResponse.statusCode >= 300) {
      Log.e(
        'drive',
        'searching for PhamiJam folder failed (${listResponse.statusCode})',
      );
      throw Exception(
        'Failed to search Google Drive (${listResponse.statusCode}).',
      );
    }

    final listPayload = jsonDecode(listResponse.body) as Map<String, dynamic>;
    final existing = (listPayload['files'] as List? ?? const [])
        .whereType<Map<String, dynamic>>();
    if (existing.isNotEmpty) {
      final id = existing.first['id'] as String?;
      if (id != null && id.isNotEmpty) {
        Log.i('drive', 'found existing PhamiJam folder');
        return id;
      }
    }
    Log.i('drive', 'no PhamiJam folder found, creating one');

    final createResponse = await http.post(
      Uri.parse('$_driveApiBase/files'),
      headers: {...headers, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'name': phamiJamFolderName,
        'mimeType': 'application/vnd.google-apps.folder',
      }),
    );
    if (createResponse.statusCode < 200 || createResponse.statusCode >= 300) {
      Log.e(
        'drive',
        'creating PhamiJam folder failed (${createResponse.statusCode})',
      );
      throw Exception(
        'Failed to create the PhamiJam Drive folder '
        '(${createResponse.statusCode}).',
      );
    }

    final created = jsonDecode(createResponse.body) as Map<String, dynamic>;
    final id = created['id'] as String?;
    if (id == null || id.isEmpty) {
      throw Exception('Drive did not return a folder id.');
    }
    return id;
  }

  static Future<Map<String, dynamic>> _songFromFile(
    Map<String, dynamic> file,
  ) async {
    final id = file['id'] as String? ?? '';
    final name = file['name'] as String? ?? 'Unknown song';
    final parsed = DriveSongNames.instance.nameOf(
      id,
      fallbackName: _stripExtension(name),
    );
    final cachedDuration = await DriveDurationCacheService.getDuration(id);

    return <String, dynamic>{
      'title': parsed.title,
      'artist': parsed.artist,
      'artistId': '',
      'videoId': '$driveTrackIdPrefix$id',
      'thumbnailUrl': '',
      'durationSeconds': cachedDuration?.inSeconds ?? 0,
      'addedAt': file['createdTime'] as String?,
    };
  }

  static String _stripExtension(String fileName) {
    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex <= 0) return fileName;
    return fileName.substring(0, dotIndex);
  }

  static Future<bool> canAccessFolder(String folderId) async {
    final uri = Uri.parse(
      '$_driveApiBase/files/$folderId',
    ).replace(queryParameters: {'fields': 'id,mimeType', 'key': _apiKey});
    try {
      final response = await http.get(uri);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        Log.w('drive', 'cannot access folder (HTTP ${response.statusCode})');
        return false;
      }
      final payload = jsonDecode(response.body) as Map<String, dynamic>;
      final isFolder =
          payload['mimeType'] == 'application/vnd.google-apps.folder';
      if (!isFolder) Log.w('drive', 'link is not a folder');
      return isFolder;
    } catch (error) {
      Log.w('drive', 'checking folder access failed', error);
      return false;
    }
  }

  static Future<Map<String, String>> streamHeaders(String fileId) =>
      _authHeaders();

  static Uri streamUri(String fileId) => Uri.parse(
    '$_driveApiBase/files/$fileId',
  ).replace(queryParameters: {'alt': 'media', 'key': _apiKey});

  static final Set<String> _probeTried = {};
  static bool _probeRefused = false;

  static Future<void> fillMissingDetails(
    List<String> fileIds,
    void Function(String fileId, Duration duration) onDuration,
  ) async {
    if (_probeRefused) return;
    if (!await DriveFolderService.getRequiresAuth()) return;
    final names = DriveSongNames.instance;
    await names.load();
    var failuresInARow = 0;
    for (final fileId in List.of(fileIds)) {
      if (_probeRefused) return;
      final knownDuration = await DriveDurationCacheService.getDuration(fileId);
      if (knownDuration != null && names.hasReadTags(fileId)) continue;
      if (!_probeTried.add(fileId)) continue;
      try {
        final details = await AudioDurationProbe.probe(
          streamUri(fileId),
          headers: await streamHeaders(fileId),
        );
        if (details == null) {
          failuresInARow++;
        } else {
          failuresInARow = 0;
          names.setTags(fileId, details.tags);
          final duration = details.duration;
          if (knownDuration == null && duration != null) {
            await DriveDurationCacheService.setDuration(fileId, duration);
            onDuration(fileId, duration);
          }
        }
      } on ProbeRefusedException catch (error) {
        _probeRefused = true;
        Log.w('drive', 'Drive refused a song lookup, stopping', error);
        return;
      } catch (error) {
        failuresInARow++;
        Log.w('drive', 'could not read the details of a Drive song', error);
      }
      if (failuresInARow >= 3) {
        Log.w('drive', 'stopping song lookups after repeated failures');
        return;
      }
      await Future<void>.delayed(
        Duration(milliseconds: knownDuration == null ? 400 : 1000),
      );
    }
  }
}
