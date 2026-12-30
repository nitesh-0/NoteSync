import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/services.dart';

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';

/// Zero-config mDNS discovery and broadcast using `bonsoir` (`^7.x`),
/// with Android `WifiManager.MulticastLock` management and IP fallbacks.
class MdnsService {
  static const MethodChannel _multicastChannel =
      MethodChannel('com.localvault/multicast');

  BonsoirBroadcast? _broadcast;

  /// Broadcasts `_localvault._tcp` on the local LAN (Linux laptop side).
  Future<void> startBroadcast({
    required String deviceId,
    int port = AppConstants.defaultServerPort,
    String? serviceName,
  }) async {
    await stopBroadcast();

    final service = BonsoirService(
      name: serviceName ?? 'LocalVault-${deviceId.substring(0, 6)}',
      type: AppConstants.mdnsServiceType,
      port: port,
      attributes: {'device_id': deviceId},
    );

    final broadcast = BonsoirBroadcast(service: service, printLogs: false);
    await broadcast.initialize();
    await broadcast.start();
    _broadcast = broadcast;
  }

  Future<void> stopBroadcast() async {
    final active = _broadcast;
    _broadcast = null;
    if (active != null) {
      try {
        await active.stop();
      } catch (_) {}
    }
  }

  /// Discovers the paired laptop over mDNS with an 8-second timeout.
  /// Always acquires and releases Android's `WifiManager.MulticastLock` cleanly.
  Future<Uri?> discoverPeer({
    required String expectedDeviceId,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    await _acquireMulticastLockIfAndroid();
    BonsoirDiscovery? discovery;
    StreamSubscription<BonsoirDiscoveryEvent>? sub;
    final completer = Completer<Uri?>();

    try {
      discovery = BonsoirDiscovery(
        type: AppConstants.mdnsServiceType,
        printLogs: false,
      );
      await discovery.initialize();

      sub = discovery.eventStream?.listen((event) {
        if (completer.isCompleted) return;
        if (event is BonsoirDiscoveryServiceFoundEvent) {
          discovery?.serviceResolver.resolveService(event.service);
        } else if (event is BonsoirDiscoveryServiceResolvedEvent) {
          final service = event.service;
          final attrId = service.attributes['device_id'];
          if (attrId != null &&
              attrId.isNotEmpty &&
              attrId != expectedDeviceId) {
            return;
          }
          final uri = buildUriFromHostAddresses(
            service.hostAddresses,
            service.port,
          );
          if (uri != null && !completer.isCompleted) {
            completer.complete(uri);
          }
        }
      });

      await discovery.start();
      return await completer.future.timeout(timeout, onTimeout: () => null);
    } catch (_) {
      return null;
    } finally {
      await sub?.cancel();
      if (discovery != null) {
        try {
          await discovery.stop();
        } catch (_) {}
      }
      await _releaseMulticastLockIfAndroid();
    }
  }

  /// Builds a safe HTTPS URI from Bonsoir `hostAddresses`, preferring non-link-
  /// local IPv4 addresses and cleanly handling IPv6 addresses.
  static Uri? buildUriFromHostAddresses(List<String> addresses, int port) {
    if (addresses.isEmpty || port < 1 || port > 65535) return null;

    String? pick;
    for (final raw in addresses) {
      final cleaned = raw.split('%').first.trim();
      final parsed = InternetAddress.tryParse(cleaned);
      if (parsed == null) continue;
      if (parsed.type == InternetAddressType.IPv4 && !parsed.isLinkLocal) {
        pick = parsed.address;
        break;
      }
      pick ??= parsed.address;
    }
    if (pick == null) return null;
    return Uri(scheme: 'https', host: pick, port: port);
  }

  /// Resolves the best target URI for the paired peer:
  /// 1. mDNS discovery (unless [skipMdns] is true)
  /// 2. `app_settings['manual_ip']` (if explicitly configured)
  /// 3. `peer_config.last_known_ip`
  Future<Uri?> resolvePeerUri({
    required PeerRecord peer,
    required VaultDao dao,
    bool skipMdns = false,
  }) async {
    if (!skipMdns) {
      final discovered = await discoverPeer(
        expectedDeviceId: peer.peerDeviceId,
      );
      if (discovered != null) return discovered;
    }

    final manualIp = (await dao.getSetting(SettingKey.manualIp))?.trim();
    if (manualIp != null && manualIp.isNotEmpty) {
      return Uri(scheme: 'https', host: manualIp, port: peer.port);
    }

    final lastKnown = peer.lastKnownIp?.trim();
    if (lastKnown != null && lastKnown.isNotEmpty) {
      return Uri(scheme: 'https', host: lastKnown, port: peer.port);
    }

    return null;
  }

  Future<void> _acquireMulticastLockIfAndroid() async {
    if (!Platform.isAndroid) return;
    try {
      await _multicastChannel.invokeMethod<bool>('acquireMulticastLock');
    } catch (_) {}
  }

  Future<void> _releaseMulticastLockIfAndroid() async {
    if (!Platform.isAndroid) return;
    try {
      await _multicastChannel.invokeMethod<bool>('releaseMulticastLock');
    } catch (_) {}
  }
}
