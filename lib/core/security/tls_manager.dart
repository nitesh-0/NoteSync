import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../constants.dart';

class ServerCertificateInfo {
  final File certFile;
  final File keyFile;
  final String fingerprintSha256;

  const ServerCertificateInfo({
    required this.certFile,
    required this.keyFile,
    required this.fingerprintSha256,
  });

  SecurityContext createServerSecurityContext() {
    return SecurityContext()
      ..useCertificateChain(certFile.path)
      ..usePrivateKey(keyFile.path);
  }
}

class TlsCertificateException implements Exception {
  final String message;
  TlsCertificateException(this.message);

  @override
  String toString() => 'TlsCertificateException: $message';
}

/// Manages the laptop's self-signed X.509 certificate and the phone's strict
/// SHA-256 certificate fingerprint pinning.
class TlsManager {
  TlsManager._();

  static const String certFileName = 'server_cert.pem';
  static const String keyFileName = 'server_key.pem';

  /// Generates a cryptographically secure 256-bit hex Bearer token.
  static String generateSharedToken() {
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    final buffer = StringBuffer();
    for (final b in bytes) {
      buffer.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Constant-time string comparison to avoid timing side-channels on tokens
  /// and certificate fingerprints.
  static bool constantTimeEquals(String a, String b) {
    final bytesA = utf8.encode(a);
    final bytesB = utf8.encode(b);
    if (bytesA.length != bytesB.length) return false;
    var diff = 0;
    for (var i = 0; i < bytesA.length; i++) {
      diff |= bytesA[i] ^ bytesB[i];
    }
    return diff == 0;
  }

  /// Computes the lowercase 64-hex SHA-256 fingerprint of raw DER certificate bytes.
  static String fingerprintFromDer(List<int> derBytes) {
    return sha256.convert(derBytes).toString();
  }

  /// Extracts DER bytes from a PEM-encoded X.509 certificate and returns its
  /// lowercase SHA-256 hex fingerprint (matching `X509Certificate.der`).
  static String computePemFingerprint(String pemContent) {
    final begin = '-----BEGIN CERTIFICATE-----';
    final end = '-----END CERTIFICATE-----';
    final startIdx = pemContent.indexOf(begin);
    final endIdx = pemContent.indexOf(end);
    if (startIdx == -1 || endIdx == -1 || endIdx <= startIdx) {
      throw TlsCertificateException('Invalid PEM certificate format.');
    }
    final base64Body = pemContent
        .substring(startIdx + begin.length, endIdx)
        .replaceAll(RegExp(r'\s+'), '');
    final derBytes = base64.decode(base64Body);
    return fingerprintFromDer(derBytes);
  }

  /// Ensures `certs/server_cert.pem` and `certs/server_key.pem` exist inside
  /// [certsDir] with restrictive permissions (`0700` dir, `0600` private key).
  /// Generates a 10-year RSA-2048 self-signed cert via `openssl` on first run.
  static Future<ServerCertificateInfo> ensureServerCertificate(
    Directory certsDir,
  ) async {
    if (!await certsDir.exists()) {
      await certsDir.create(recursive: true);
    }
    await _chmod('700', certsDir.path);

    final certFile = File(p.join(certsDir.path, certFileName));
    final keyFile = File(p.join(certsDir.path, keyFileName));

    if (await certFile.exists() && await keyFile.exists()) {
      try {
        final pem = await certFile.readAsString();
        final fingerprint = computePemFingerprint(pem);
        await _chmod('600', keyFile.path);
        return ServerCertificateInfo(
          certFile: certFile,
          keyFile: keyFile,
          fingerprintSha256: fingerprint,
        );
      } catch (_) {
        // Regenerate if existing PEM is corrupt.
      }
    }

    final result = await Process.run(
      'openssl',
      [
        'req',
        '-x509',
        '-newkey',
        'rsa:2048',
        '-nodes',
        '-sha256',
        '-days',
        '3650',
        '-keyout',
        keyFile.path,
        '-out',
        certFile.path,
        '-subj',
        '/CN=localvault.local',
        '-addext',
        'subjectAltName=DNS:localvault.local,IP:127.0.0.1',
      ],
    );

    if (result.exitCode != 0) {
      throw TlsCertificateException(
        'openssl failed (exit ${result.exitCode}): ${result.stderr}',
      );
    }

    await _chmod('600', keyFile.path);
    await _chmod('644', certFile.path);

    final pem = await certFile.readAsString();
    final fingerprint = computePemFingerprint(pem);
    return ServerCertificateInfo(
      certFile: certFile,
      keyFile: keyFile,
      fingerprintSha256: fingerprint,
    );
  }

  /// Creates an `HttpClient` that does NOT trust system CAs and accepts a peer
  /// certificate **only** if its SHA-256 DER fingerprint matches
  /// [expectedFingerprint] using constant-time comparison.
  static HttpClient createPinnedHttpClient(
    String expectedFingerprint, {
    Duration connectionTimeout = const Duration(seconds: 6),
  }) {
    final normalized = expectedFingerprint.trim().toLowerCase();
    if (!AppConstants.sha256HexPattern.hasMatch(normalized)) {
      throw TlsCertificateException(
        'Expected certificate fingerprint must be a 64-char SHA-256 hex string.',
      );
    }

    final context = SecurityContext(withTrustedRoots: false);
    final client = HttpClient(context: context)
      ..connectionTimeout = connectionTimeout
      ..idleTimeout = const Duration(seconds: 15)
      ..badCertificateCallback = (X509Certificate cert, String host, int port) {
        final actual = fingerprintFromDer(cert.der);
        return constantTimeEquals(actual, normalized);
      };
    return client;
  }

  static Future<void> _chmod(String mode, String path) async {
    if (!Platform.isLinux && !Platform.isMacOS) return;
    try {
      await Process.run('chmod', [mode, path]);
    } catch (_) {
      // Non-fatal on platforms without chmod.
    }
  }
}
