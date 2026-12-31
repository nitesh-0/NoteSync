import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../vault/vault_providers.dart';
import 'screenshot_import_service.dart';

final screenshotImportServiceProvider = Provider<ScreenshotImportService>((ref) {
  return ScreenshotImportService(
    db: ref.watch(appDatabaseProvider),
    blobStorage: ref.watch(blobStorageProvider),
  );
});

/// Linux-only on/off toggle for the RAM-backed Temp Screenshots drawer.
final tempScreenshotsEnabledProvider = StreamProvider<bool>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.appSettings)
        ..where((t) => t.key.equals(SettingKey.tempScreenshotsEnabled)))
      .watchSingleOrNull()
      .map((row) => (row?.value ?? 'true') == 'true');
});
