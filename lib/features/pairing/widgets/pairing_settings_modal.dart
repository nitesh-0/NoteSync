import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/constants.dart';
import '../../../core/utils/file_utils.dart';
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

class _SettingsPairingDialog extends ConsumerWidget {
  const _SettingsPairingDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.notion;
    final role = ref.watch(deviceRoleProvider).value ??
        (Platform.isLinux ? DeviceRole.laptop : DeviceRole.phone);
    final isLaptop = role == DeviceRole.laptop;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 12, 14),
              child: Row(
                children: [
                  Icon(
                    isLaptop ? Icons.qr_code_2_rounded : Icons.qr_code_scanner_rounded,
                    size: 21,
                    color: colors.textPrimary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isLaptop
                              ? 'Settings • Pair Phone'
                              : 'Settings • Pair Laptop',
                          style: NotionTheme.inter(
                            size: 17,
                            weight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          isLaptop
                              ? 'Scan this QR code from your Android device for pinned HTTPS sync.'
                              : 'Scan the QR code shown in LocalVault on your laptop.',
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
            Divider(color: colors.border, height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: isLaptop
                    ? const _LaptopPairPhoneView()
                    : const _PhonePairLaptopView(),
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
  bool _scanning = false;
  bool _busy = false;
  HealthProbeResult? _probeResult;
  String? _error;

  @override
  void dispose() {
    _jsonController.dispose();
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
