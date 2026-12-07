import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phamijam/services/secure_token_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('saves a token encrypted and reads it back', () async {
    await SecureTokenStore.write('t', 'my-refresh-token');

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('phamijam.secure.t');
    expect(raw, isNotNull);
    expect(raw, isNot(contains('my-refresh-token')));
    expect(
      utf8.decode(base64Decode(raw!), allowMalformed: true),
      isNot(contains('my-refresh-token')),
    );
    expect(await SecureTokenStore.read('t'), 'my-refresh-token');
  }, skip: !Platform.isWindows);

  test('moves an old plain-text token into encrypted storage', () async {
    SharedPreferences.setMockInitialValues({
      'token': '{"access_token":"abc","refresh_token":"def"}',
    });

    expect(
      await SecureTokenStore.read('creds', legacyKey: 'token'),
      '{"access_token":"abc","refresh_token":"def"}',
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('token'), isNull);
    expect(prefs.getString('phamijam.secure.creds'), isNot(contains('def')));

    expect(
      await SecureTokenStore.read('creds', legacyKey: 'token'),
      '{"access_token":"abc","refresh_token":"def"}',
    );
  }, skip: !Platform.isWindows);

  test('delete removes the encrypted and the old copy', () async {
    SharedPreferences.setMockInitialValues({'token': 'old'});
    await SecureTokenStore.write('creds', 'new');

    await SecureTokenStore.delete('creds', legacyKey: 'token');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('token'), isNull);
    expect(prefs.getString('phamijam.secure.creds'), isNull);
    expect(await SecureTokenStore.read('creds', legacyKey: 'token'), isNull);
  });

  test('a value that cannot be decrypted is dropped', () async {
    SharedPreferences.setMockInitialValues({
      'phamijam.secure.x': base64Encode([1, 2, 3, 4]),
    });

    expect(await SecureTokenStore.read('x'), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('phamijam.secure.x'), isNull);
  }, skip: !Platform.isWindows);
}
