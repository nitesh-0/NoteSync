import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/constants.dart';
import '../../core/storage/blob_storage.dart';
import '../pairing/pairing_models.dart';
import '../vault/vault_providers.dart';
import 'vault_exporter.dart';

final vaultExporterProvider = Provider<VaultExporter>((ref) {
  return VaultExporter(
    db: ref.watch(appDatabaseProvider),
    blobStorage: ref.watch(blobStorageProvider),
  );
});

class DiagnosticsSnapshot {
  final String deviceId;
  final String deviceRole;
  final String lanIp;
  final String manualIp;
  final int serverPort;
  final int dbSizeBytes;
  final BlobStorageStats blobStats;

  const DiagnosticsSnapshot({
    required this.deviceId,
    required this.deviceRole,
    required this.lanIp,
    required this.manualIp,
    required this.serverPort,
    required this.dbSizeBytes,
    required this.blobStats,
  });
}

Future<DiagnosticsSnapshot> collectDiagnosticsSnapshot(WidgetRef ref) async {
  final dao = ref.read(vaultDaoProvider);
  final storage = ref.read(blobStorageProvider);

  final deviceId = await dao.getDeviceId();
  final deviceRole = await dao.getDeviceRole();
  final manualIp = (await dao.getSetting(SettingKey.manualIp)) ?? '';
  final lanIp = await getPrimaryLanIp();
  final blobStats = await storage.computeStats();

  final dbFile = File(p.join(storage.rootDir.path, AppConstants.databaseFileName));
  var dbSizeBytes = 0;
  if (await dbFile.exists()) {
    dbSizeBytes = (await dbFile.stat()).size;
  }

  return DiagnosticsSnapshot(
    deviceId: deviceId,
    deviceRole: deviceRole,
    lanIp: lanIp,
    manualIp: manualIp,
    serverPort: AppConstants.defaultServerPort,
    dbSizeBytes: dbSizeBytes,
    blobStats: blobStats,
  );
}
