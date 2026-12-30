import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/app_database.dart';
import '../sync/laptop_server.dart';
import '../vault/vault_providers.dart';
import 'pairing_service.dart';

/// Overridden in `main.dart` on Linux once `LaptopServer` is constructed.
final laptopServerProvider = Provider<LaptopServer?>((ref) => null);

final pairingServiceProvider = Provider<PairingService>((ref) {
  return PairingService(
    db: ref.watch(appDatabaseProvider),
    blobStorage: ref.watch(blobStorageProvider),
  );
});

final pairedPeersProvider = StreamProvider<List<PeerRecord>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.select(db.peerConfig).watch();
});
