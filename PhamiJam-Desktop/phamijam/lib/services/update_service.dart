import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:phamijam/models/app_update_info.dart';
import 'package:phamijam/services/log_service.dart';

class UpdateService {
  UpdateService._();

  static const String _repo = 'Phamishan/PhamiJam-Desktop';
  static const String _installerAssetName = 'phamijam_setup.exe';

  static Future<AppUpdateInfo?> checkForUpdate() async {
    Log.i('update', 'checking for updates');
    final response = await http.get(
      Uri.parse('https://api.github.com/repos/$_repo/releases/latest'),
      headers: const {'Accept': 'application/vnd.github+json'},
    );
    if (response.statusCode != 200) {
      Log.e('update', 'update check failed (HTTP ${response.statusCode})');
      throw Exception('Failed to check for updates (${response.statusCode}).');
    }

    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    final tagName = (payload['tag_name'] as String?) ?? '';
    final latestVersion = tagName.startsWith('v')
        ? tagName.substring(1)
        : tagName;
    if (latestVersion.isEmpty) return null;

    Map? installer;
    for (final asset in (payload['assets'] as List? ?? const [])) {
      if (asset is Map && asset['name'] == _installerAssetName) {
        installer = asset;
        break;
      }
    }
    final downloadUrl = installer?['browser_download_url'] as String?;
    if (downloadUrl == null) {
      Log.w('update', 'latest release $latestVersion has no installer asset');
      return null;
    }
    if (!_isOwnReleaseDownload(downloadUrl)) {
      Log.w('update', 'ignoring an installer link outside this repo');
      return null;
    }

    final packageInfo = await PackageInfo.fromPlatform();
    final newer = _isNewer(latestVersion, packageInfo.version);
    Log.i(
      'update',
      'latest $latestVersion, installed ${packageInfo.version}: '
          '${newer ? 'update available' : 'up to date'}',
    );
    if (!newer) return null;

    final digest = (installer?['digest'] as String?) ?? '';
    return AppUpdateInfo(
      latestVersion: latestVersion,
      downloadUrl: downloadUrl,
      releaseNotes: payload['body'] as String?,
      sizeBytes: (installer?['size'] as num?)?.toInt(),
      sha256: digest.startsWith('sha256:')
          ? digest.substring(7).toLowerCase()
          : null,
    );
  }

  static bool _isOwnReleaseDownload(String url) {
    final uri = Uri.tryParse(url);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host == 'github.com' &&
        uri.path.startsWith('/$_repo/releases/download/');
  }

  static bool _isNewer(String latest, String current) {
    List<int> parse(String value) => value
        .split('.')
        .map(
          (part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0,
        )
        .toList();

    final latestParts = parse(latest);
    final currentParts = parse(current);
    final length = latestParts.length > currentParts.length
        ? latestParts.length
        : currentParts.length;

    for (var i = 0; i < length; i++) {
      final latestPart = i < latestParts.length ? latestParts[i] : 0;
      final currentPart = i < currentParts.length ? currentParts[i] : 0;
      if (latestPart != currentPart) return latestPart > currentPart;
    }
    return false;
  }

  static Future<String> downloadInstaller(
    AppUpdateInfo update, {
    void Function(double progress)? onProgress,
  }) async {
    final client = http.Client();
    Log.i('update', 'downloading installer');
    final tempRoot = await getTemporaryDirectory();
    final folder = await tempRoot.createTemp('phamijam_update_');
    try {
      final response = await client.send(
        http.Request('GET', Uri.parse(update.downloadUrl)),
      );
      if (response.statusCode != 200) {
        Log.e(
          'update',
          'installer download failed (HTTP ${response.statusCode})',
        );
        throw Exception('Failed to download update (${response.statusCode}).');
      }

      final file = File(
        '${folder.path}${Platform.pathSeparator}$_installerAssetName',
      );
      final sink = file.openWrite();
      final digestSink = _DigestSink();
      final hasher = sha256.startChunkedConversion(digestSink);
      final total = response.contentLength ?? update.sizeBytes ?? 0;
      var received = 0;

      try {
        await for (final chunk in response.stream) {
          received += chunk.length;
          hasher.add(chunk);
          sink.add(chunk);
          if (total > 0) onProgress?.call(received / total);
        }
      } finally {
        await sink.close();
      }
      hasher.close();
      Log.i('update', 'installer downloaded ($received bytes)');

      final expectedSize = update.sizeBytes;
      if (expectedSize != null && received != expectedSize) {
        throw Exception(
          'The update download was incomplete. Please try again.',
        );
      }
      final expectedHash = update.sha256;
      final actualHash = digestSink.value?.toString();
      if (expectedHash != null && actualHash != expectedHash) {
        Log.e('update', 'installer checksum did not match the release');
        throw Exception(
          "The downloaded update didn't match the release, so it wasn't "
          'installed.',
        );
      }
      if (expectedHash == null) {
        Log.w('update', 'release has no checksum, checked the size only');
      }

      return file.path;
    } catch (_) {
      try {
        await folder.delete(recursive: true);
      } catch (_) {}
      rethrow;
    } finally {
      client.close();
    }
  }

  static Future<void> runInstallerAndExit(String installerPath) async {
    Log.i('update', 'starting installer and exiting');
    await Process.start(installerPath, [
      '/VERYSILENT',
      '/SUPPRESSMSGBOX',
      '/NORESTART',
    ], mode: ProcessStartMode.detached);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    exit(0);
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
