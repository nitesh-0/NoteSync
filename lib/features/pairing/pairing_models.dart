import 'dart:convert';
import 'dart:io';

import '../../core/constants.dart';

class InvalidPairingPayloadException implements Exception {
  final String message;
  InvalidPairingPayloadException(this.message);

  @override
  String toString() => 'InvalidPairingPayloadException: $message';
}

/// JSON payload encoded inside the Laptop's pairing QR code (and text fallback).
class PairingPayload {
  final String deviceId;
  final String name;
  final String token;
  final String certFingerprint;
  final String ip;
  final int port;

  const PairingPayload({
    required this.deviceId,
    required this.name,
    required this.token,
    required this.certFingerprint,
    required this.ip,
    required this.port,
  });

  Map<String, dynamic> toJson() => {
        'device_id': deviceId,
        'name': name,
        'token': token,
        'cert_fingerprint': certFingerprint.toLowerCase(),
        'ip': ip,
        'port': port,
      };

  String toJsonString() => jsonEncode(toJson());

  /// Strictly parses and validates untrusted QR / pasted pairing JSON.
  factory PairingPayload.parseJsonString(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw.trim());
    } catch (_) {
      throw InvalidPairingPayloadException('Pairing data is not valid JSON.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw InvalidPairingPayloadException(
        'Pairing payload must be a JSON object.',
      );
    }
    final map = decoded;

    String requireNonEmptyString(String key) {
      final value = map[key];
      if (value is! String || value.trim().isEmpty) {
        throw InvalidPairingPayloadException('Missing or invalid "$key".');
      }
      return value.trim();
    }

    final deviceId = requireNonEmptyString('device_id');
    final name = requireNonEmptyString('name');
    final token = requireNonEmptyString('token');
    final fingerprint =
        requireNonEmptyString('cert_fingerprint').toLowerCase();
    final ip = requireNonEmptyString('ip');
    final rawPort = map['port'];

    if (!RegExp(r'^[0-9a-fA-F]{32,}$').hasMatch(token)) {
      throw InvalidPairingPayloadException(
        'Token must be a hex string of at least 32 characters.',
      );
    }
    if (!AppConstants.sha256HexPattern.hasMatch(fingerprint)) {
      throw InvalidPairingPayloadException(
        'Certificate fingerprint must be a 64-character SHA-256 hex digest.',
      );
    }
    if (rawPort is! int || rawPort < 1 || rawPort > 65535) {
      throw InvalidPairingPayloadException('Port must be between 1 and 65535.');
    }

    return PairingPayload(
      deviceId: deviceId,
      name: name,
      token: token.toLowerCase(),
      certFingerprint: fingerprint,
      ip: ip,
      port: rawPort,
    );
  }
}

/// Filters out loopback and common virtual/container interface names when
/// selecting a LAN IP address to advertise inside the QR code.
bool isLikelyLanInterfaceName(String interfaceName) {
  final lower = interfaceName.toLowerCase();
  if (lower == 'lo' || lower.startsWith('lo')) return false;
  for (final prefix in [
    'docker',
    'veth',
    'virbr',
    'br-',
    'tun',
    'tap',
    'vmnet',
    'vboxnet',
    'flannel',
    'cni',
    'tailscale',
  ]) {
    if (lower.startsWith(prefix)) return false;
  }
  return true;
}

/// Returns candidate IPv4 LAN addresses sorted with likely Wi-Fi/Ethernet
/// interfaces first.
Future<List<String>> detectLanIps() async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    final preferred = <String>[];
    final fallback = <String>[];
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        if (addr.isLoopback || addr.isLinkLocal) continue;
        if (isLikelyLanInterfaceName(iface.name)) {
          preferred.add(addr.address);
        } else {
          fallback.add(addr.address);
        }
      }
    }
    return [...preferred, ...fallback];
  } catch (_) {
    return const [];
  }
}

Future<String> getPrimaryLanIp() async {
  final ips = await detectLanIps();
  return ips.isNotEmpty ? ips.first : '127.0.0.1';
}
