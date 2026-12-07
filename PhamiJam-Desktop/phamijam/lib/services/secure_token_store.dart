import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:win32/win32.dart';

class SecureTokenStore {
  SecureTokenStore._();

  static const String _prefix = 'phamijam.secure.';
  static const int _noPrompt = 0x1;

  static Future<void> write(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    if (!Platform.isWindows) {
      await prefs.setString('$_prefix$key', value);
      return;
    }
    try {
      final sealed = _crypt(utf8.encode(value), protect: true);
      await prefs.setString('$_prefix$key', base64Encode(sealed));
    } catch (error) {
      Log.e(
        'auth',
        'could not encrypt a sign-in token, so it was not saved',
        error,
      );
      await prefs.remove('$_prefix$key');
    }
  }

  static Future<String?> read(String key, {String? legacyKey}) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('$_prefix$key');
    if (stored != null) {
      if (!Platform.isWindows) return stored;
      try {
        return utf8.decode(_crypt(base64Decode(stored), protect: false));
      } catch (error) {
        Log.w('auth', 'a saved sign-in token could not be decrypted', error);
        await prefs.remove('$_prefix$key');
        return null;
      }
    }

    if (legacyKey == null) return null;
    final legacy = prefs.getString(legacyKey);
    if (legacy == null) return null;
    await write(key, legacy);
    await prefs.remove(legacyKey);
    Log.i('auth', 'moved a saved sign-in token to encrypted storage');
    return legacy;
  }

  static Future<void> delete(String key, {String? legacyKey}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_prefix$key');
    if (legacyKey != null) await prefs.remove(legacyKey);
  }

  static Uint8List _crypt(List<int> data, {required bool protect}) {
    final input = calloc<CRYPT_INTEGER_BLOB>();
    final output = calloc<CRYPT_INTEGER_BLOB>();
    final buffer = calloc<Uint8>(data.isEmpty ? 1 : data.length);
    try {
      buffer.asTypedList(data.length).setAll(0, data);
      input.ref
        ..cbData = data.length
        ..pbData = buffer;
      final ok = protect
          ? CryptProtectData(
              input,
              nullptr,
              nullptr,
              nullptr,
              nullptr,
              _noPrompt,
              output,
            )
          : CryptUnprotectData(
              input,
              nullptr,
              nullptr,
              nullptr,
              nullptr,
              _noPrompt,
              output,
            );
      if (ok == FALSE) {
        throw StateError(
          protect
              ? 'Windows could not encrypt the value'
              : 'Windows could not decrypt the value',
        );
      }
      final result = Uint8List.fromList(
        output.ref.pbData.asTypedList(output.ref.cbData),
      );
      LocalFree(output.ref.pbData);
      return result;
    } finally {
      calloc
        ..free(buffer)
        ..free(input)
        ..free(output);
    }
  }
}
