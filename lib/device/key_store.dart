import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const _storage = FlutterSecureStorage();
const _name = 'gemini_key';

Future<String?> getKey() async {
  try {
    return await _storage.read(key: _name);
  } on PlatformException {
    // Tidak bisa dibuka lagi, misalnya setelah pindah HP. User diminta mengisi ulang.
    return null;
  }
}

/// Null menghapus kuncinya.
Future<void> setKey(String? key) => key == null ? _storage.delete(key: _name) : _storage.write(key: _name, value: key);
