import 'package:flutter/foundation.dart';

import '../data/auth_repository.dart';
import 'app_scope.dart';
import 'session_storage.dart';

/// Username yang sedang dilihat Super Admin; null = mode normal.
final ValueNotifier<String?> impersonatedUser = ValueNotifier<String?>(null);

Future<void> loadImpersonation(SessionStorage storage) async {
  impersonatedUser.value = await storage.readImpersonatedUser();
}

Future<({String token, AuthUser user, DateTime expiresAt})> startImpersonation(
  AppDependencies deps,
  AuthUser actor, {
  required String username,
}) async {
  final result = await deps.auth.impersonate(actor, username: username);
  final original = await deps.sessionStorage.readToken();
  if (original != null) {
    await deps.sessionStorage.writeOriginalToken(original);
  }
  await deps.sessionStorage.writeToken(result.token);
  await deps.sessionStorage.writeImpersonatedUser(username);
  impersonatedUser.value = username;
  return result;
}

Future<AuthSession?> stopImpersonation(AppDependencies deps) async {
  final original = await deps.sessionStorage.readOriginalToken();
  if (original == null) return null;
  await deps.sessionStorage.writeToken(original);
  await deps.sessionStorage.writeOriginalToken(null);
  await deps.sessionStorage.writeImpersonatedUser(null);
  impersonatedUser.value = null;
  final user = await deps.auth.restoreSession(original);
  return AuthSession(token: original, user: user);
}
