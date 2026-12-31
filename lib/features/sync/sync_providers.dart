import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';
import '../../core/storage/blob_storage.dart';
import '../pairing/pairing_providers.dart';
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

/// Debounced (3s) + foreground periodic (4s on Android) sync trigger so edits
/// appear quickly on both devices using pure HTTP over LAN.
class SyncScheduler {
  final Ref ref;
  Timer? _debounce;
  Timer? _foregroundPollTimer;
  bool _pollInFlight = false;

  SyncScheduler(this.ref);

  void scheduleDebouncedSync({Duration delay = const Duration(seconds: 2)}) {
    if (!Platform.isAndroid) return;
    _debounce?.cancel();
    _debounce = Timer(delay, () {
      unawaited(runSyncNow(silent: true));
    });
  }

  /// Starts lightweight foreground polling while Android app is visible so
  /// changes made on the laptop appear automatically within seconds.
  void startForegroundPolling({
    Duration interval = const Duration(seconds: 4),
  }) {
    if (!Platform.isAndroid) return;
    _foregroundPollTimer?.cancel();
    _foregroundPollTimer = Timer.periodic(interval, (_) {
      if (_pollInFlight) return;
      _pollInFlight = true;
      unawaited(
        runSyncNow(silent: true).whenComplete(() {
          _pollInFlight = false;
        }),
      );
    });
  }

  void stopForegroundPolling() {
    _foregroundPollTimer?.cancel();
    _foregroundPollTimer = null;
  }

  Future<String> runSyncNow({bool silent = false}) async {
    final dao = ref.read(vaultDaoProvider);
    final enabled = await dao.isSyncEnabled();
    if (!enabled) {
      ref.read(syncBadgeStateProvider.notifier).set(SyncBadgeState.paused);
      return 'Sync is paused. Turn on the sync toggle to enable syncing.';
    }

    final role = await dao.getDeviceRole();
    if (role == DeviceRole.laptop) {
      final server = ref.read(laptopServerProvider);
      if (server == null || !server.isRunning) {
        ref.read(syncBadgeStateProvider.notifier).set(SyncBadgeState.error);
        return 'Laptop HTTPS server is not running (check port 8080).';
      }
      final peers = await ref
          .read(appDatabaseProvider)
          .select(ref.read(appDatabaseProvider).peerConfig)
          .get();
      if (peers.isEmpty) {
        ref.read(syncBadgeStateProvider.notifier).set(SyncBadgeState.offline);
        return 'Server listening on :${server.boundPort ?? 8080}. Pair your phone in Settings.';
      }
      final lastSync = server.lastSyncAt.value;
      if (lastSync != null) {
        ref.read(syncBadgeStateProvider.notifier).set(SyncBadgeState.synced);
        final agoSec = DateTime.now().difference(lastSync).inSeconds;
        final agoText = agoSec < 5
            ? 'just now'
            : (agoSec < 60 ? '${agoSec}s ago' : '${agoSec ~/ 60}m ago');
        return 'Laptop server online • Last phone sync $agoText.';
      }
      ref.read(syncBadgeStateProvider.notifier).set(SyncBadgeState.synced);
      return 'Laptop server online on :${server.boundPort ?? 8080} • Waiting for phone sync.';
    }

    final client = ref.read(syncClientProvider);
    if (client.isSyncing) {
      return 'Sync already in progress.';
    }

    if (silent) {
      final peers = await ref
          .read(appDatabaseProvider)
          .select(ref.read(appDatabaseProvider).peerConfig)
          .get();
      if (peers.isEmpty) {
        ref.read(syncBadgeStateProvider.notifier).set(SyncBadgeState.offline);
        return 'No laptop paired yet. Open Settings to pair.';
      }
    }

    final currentBadge = ref.read(syncBadgeStateProvider);
    if (!silent || currentBadge != SyncBadgeState.synced) {
      ref.read(syncBadgeStateProvider.notifier).set(SyncBadgeState.syncing);
    }

    final result = await client.syncNow();
    final nextState = switch (result.outcome) {
      SyncOutcome.synced => SyncBadgeState.synced,
      SyncOutcome.paused => SyncBadgeState.paused,
      SyncOutcome.offline || SyncOutcome.unpaired => SyncBadgeState.offline,
      SyncOutcome.alreadyRunning =>
        silent ? currentBadge : SyncBadgeState.syncing,
      SyncOutcome.authFailed || SyncOutcome.error => SyncBadgeState.error,
    };
    ref.read(syncBadgeStateProvider.notifier).set(nextState);
    return result.message;
  }

  void dispose() {
    _debounce?.cancel();
    _foregroundPollTimer?.cancel();
  }
}

final syncSchedulerProvider = Provider<SyncScheduler>((ref) {
  final scheduler = SyncScheduler(ref);
  ref.onDispose(scheduler.dispose);
  return scheduler;
});
