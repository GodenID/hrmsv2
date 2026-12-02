import 'package:shared_preferences/shared_preferences.dart';

/// Tempat menyimpan token sesi di perangkat, agar pengguna tetap masuk
/// setelah aplikasi dibuka ulang / web di-refresh.
abstract class SessionStorage {
  Future<String?> readToken();

  Future<void> writeToken(String token);

  Future<void> clear();

  /// Token asli saat Super Admin sedang mode "lihat sebagai".
  Future<String?> readOriginalToken() async => null;

  Future<void> writeOriginalToken(String? token) async {}

  /// Username yang sedang dilihat, untuk banner.
  Future<String?> readImpersonatedUser() async => null;

  Future<void> writeImpersonatedUser(String? username) async {}
}

/// Disimpan lewat shared_preferences (web: localStorage).
///
/// Catatan keamanan untuk backend sungguhan:
/// - Android/iOS: pertimbangkan flutter_secure_storage (Keychain/Keystore).
/// - Web: localStorage bisa dibaca skrip di halaman (risiko XSS); lebih
///   aman memakai cookie HttpOnly + Secure + SameSite dari server.
/// - Token harus berumur pendek dan bisa dicabut di server.
class SharedPrefsSessionStorage implements SessionStorage {
  SharedPrefsSessionStorage();

  static const String _key = 'prasasti_connect.session_token';
  static const String _originalKey = 'prasasti_connect.original_token';
  static const String _impersonatedKey = 'prasasti_connect.impersonated_user';

  final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  @override
  Future<String?> readToken() => _prefs.getString(_key);

  @override
  Future<void> writeToken(String token) => _prefs.setString(_key, token);

  @override
  Future<void> clear() async {
    await _prefs.remove(_key);
    await _prefs.remove(_originalKey);
    await _prefs.remove(_impersonatedKey);
  }

  @override
  Future<String?> readOriginalToken() => _prefs.getString(_originalKey);

  @override
  Future<void> writeOriginalToken(String? token) => token == null
      ? _prefs.remove(_originalKey)
      : _prefs.setString(_originalKey, token);

  @override
  Future<String?> readImpersonatedUser() => _prefs.getString(_impersonatedKey);

  @override
  Future<void> writeImpersonatedUser(String? username) => username == null
      ? _prefs.remove(_impersonatedKey)
      : _prefs.setString(_impersonatedKey, username);
}

/// Hanya di memori (untuk pengujian; sesi hilang saat aplikasi ditutup).
class MemorySessionStorage extends SessionStorage {
  MemorySessionStorage([this._token]);

  String? _token;

  @override
  Future<String?> readToken() async => _token;

  @override
  Future<void> writeToken(String token) async => _token = token;

  @override
  Future<void> clear() async => _token = null;
}
