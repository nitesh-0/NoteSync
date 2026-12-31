import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workmanager/workmanager.dart';

import 'core/constants.dart';
import 'core/storage/app_database.dart';
import 'core/storage/blob_storage.dart';
import 'features/pairing/pairing_providers.dart';
import 'features/sync/laptop_server.dart';
import 'features/sync/mdns_service.dart';
import 'features/sync/sync_providers.dart';
import 'features/vault/theme/notion_theme.dart';
import 'features/vault/vault_providers.dart';
import 'features/vault/vault_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final vaultRoot = await resolveVaultRootDirectory();
  final blobStorage = BlobStorage(rootDir: vaultRoot);
  await blobStorage.init();

  final database = AppDatabase();
  await database.vaultDao.ensureInitialized();
  final savedTheme = await database.vaultDao.getSetting(SettingKey.themeMode);
  final initialThemeMode =
      savedTheme == 'dark' ? ThemeMode.dark : ThemeMode.light;

  if (Platform.isAndroid) {
    try {
      await Workmanager().initialize(localVaultWorkmanagerDispatcher);
    } catch (e) {
      debugPrint('WorkManager init skipped: $e');
    }
  }

  LaptopServer? laptopServer;
  MdnsService? mdnsService;
  if (Platform.isLinux) {
    laptopServer = LaptopServer(db: database, blobStorage: blobStorage);
    try {
      await laptopServer.start(startLoopback: true);
      final deviceId = await database.vaultDao.getDeviceId();
      mdnsService = MdnsService();
      unawaited(
        mdnsService
            .startBroadcast(
              deviceId: deviceId,
              port: laptopServer.boundPort ?? 8080,
            )
            .catchError((Object e) {
          debugPrint('mDNS broadcast unavailable: $e');
        }),
      );
    } catch (e) {
      debugPrint('LocalVault HTTPS server failed to bind: $e');
    }
  }

  runApp(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        blobStorageProvider.overrideWithValue(blobStorage),
        initialThemeModeProvider.overrideWithValue(initialThemeMode),
        laptopServerProvider.overrideWithValue(laptopServer),
        if (mdnsService != null)
          mdnsServiceProvider.overrideWithValue(mdnsService),
        syncCallbackProvider.overrideWith(
          (ref) => () => ref.read(syncSchedulerProvider).runSyncNow(),
        ),
      ],
      child: const LocalVaultApp(),
    ),
  );
}

class LocalVaultApp extends ConsumerWidget {
  const LocalVaultApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      title: 'NoteSync',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: NotionTheme.build(Brightness.light),
      darkTheme: NotionTheme.build(Brightness.dark),
      home: const VaultShell(),
    );
  }
}
