import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_all_platforms_desktop/google_sign_in_all_platforms_desktop.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _FakeLauncher extends UrlLauncherPlatform
    with MockPlatformInterfaceMixin {
  Uri? launched;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched = Uri.parse(url);
    return true;
  }
}

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

Future<int> _get(int port, String query) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.parse('http://localhost:$port/?$query'),
    );
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  } finally {
    client.close(force: true);
  }
}

void main() {
  test('only the redirect carrying this sign-in\'s state is accepted, and '
      'the port closes when the sign-in ends', () async {
    final launcher = _FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
    final port = await _freePort();
    final plugin = GoogleSignInAllPlatformsDesktop()
      ..init(
        GoogleSignInParams(
          clientId: 'test-client',
          redirectPort: port,
          timeout: const Duration(seconds: 20),
          saveAccessToken: (_) async {},
          retrieveAccessToken: () async => null,
          deleteAccessToken: () async {},
        ),
      );

    final result = plugin.signInOnlineImpl();
    while (launcher.launched == null) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    final link = launcher.launched!;
    final state = link.queryParameters['state'];
    expect(state, isNotNull);
    expect(state!.length, greaterThanOrEqualTo(32));
    expect(link.queryParameters['code_challenge_method'], 'S256');
    expect(link.queryParameters['code_challenge'], isNotEmpty);
    expect(await _get(port, 'code=attacker-code'), 403);
    expect(await _get(port, 'code=attacker-code&state=guess'), 403);
    expect(await _get(port, 'error=access_denied&state=$state'), 200);
    expect(await result, isNull);

    await expectLater(
      _get(port, 'code=attacker-code&state=$state'),
      throwsA(isA<SocketException>()),
    );
  });
}
