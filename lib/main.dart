import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'core/app_info.dart';
import 'core/impersonation.dart';
import 'core/app_scope.dart';
import 'core/push_notifications.dart';
import 'core/session_storage.dart';
import 'data/api/api_auth_repository.dart';
import 'data/api/api_notification_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Semua build berjalan via API.
  final baseUrl = ApiConfig.baseUrl;
  if (baseUrl.isEmpty) {
    // Production build harus selalu terhubung ke server.
    throw StateError(
      'API_BASE_URL wajib diisi untuk build production '
      '(--dart-define=API_BASE_URL=https://apihrms.prasastigroup.id).',
    );
  }
  final dependencies = AppDependencies.api(
    baseUrl: baseUrl,
    sessionStorage: SharedPrefsSessionStorage(),
  );
  await AppInfo.load();
  await loadImpersonation(dependencies.sessionStorage);
  runApp(PrasastiConnectApp(dependencies: dependencies));
  // APK hasil update tidak perlu menumpuk di penyimpanan pengguna.
  unawaited(
    dependencies.updater.cleanupInstalled(
      int.tryParse(AppInfo.buildNumber) ?? 0,
    ),
  );
  // Push: nonblokir & nonfatal. Tanpa file Firebase, diam-diam nonaktif.
  if (dependencies.notifications is ApiNotificationRepository) {
    final repo = dependencies.notifications as ApiNotificationRepository;
    unawaited(
      PushNotifications.ensureInitialized(
        baseUrl: baseUrl,
        readToken: dependencies.sessionStorage.readToken,
        syncToken: repo.syncPushToken,
      ),
    );
  }
}
