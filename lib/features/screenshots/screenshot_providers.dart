import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../vault/vault_providers.dart';
import 'screenshot_import_service.dart';

final screenshotImportServiceProvider = Provider<ScreenshotImportService>((ref) {
  return ScreenshotImportService(
    db: ref.watch(appDatabaseProvider),
    blobStorage: ref.watch(blobStorageProvider),
  );
});
