import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/storage/app_database.dart';
import 'core/storage/blob_storage.dart';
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

  runApp(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        blobStorageProvider.overrideWithValue(blobStorage),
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
