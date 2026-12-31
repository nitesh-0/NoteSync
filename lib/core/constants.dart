/// Shared constants for LocalVault storage, schema enums, and sync protocol.
class AppConstants {
  AppConstants._();

  static const String appFolderName = 'localvault';
  static const String databaseFileName = 'metadata.sqlite';
  static const String certsDirName = 'certs';
  static const String blobsDirName = 'blobs';
  static const String stagingDirName = 'staging';

  static const int defaultServerPort = 8080;
  static const int defaultLoopbackPort = 8081;

  static const String mdnsServiceType = '_localvault._tcp';

  /// Strictly lowercase 64-char SHA-256 hex digest.
  static final RegExp sha256HexPattern = RegExp(r'^[0-9a-f]{64}$');

  /// Default maximum blob size accepted during streaming writes (512 MiB).
  static const int maxBlobSizeBytes = 512 * 1024 * 1024;
}

class ItemType {
  ItemType._();

  static const String folder = 'folder';
  static const String note = 'note';
  static const String file = 'file';

  static const Set<String> all = {folder, note, file};
}

class SyncScope {
  SyncScope._();

  static const String both = 'both';
  static const String laptopOnly = 'laptop_only';
  static const String phoneOnly = 'phone_only';

  static const Set<String> all = {both, laptopOnly, phoneOnly};
}

class CommandAction {
  CommandAction._();

  static const String deleteLocal = 'DELETE_LOCAL';
  static const String setScopeLocalOnly = 'SET_SCOPE_LOCAL_ONLY';

  static const Set<String> all = {deleteLocal, setScopeLocalOnly};
}

class CommandStatus {
  CommandStatus._();

  static const String pending = 'pending';
  static const String acked = 'acked';

  static const Set<String> all = {pending, acked};
}

class DeviceRole {
  DeviceRole._();

  static const String laptop = 'laptop';
  static const String phone = 'phone';

  static const Set<String> all = {laptop, phone};

  static String opposite(String role) => role == laptop ? phone : laptop;
}

class SettingKey {
  SettingKey._();

  static const String deviceId = 'device_id';
  static const String deviceRole = 'device_role';
  static const String syncEnabled = 'sync_enabled';
  static const String manualIp = 'manual_ip';
  static const String homePageId = 'home_page_id';
  static const String themeMode = 'theme_mode';
  static const String tempScreenshotsEnabled = 'temp_screenshots_enabled';
}

/// Shared deterministic ID for the root `Home` page so every fresh Laptop and
/// Android install edits and syncs the exact same `Home` record from day one.
const String kCanonicalHomePageId = '00000000-0000-4000-8000-000000000001';
