import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';
import '../../core/utils/file_utils.dart';
import '../vault/vault_providers.dart';
import '../sync/sync_providers.dart';
import 'delete_flow_providers.dart';
import 'delete_flow_service.dart';
import 'widgets/delete_confirmation_dialog.dart';

/// Opens the 3-way delete dialog for [item], runs the transactional delete +
/// command queue write, clears active selection if deleted locally, and shows
/// brief status feedback. Returns `true` if [item] was deleted locally.
Future<bool> triggerThreeWayDelete(
  BuildContext context,
  WidgetRef ref,
  VaultItem item,
) async {
  final dao = ref.read(vaultDaoProvider);
  final role = await dao.getDeviceRole();
  var descendantCount = 0;
  if (item.type == ItemType.folder) {
    final ids = await dao.getSubtreeIds(item.id, includeDeleted: false);
    descendantCount = (ids.length - 1).clamp(0, 999999);
  }
  if (!context.mounted) return false;

  final mode = await showThreeWayDeleteDialog(
    context,
    item: item,
    currentDeviceRole: role,
    descendantCount: descendantCount,
  );
  if (mode == null) return false;

  try {
    final result = await ref.read(deleteFlowServiceProvider).executeDelete(
          itemId: item.id,
          mode: mode,
        );

    if (result.deletedLocally) {
      final affected = result.affectedItemIds.toSet();
      final selectedItem = ref.read(selectedItemIdProvider);
      final selectedFolder = ref.read(selectedFolderIdProvider);

      if (selectedItem != null && affected.contains(selectedItem)) {
        ref.read(selectedItemIdProvider.notifier).select(null);
      }
      if (selectedFolder != null && affected.contains(selectedFolder)) {
        ref.read(selectedFolderIdProvider.notifier).select(item.parentId);
      }
    }

    if (context.mounted) {
      final name = displayPageTitle(item.name, isNote: item.type == ItemType.note);
      final other = DeviceRole.opposite(role) == DeviceRole.laptop
          ? 'Laptop'
          : 'Phone';
      final msg = switch (mode) {
        DeleteMode.deleteHereOnly =>
          'Deleted "$name" here. Queued SET_SCOPE_LOCAL_ONLY for $other.',
        DeleteMode.deleteOnOtherOnly =>
          'Kept "$name" locally. Queued DELETE_LOCAL for $other.',
        DeleteMode.deleteOnBoth =>
          'Deleted "$name" here and queued deletion for $other.',
      };
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    }
    ref.read(syncSchedulerProvider).scheduleDebouncedSync();
    return result.deletedLocally;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Delete failed: $e')),
      );
    }
    return false;
  }
}

/// Resets `sync_scope = 'both'` for a local-only item (and non-deleted
/// descendants if it is a folder).
Future<void> triggerReEnableSync(
  BuildContext context,
  WidgetRef ref,
  VaultItem item,
) async {
  try {
    await ref.read(deleteFlowServiceProvider).reEnableSync(item.id);
    if (context.mounted) {
      final name = displayPageTitle(item.name, isNote: item.type == ItemType.note);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Re-enabled sync for "$name".')),
        );
    }
    ref.read(syncSchedulerProvider).scheduleDebouncedSync();
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not re-enable sync: $e')),
      );
    }
  }
}
