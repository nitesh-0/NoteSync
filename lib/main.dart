import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/storage/app_database.dart';
import 'core/storage/blob_storage.dart';
import 'features/pairing/pairing_providers.dart';
import 'features/sync/laptop_server.dart';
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

  LaptopServer? laptopServer;
  if (Platform.isLinux) {
    laptopServer = LaptopServer(db: database, blobStorage: blobStorage);
    try {
      await laptopServer.start(startLoopback: true);
    } catch (e) {
      debugPrint('LocalVault HTTPS server failed to bind: $e');
    }
  }

  runApp(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        blobStorageProvider.overrideWithValue(blobStorage),
        laptopServerProvider.overrideWithValue(laptopServer),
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
      title: 'LocalVault',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: NotionTheme.build(Brightness.light),
      darkTheme: NotionTheme.build(Brightness.dark),
      home: const VaultShell(),
    );
  }
}
