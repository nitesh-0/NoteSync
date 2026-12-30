import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';
import '../vault/vault_providers.dart';
import 'delete_flow_service.dart';

final deleteFlowServiceProvider = Provider<DeleteFlowService>((ref) {
  return DeleteFlowService(db: ref.watch(appDatabaseProvider));
});

/// Reactive list of all rows in `command_queue` (pending + acked), newest first.
final commandQueueStreamProvider = StreamProvider<List<QueuedCommand>>((ref) {
  return ref.watch(deleteFlowServiceProvider).watchAllCommands();
});

/// Reactive count of `pending` commands awaiting sync.
final pendingCommandCountProvider = Provider<int>((ref) {
  final commands = ref.watch(commandQueueStreamProvider).value;
  if (commands == null) return 0;
  return commands.where((c) => c.status == CommandStatus.pending).length;
});
