import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/constants.dart';
import '../../../core/utils/file_utils.dart';
import '../../export/diagnostics_providers.dart';
import '../../sync/sync_providers.dart';
import '../../vault/theme/notion_theme.dart';
import '../../vault/vault_providers.dart';
import '../pairing_models.dart';
import '../pairing_providers.dart';
import '../pairing_service.dart';

/// Opens the Notion-styled Settings modal containing Laptop/Phone pairing,
/// server status, and manual JSON fallback.
Future<void> showSettingsPairingModal(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => const _SettingsPairingDialog(),
  );
}

class _SettingsPairingDialog extends ConsumerStatefulWidget {
  const _SettingsPairingDialog();

  @override
  ConsumerState<_SettingsPairingDialog> createState() =>
      _SettingsPairingDialogState();
}

class _SettingsPairingDialogState
    extends ConsumerState<_SettingsPairingDialog> {
  int _tabIndex = 0; // 0 = Pairing, 1 = Diagnostics & Backup

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final role = ref.watch(deviceRoleProvider).value ??
        (Platform.isLinux ? DeviceRole.laptop : DeviceRole.phone);
    final isLaptop = role == DeviceRole.laptop;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 12, 10),
              child: Row(
                children: [
                  Icon(
                    _tabIndex == 1
                        ? Icons.tune_rounded
                        : (isLaptop
                            ? Icons.qr_code_2_rounded
                            : Icons.qr_code_scanner_rounded),
                    size: 21,
                    color: colors.textPrimary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _tabIndex == 1
                              ? 'Settings • Diagnostics & Backup'
                              : (isLaptop
                                  ? 'Settings • Pair Phone'
                                  : 'Settings • Pair Laptop'),
                          style: NotionTheme.inter(
                            size: 17,
                            weight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          _tabIndex == 1
                              ? 'Export vault backup, firewall info, and storage health.'
                              : (isLaptop
                                  ? 'Scan this QR code from your Android device for pinned HTTPS sync.'
                                  : 'Scan the QR code shown in LocalVault on your laptop.'),
                          style: NotionTheme.inter(
                            size: 12.5,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded,
                        size: 19, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
              child: SegmentedButton<int>(
                key: const Key('settings_tab_toggle'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: 0,
                    label: Text('Pairing'),
                    icon: Icon(Icons.devices_rounded, size: 15),
                  ),
                  ButtonSegment(
                    value: 1,
                    label: Text('Diagnostics & Backup'),
                    icon: Icon(Icons.backup_outlined, size: 15),
                  ),
                ],
                selected: {_tabIndex},
                onSelectionChanged: (s) => setState(() => _tabIndex = s.first),
              ),
            ),
            Divider(color: colors.border, height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: _tabIndex == 1
                    ? const _DiagnosticsAndBackupView()
                    : (isLaptop
                        ? const _LaptopPairPhoneView()
                        : const _PhonePairLaptopView()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LaptopPairPhoneView extends ConsumerStatefulWidget {
  const _LaptopPairPhoneView();

  @override
  ConsumerState<_LaptopPairPhoneView> createState() =>
      _LaptopPairPhoneViewState();
}

class _LaptopPairPhoneViewState extends ConsumerState<_LaptopPairPhoneView> {
  List<String> _ips = const [];
  String _selectedIp = '127.0.0.1';
  PairingPayload? _payload;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _initPayload();
  }

  Future<void> _initPayload({bool regenerateToken = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ips = await detectLanIps();
      final chosenIp = ips.contains(_selectedIp)
          ? _selectedIp
          : (ips.isNotEmpty ? ips.first : '127.0.0.1');
      final server = ref.read(laptopServerProvider);
      final port = server?.boundPort ?? AppConstants.defaultServerPort;
      final payload = await ref
          .read(pairingServiceProvider)
          .getOrCreateLaptopPairingPayload(
            ip: chosenIp,
            port: port,
            forceRegenerateToken: regenerateToken,
          );
      if (!mounted) return;
      setState(() {
        _ips = ips.isEmpty ? const ['127.0.0.1'] : ips;
        _selectedIp = chosenIp;
        _payload = payload;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Failed to prepare pairing credentials: $e';
        _loading = false;
      });
    }
  }

  Future<void> _onIpChanged(String newIp) async {
    setState(() => _selectedIp = newIp);
    await _initPayload();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final server = ref.watch(laptopServerProvider);
    final isRunning = server?.isRunning ?? false;

    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    if (_error != null) {
      return Text(
        _error!,
        style: NotionTheme.inter(size: 13.5, color: colors.danger),
      );
    }

    final payload = _payload!;
    final jsonText = payload.toJsonString();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Server status banner
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: colors.calloutBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: isRunning ? colors.success : colors.danger,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isRunning
                      ? 'HTTPS server listening on 0.0.0.0:${payload.port} (loopback :${server?.boundLoopbackPort ?? AppConstants.defaultLoopbackPort})'
                      : 'HTTPS server not running (check port ${payload.port})',
                  style: NotionTheme.inter(
                    size: 12.5,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // QR Code
        Center(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.borderStrong),
            ),
            child: QrImageView(
              key: const Key('pairing_qr_view'),
              data: jsonText,
              version: QrVersions.auto,
              size: 210,
              gapless: true,
              backgroundColor: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 16),

        // LAN IP Selector
        if (_ips.length > 1) ...[
          Text(
            'LAN Interface IP',
            style: NotionTheme.inter(
              size: 12.5,
              weight: FontWeight.w500,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            initialValue: _selectedIp,
            decoration: InputDecoration(
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: colors.borderStrong),
              ),
            ),
            items: [
              for (final ip in _ips)
                DropdownMenuItem(value: ip, child: Text(ip)),
            ],
            onChanged: (value) {
              if (value != null) _onIpChanged(value);
            },
          ),
          const SizedBox(height: 12),
        ],

        // Details box
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.calloutBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DetailLine(label: 'Host', value: '${payload.ip}:${payload.port}'),
              _DetailLine(
                label: 'Cert SHA-256',
                value: shortHash(payload.certFingerprint, length: 24),
                monospace: true,
              ),
              _DetailLine(
                label: 'Token',
                value: '${shortHash(payload.token, length: 12)}… (256-bit)',
                monospace: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Copy JSON fallback & Regenerate token
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('copy_pairing_json_btn'),
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: const Text('Copy JSON'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: jsonText));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Pairing JSON copied')),
                  );
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('regenerate_token_btn'),
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text('New Token'),
                onPressed: () => _initPayload(regenerateToken: true),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PhonePairLaptopView extends ConsumerStatefulWidget {
  const _PhonePairLaptopView();

  @override
  ConsumerState<_PhonePairLaptopView> createState() =>
      _PhonePairLaptopViewState();
}

class _PhonePairLaptopViewState extends ConsumerState<_PhonePairLaptopView> {
  final TextEditingController _jsonController = TextEditingController();
  final TextEditingController _manualIpController = TextEditingController();
  bool _scanning = false;
  bool _busy = false;
  bool _bgSyncEnabled = false;
  HealthProbeResult? _probeResult;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPhoneSettings();
  }

  Future<void> _loadPhoneSettings() async {
    final dao = ref.read(vaultDaoProvider);
    final ip = await dao.getSetting(SettingKey.manualIp) ?? '';
    final bg = (await dao.getSetting(kBackgroundSyncEnabledKey)) == 'true';
    if (!mounted) return;
    _manualIpController.text = ip;
    setState(() => _bgSyncEnabled = bg);
  }

  @override
  void dispose() {
    _jsonController.dispose();
    _manualIpController.dispose();
    super.dispose();
  }

  Future<void> _submitRawJson(String raw) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _probeResult = null;
      _scanning = false;
    });
    try {
      final payload = PairingPayload.parseJsonString(raw);
      final result =
          await ref.read(pairingServiceProvider).pairAndVerifyLaptop(payload);
      if (!mounted) return;
      setState(() {
        _probeResult = result;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final peers = ref.watch(pairedPeersProvider).value ?? const [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (peers.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.calloutBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PAIRED LAPTOP',
                  style: NotionTheme.inter(
                    size: 10.5,
                    weight: FontWeight.w600,
                    color: colors.textTertiary,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 4),
                _DetailLine(label: 'Name', value: peers.first.peerName),
                _DetailLine(
                  label: 'Address',
                  value: '${peers.first.lastKnownIp ?? 'unknown'}:${peers.first.port}',
                ),
                _DetailLine(
                  label: 'Pin',
                  value: shortHash(peers.first.certFingerprint, length: 20),
                  monospace: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],

        if (_scanning) ...[
          SizedBox(
            height: 240,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: MobileScanner(
                onDetect: (capture) {
                  final code = capture.barcodes.firstOrNull?.rawValue;
                  if (code != null && code.isNotEmpty) {
                    _submitRawJson(code);
                  }
                },
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => setState(() => _scanning = false),
            child: const Text('Stop camera scanner'),
          ),
        ] else
          FilledButton.icon(
            icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
            label: const Text('Scan Laptop QR Code'),
            onPressed: _busy ? null : () => setState(() => _scanning = true),
          ),

        const SizedBox(height: 18),
        Text(
          'Or paste pairing JSON manually',
          style: NotionTheme.inter(
            size: 12.5,
            weight: FontWeight.w500,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          key: const Key('manual_pairing_json_field'),
          controller: _jsonController,
          maxLines: 4,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          decoration: InputDecoration(
            hintText: '{"device_id":"...","name":"...","token":"...","cert_fingerprint":"...","ip":"192.168.x.x","port":8080}',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: colors.borderStrong),
            ),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          key: const Key('pair_manual_submit_btn'),
          onPressed: _busy
              ? null
              : () => _submitRawJson(_jsonController.text),
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save & Verify Pinned HTTPS'),
        ),

        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: NotionTheme.inter(size: 12.5, color: colors.danger),
          ),
        ],
        if (_probeResult != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (_probeResult!.reachable ? colors.success : colors.danger)
                  .withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _probeResult!.reachable
                  ? (_probeResult!.syncEnabled
                      ? 'Verified! Trusted pinned HTTPS connection to ${_probeResult!.deviceId ?? 'laptop'}.'
                      : 'Paired! Laptop responded 503 (sync is currently paused).')
                  : (_probeResult!.error ?? 'Could not verify laptop connection.'),
              style: NotionTheme.inter(
                size: 12.5,
                weight: FontWeight.w500,
                color: _probeResult!.reachable ? colors.success : colors.danger,
              ),
            ),
          ),
        ],

        const SizedBox(height: 20),
        Divider(color: colors.border, height: 1),
        const SizedBox(height: 14),
        Text(
          'Manual Laptop IP Fallback (if mDNS is blocked)',
          style: NotionTheme.inter(
            size: 12.5,
            weight: FontWeight.w500,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('manual_ip_field'),
                controller: _manualIpController,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'e.g. 192.168.1.42',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: colors.borderStrong),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () async {
                await ref.read(vaultDaoProvider).setSetting(
                      SettingKey.manualIp,
                      _manualIpController.text.trim(),
                    );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Manual IP saved')),
                  );
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            'Periodic background sync (15 min)',
            style: NotionTheme.inter(size: 13.5, color: colors.textPrimary),
          ),
          subtitle: Text(
            'Uses Android WorkManager on connected Wi-Fi.',
            style: NotionTheme.inter(size: 12, color: colors.textSecondary),
          ),
          value: _bgSyncEnabled,
          onChanged: (value) async {
            setState(() => _bgSyncEnabled = value);
            await ref.read(vaultDaoProvider).setSetting(
                  kBackgroundSyncEnabledKey,
                  value ? 'true' : 'false',
                );
            await configureAndroidPeriodicSync(enabled: value);
          },
        ),
      ],
    );
  }
}

class _DiagnosticsAndBackupView extends ConsumerStatefulWidget {
  const _DiagnosticsAndBackupView();

  @override
  ConsumerState<_DiagnosticsAndBackupView> createState() =>
      _DiagnosticsAndBackupViewState();
}

class _DiagnosticsAndBackupViewState
    extends ConsumerState<_DiagnosticsAndBackupView> {
  final TextEditingController _manualIpController = TextEditingController();
  DiagnosticsSnapshot? _snapshot;
  bool _loading = true;
  bool _busy = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _manualIpController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final snap = await collectDiagnosticsSnapshot(ref);
    if (!mounted) return;
    _manualIpController.text = snap.manualIp;
    setState(() {
      _snapshot = snap;
      _loading = false;
    });
  }

  Future<void> _runBlobGc() async {
    if (ref.read(syncClientProvider).isSyncing) {
      setState(() =>
          _statusMessage = 'Sync is currently running. Try GC after it finishes.');
      return;
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final activeHashes =
          await ref.read(vaultDaoProvider).getAllActiveBlobHashes();
      final removed = await ref
          .read(blobStorageProvider)
          .garbageCollectUnreferencedBlobs(activeHashes);
      await _refresh();
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Garbage collection complete: removed $removed unreferenced blob${removed == 1 ? '' : 's'}.';
      });
    } catch (e) {
      if (mounted) setState(() => _statusMessage = 'GC failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportBackup() async {
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final res = await ref.read(vaultExporterProvider).pickAndExport();
      if (!mounted) return;
      if (res != null) {
        setState(() {
          _statusMessage =
              'Exported ${res.foldersCreated} folders, ${res.notesExported} notes, and ${res.filesExported} files to ${res.destinationDir.path}.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _statusMessage = 'Export failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    if (_loading || _snapshot == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final snap = _snapshot!;
    final server = ref.watch(laptopServerProvider);
    final port = server?.boundPort ?? snap.serverPort;
    final ufwCmd = 'sudo ufw allow $port/tcp';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Diagnostics info box
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.calloutBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DetailLine(
                label: 'Device Role',
                value: snap.deviceRole,
              ),
              _DetailLine(
                label: 'Device ID',
                value: snap.deviceId,
                monospace: true,
              ),
              _DetailLine(label: 'LAN IP', value: snap.lanIp),
              _DetailLine(
                label: 'Server Port',
                value: '$port (loopback ${AppConstants.defaultLoopbackPort})',
              ),
              _DetailLine(
                label: 'DB Size',
                value: formatBytes(snap.dbSizeBytes),
              ),
              _DetailLine(
                label: 'Blobs',
                value:
                    '${snap.blobStats.blobCount} files (${formatBytes(snap.blobStats.totalBytes)})',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Firewall helper
        Text(
          'Ubuntu Firewall (UFW) Command',
          style: NotionTheme.inter(
            size: 12.5,
            weight: FontWeight.w500,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: colors.calloutBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: SelectableText(
                  ufwCmd,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                ),
              ),
              IconButton(
                tooltip: 'Copy UFW command',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy_rounded, size: 15),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: ufwCmd));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('UFW command copied')),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Manual IP Override
        Text(
          'Manual IP Override',
          style: NotionTheme.inter(
            size: 12.5,
            weight: FontWeight.w500,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('diag_manual_ip_field'),
                controller: _manualIpController,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'e.g. 192.168.1.42',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(color: colors.borderStrong),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () async {
                await ref.read(vaultDaoProvider).setSetting(
                      SettingKey.manualIp,
                      _manualIpController.text.trim(),
                    );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Manual IP saved')),
                  );
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // Actions
        FilledButton.icon(
          key: const Key('export_vault_btn'),
          icon: const Icon(Icons.folder_copy_outlined, size: 17),
          label: const Text('Export Backup to Folder'),
          onPressed: _busy ? null : _exportBackup,
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const Key('run_blob_gc_btn'),
          icon: const Icon(Icons.cleaning_services_outlined, size: 16),
          label: const Text('Run Blob Garbage Collection'),
          onPressed: _busy ? null : _runBlobGc,
        ),

        if (_statusMessage != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: colors.calloutBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: colors.border),
            ),
            child: Text(
              _statusMessage!,
              style: NotionTheme.inter(
                size: 12.5,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _DetailLine extends StatelessWidget {
  final String label;
  final String value;
  final bool monospace;

  const _DetailLine({
    required this.label,
    required this.value,
    this.monospace = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: NotionTheme.inter(
                size: 12,
                weight: FontWeight.w500,
                color: colors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: monospace ? 'monospace' : NotionTheme.fontFamily,
                fontSize: 12,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
