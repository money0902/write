import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

class PasswordHasher {
  PasswordHasher._();

  static String _salt() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return base64Url.encode(bytes);
  }

  static String hash(String password, String salt) {
    final key = utf8.encode('$salt:$password');
    final digest = sha256.convert(key);
    return digest.toString();
  }

  static String createHash(String password) {
    final salt = _salt();
    final h = hash(password, salt);
    return '$salt\$$h';
  }

  static bool verify(String password, String stored) {
    final parts = stored.split('\$');
    if (parts.length != 2) return false;
    final salt = parts[0];
    final h = hash(password, salt);
    return h == parts[1];
  }
}
