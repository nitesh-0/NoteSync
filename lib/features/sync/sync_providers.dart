import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';
import '../../core/storage/blob_storage.dart';
import '../vault/vault_providers.dart';
import 'mdns_service.dart';
import 'sync_client.dart';

const String kPeriodicSyncTaskName = 'com.localvault.periodicSync';
const String kPeriodicSyncUniqueName = 'localvault_periodic_sync';
const String kBackgroundSyncEnabledKey = 'background_sync_enabled';

/// Top-level WorkManager entry point for optional Android 15-minute sync.
@pragma('vm:entry-point')
void localVaultWorkmanagerDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (!Platform.isAndroid || task != kPeriodicSyncTaskName) return true;
    try {
      WidgetsFlutterBinding.ensureInitialized();
      final vaultRoot = await resolveVaultRootDirectory();
      final storage = BlobStorage(rootDir: vaultRoot);
      await storage.init();
      final db = AppDatabase();
      try {
        if (!await db.vaultDao.isSyncEnabled()) return true;
        final client = SyncClient(db: db, blobStorage: storage);
        await client.syncNow();
        return true;
      } finally {
        await db.close();
      }
    } catch (_) {
      return false;
    }
  });
}

Future<void> configureAndroidPeriodicSync({required bool enabled}) async {
  if (!Platform.isAndroid) return;
  if (enabled) {
    await Workmanager().registerPeriodicTask(
      kPeriodicSyncUniqueName,
      kPeriodicSyncTaskName,
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(networkType: NetworkType.connected),
    );
  } else {
    await Workmanager().cancelByUniqueName(kPeriodicSyncUniqueName);
  }
}

final mdnsServiceProvider = Provider<MdnsService>((ref) {
  final service = MdnsService();
  ref.onDispose(() {
    unawaited(service.stopBroadcast());
  });
  return service;
});

final syncClientProvider = Provider<SyncClient>((ref) {
  return SyncClient(
    db: ref.watch(appDatabaseProvider),
    blobStorage: ref.watch(blobStorageProvider),
    mdnsService: ref.watch(mdnsServiceProvider),
  );
});

enum SyncBadgeState { offline, syncing, synced, paused, error }

class SyncBadgeNotifier extends Notifier<SyncBadgeState> {
  @override
  SyncBadgeState build() => SyncBadgeState.offline;

  void set(SyncBadgeState next) => state = next;
}

final syncBadgeStateProvider =
    NotifierProvider<SyncBadgeNotifier, SyncBadgeState>(
  SyncBadgeNotifier.new,
);

/// Debounced (3s) sync trigger used after saving notes, importing files, or
/// queuing 3-way deletes on Android.
class SyncScheduler {
  final Ref ref;
  Timer? _debounce;

  SyncScheduler(this.ref);

  void scheduleDebouncedSync({Duration delay = const Duration(seconds: 3)}) {
    if (!Platform.isAndroid) return;
    _debounce?.cancel();
    _debounce = Timer(delay, () {
      unawaited(runSyncNow());
    });
  }

  Future<String> runSyncNow() async {
    final dao = ref.read(vaultDaoProvider);
    final enabled = await dao.isSyncEnabled();
    if (!enabled) {
      ref.read(syncBadgeStateProvider.notifier).set(SyncBadgeState.paused);
      return 'Sync is paused. Turn on the sync toggle to enable syncing.';
    }

    final role = await dao.getDeviceRole();
    if (role == DeviceRole.laptop) {
      final peers = await ref.read(appDatabaseProvider).select(
            ref.read(appDatabaseProvider).peerConfig,
          ).get();
      if (peers.isEmpty) {
        return 'Server ready. Pair your phone in Settings to sync.';
      }
      ref.read(syncBadgeStateProvider.notifier).set(SyncBadgeState.synced);
      return 'Laptop server is online and listening for phone sync.';
    }

    ref.read(syncBadgeStateProvider.notifier).set(SyncBadgeState.syncing);
    final result = await ref.read(syncClientProvider).syncNow();
    final nextState = switch (result.outcome) {
      SyncOutcome.synced => SyncBadgeState.synced,
      SyncOutcome.paused => SyncBadgeState.paused,
      SyncOutcome.offline || SyncOutcome.unpaired => SyncBadgeState.offline,
      SyncOutcome.alreadyRunning => SyncBadgeState.syncing,
      SyncOutcome.authFailed || SyncOutcome.error => SyncBadgeState.error,
    };
    ref.read(syncBadgeStateProvider.notifier).set(nextState);
    return result.message;
  }

  void dispose() {
    _debounce?.cancel();
  }
}

final syncSchedulerProvider = Provider<SyncScheduler>((ref) {
  final scheduler = SyncScheduler(ref);
  ref.onDispose(scheduler.dispose);
  return scheduler;
});
