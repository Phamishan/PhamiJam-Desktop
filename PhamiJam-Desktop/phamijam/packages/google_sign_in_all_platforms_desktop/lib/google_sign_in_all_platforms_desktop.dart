import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in_all_platforms_interface/google_sign_in_all_platforms_interface.dart';
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart' as shelf_router;
import 'package:url_launcher/url_launcher.dart';

export 'package:google_sign_in_all_platforms_interface/google_sign_in_all_platforms_interface.dart';

/// The Desktop implementation of [GoogleSignInAllPlatformsInterface].
class GoogleSignInAllPlatformsDesktop
    extends GoogleSignInAllPlatformsInterface {
  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel =
      const MethodChannel('google_sign_in_all_platforms_desktop');

  /// Registers this class as the default instance of
  /// [GoogleSignInAllPlatformsInterface]
  static void registerWith() {
    GoogleSignInAllPlatformsInterface.instance =
        GoogleSignInAllPlatformsDesktop();
  }

  HttpServer? _server;
  Completer<GoogleSignInCredentials?>? _completer;
  String? _pendingState;
  String? _pendingCodeVerifier;

  static const String _kScopeCredsKey = 'scope';
  static const String _kScopesSeparator = ' ';
  static const String _kDefaultPostAuthPagePath =
      'packages/google_sign_in_all_platforms_desktop/assets/post_auth_page.html';

  String get _redirectUri => 'http://localhost:${params.redirectPort}';

  static String _randomUrlSafe(int byteCount) {
    final random = Random.secure();
    final bytes = List<int>.generate(byteCount, (_) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static String _codeChallenge(String verifier) => base64UrlEncode(
        sha256.convert(utf8.encode(verifier)).bytes,
      ).replaceAll('=', '');

  void _finish(GoogleSignInCredentials? credentials) {
    final completer = _completer;
    if (completer != null && !completer.isCompleted) {
      completer.complete(credentials);
    }
  }

  Future<Response> _handleAccessCodeRoute(Request request) async {
    final query = request.requestedUri.queryParameters;
    final expectedState = _pendingState;
    if (expectedState == null || query['state'] != expectedState) {
      return Response.forbidden('This sign-in link is not valid.');
    }
    // Each sign-in link works once.
    _pendingState = null;
    final verifier = _pendingCodeVerifier;
    _pendingCodeVerifier = null;

    final code = query['code'];
    if (code == null || code.isEmpty || verifier == null) {
      // Cancelled or refused on Google's page.
      _finish(null);
      return Response.ok('Sign-in was cancelled. You can close this tab.');
    }

    await _getCredentialsFromAccessCode(code, verifier);
    final htmlContent = params.customPostAuthPage ??
        await rootBundle.loadString(_kDefaultPostAuthPagePath);

    return Response.ok(
      htmlContent,
      headers: {'content-type': 'text/html'},
      encoding: utf8,
    );
  }

  Future<void> _getCredentialsFromAccessCode(
    String code,
    String codeVerifier,
  ) async {
    try {
      final res = await http.post(
        Uri.https('oauth2.googleapis.com', '/token'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'client_id': params.clientId ?? '',
          if (params.clientSecret != null)
            'client_secret': params.clientSecret!,
          'code': code,
          'code_verifier': codeVerifier,
          'grant_type': 'authorization_code',
          'redirect_uri': _redirectUri,
        },
      );

      if (res.statusCode != 200) {
        _finish(null);
        return;
      }

      final credsMap = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
      credsMap[_kScopeCredsKey] =
          (credsMap[_kScopeCredsKey]! as String).split(' ');
      final creds = GoogleSignInCredentials.fromJson(credsMap);
      await params.saveAccessToken.call(jsonEncode(creds.toJson()));
      _finish(creds);
    } catch (_) {
      _finish(null);
    }
  }

  @override
  Future<GoogleSignInCredentials?> lightweightSignInImpl() async {
    final creds = await silentSignIn();
    if (creds == null) return null;

    _finish(creds);
    return credentials!;
  }

  shelf_router.Router _initializeRouter() {
    return shelf_router.Router()..get('/', _handleAccessCodeRoute);
  }

  Future<void> _startServer(shelf_router.Router app) async {
    if (_server != null) return;
    _server = await io.serve(app.call, 'localhost', params.redirectPort);
  }

  Future<void> _closeServer() async {
    final server = _server;
    _server = null;
    await server?.close();
  }

  void _launchUrl({required String state, required String codeVerifier}) {
    launchUrl(
      Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
        if (params.clientId != null) 'client_id': params.clientId,
        'response_type': 'code',
        'redirect_uri': _redirectUri,
        'scope': params.scopes.join(_kScopesSeparator),
        'access_type': 'offline',
        'prompt': 'consent',
        'state': state,
        'code_challenge': _codeChallenge(codeVerifier),
        'code_challenge_method': 'S256',
      }),
    );
  }

  Future<GoogleSignInCredentials?> _waitForClient() async {
    final completer = Completer<GoogleSignInCredentials?>();
    _completer = completer;
    final timeout = Timer(params.timeout, () {
      if (!completer.isCompleted) completer.complete(null);
    });
    try {
      return await completer.future;
    } finally {
      timeout.cancel();
      if (identical(_completer, completer)) _completer = null;
    }
  }

  @override
  Future<GoogleSignInCredentials?> signInOnlineImpl() async {
    final app = _initializeRouter();
    await _startServer(app);

    final state = _randomUrlSafe(32);
    final codeVerifier = _randomUrlSafe(64);
    _pendingState = state;
    _pendingCodeVerifier = codeVerifier;
    _launchUrl(state: state, codeVerifier: codeVerifier);

    try {
      return await _waitForClient();
    } finally {
      _pendingState = null;
      _pendingCodeVerifier = null;
      await _closeServer();
    }
  }
}
