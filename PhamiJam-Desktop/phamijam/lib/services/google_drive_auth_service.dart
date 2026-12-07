import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:phamijam/services/secure_token_store.dart';

const String _logTag = 'GoogleDriveAuthService';

class GoogleDriveAuthService {
  GoogleDriveAuthService._();

  static const String driveScope = 'https://www.googleapis.com/auth/drive.file';
  static const String redirectUri =
      'https://phamijam-share.phamishan.workers.dev/drive-oauth-callback';

  static const String _refreshTokenStoreKey = 'drive_refresh_token';
  static const String _legacyRefreshTokenKey = 'phamijam.drive_refresh_token';

  static String? _accessToken;
  static String? _refreshToken;
  static DateTime? _expiresAt;
  static String? _pendingCodeVerifier;

  static String? get accessToken => _accessToken;

  static String _generateCodeVerifier() {
    final random = Random.secure();
    final bytes = List<int>.generate(64, (_) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static String _codeChallengeFromVerifier(String verifier) {
    final digest = sha256.convert(utf8.encode(verifier));
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  static Uri buildAuthorizationUrl() {
    final verifier = _generateCodeVerifier();
    _pendingCodeVerifier = verifier;
    return Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': dotenv.env['DRIVE_CLIENT_ID'] ?? '',
      'redirect_uri': redirectUri,
      'response_type': 'code',
      'scope': 'openid profile email $driveScope',
      'access_type': 'offline',
      'prompt': 'consent',
      'code_challenge': _codeChallengeFromVerifier(verifier),
      'code_challenge_method': 'S256',
    });
  }

  static bool _isAccessTokenUsable() {
    if (_accessToken == null || _accessToken!.isEmpty) return false;
    if (_expiresAt == null) return true;
    return _expiresAt!.isAfter(
      DateTime.now().toUtc().add(const Duration(minutes: 1)),
    );
  }

  static Future<bool> exchangeCodeForTokens(String code) async {
    final clientId = dotenv.env['DRIVE_CLIENT_ID'];
    final verifier = _pendingCodeVerifier;
    if (clientId == null || clientId.isEmpty || verifier == null) return false;
    _pendingCodeVerifier = null;

    final response = await http.post(
      Uri.parse('https://oauth2.googleapis.com/token'),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': clientId,
        if ((dotenv.env['DRIVE_CLIENT_SECRET'] ?? '').isNotEmpty)
          'client_secret': dotenv.env['DRIVE_CLIENT_SECRET']!,
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': redirectUri,
        'code_verifier': verifier,
      },
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      debugPrint(
        '$_logTag: code exchange failed (${response.statusCode}): ${response.body}',
      );
      return false;
    }

    return _applyTokenResponse(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  static Future<bool> _refreshAccessToken() async {
    final refreshToken = _refreshToken ??= await _loadStoredRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) return false;

    final clientId = dotenv.env['DRIVE_CLIENT_ID'];
    if (clientId == null || clientId.isEmpty) return false;

    final response = await http.post(
      Uri.parse('https://oauth2.googleapis.com/token'),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': clientId,
        if ((dotenv.env['DRIVE_CLIENT_SECRET'] ?? '').isNotEmpty)
          'client_secret': dotenv.env['DRIVE_CLIENT_SECRET']!,
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
      },
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      debugPrint(
        '$_logTag: refresh failed (${response.statusCode}): ${response.body}',
      );
      return false;
    }

    return _applyTokenResponse(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  static bool _applyTokenResponse(Map<String, dynamic> payload) {
    final accessToken = payload['access_token'] as String?;
    if (accessToken == null || accessToken.isEmpty) return false;

    _accessToken = accessToken;
    final expiresInSeconds = (payload['expires_in'] as num?)?.toInt();
    _expiresAt = expiresInSeconds == null
        ? null
        : DateTime.now().toUtc().add(Duration(seconds: expiresInSeconds));

    final newRefreshToken = payload['refresh_token'] as String?;
    if (newRefreshToken != null && newRefreshToken.isNotEmpty) {
      _refreshToken = newRefreshToken;
      unawaited(_storeRefreshToken(newRefreshToken));
    }
    return true;
  }

  static Future<String?> _loadStoredRefreshToken() => SecureTokenStore.read(
    _refreshTokenStoreKey,
    legacyKey: _legacyRefreshTokenKey,
  );

  static Future<void> _storeRefreshToken(String token) =>
      SecureTokenStore.write(_refreshTokenStoreKey, token);

  static Future<String?>? _pendingEnsure;

  static Future<String?> ensureAccessToken({bool forceRefresh = false}) {
    if (!forceRefresh && _isAccessTokenUsable()) {
      return Future.value(_accessToken);
    }

    final pending = _pendingEnsure;
    if (pending != null) return pending;

    final future = _refreshAccessToken().then((ok) => ok ? _accessToken : null);
    _pendingEnsure = future;
    future.whenComplete(() => _pendingEnsure = null);
    return future;
  }

  static Future<void> signOut() async {
    _accessToken = null;
    _refreshToken = null;
    _expiresAt = null;
    _pendingCodeVerifier = null;
    await SecureTokenStore.delete(
      _refreshTokenStoreKey,
      legacyKey: _legacyRefreshTokenKey,
    );
  }
}
