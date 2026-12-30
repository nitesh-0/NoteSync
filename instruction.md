# LocalVault — End-to-End Low-Level Implementation Plan

## 0. Agent Operating Protocol (STRICT — READ FIRST)

You are building **LocalVault**, an offline-first, cross-platform (Linux Desktop + Android) note-taking, file-syncing, and ephemeral-screenshot application using **Flutter (Dart)**.

### Mandatory Execution Rules
1. **One Phase at a Time (Hard Gate):** You MUST implement **only one phase at a time**, starting from Phase 1. Do **NOT** begin the next phase until the user explicitly replies with approval (e.g., `"approved"`, `"proceed"`, `"next"`).
2. **No Scope Drift:** Follow the architecture, schema, and protocol in this document strictly. Do **not** introduce cloud services, Firebase, WebSockets, or third-party sync backends. All device-to-device sync MUST use **pure HTTP over local LAN/Hotspot**.
3. **Verify Before Reporting:** Before ending any phase, run `flutter analyze` and `flutter test` (plus build checks where specified) and fix all errors or warnings.
4. **Mandatory Phase Handoff Report:** At the end of every phase, STOP and output a structured report with these exact sections:
   - **Phase Completed:** `<Phase Number & Title>`
   - **What Changed:** Bulleted list of created/modified files and key classes/functions added.
   - **Automated Checks:** Exact commands run (`flutter analyze`, `flutter test`, etc.) and their pass/fail output summary.
   - **How to Verify:**
     - Exact terminal commands to run the app or tests.
     - **UI Verification Steps (if applicable):** Exact screen-by-screen navigation path (what to click/tap, what to type, and the exact expected visual state).
   - **Waiting for Approval:** Explicitly ask the user to confirm before proceeding to the next phase.

---

## 1. Architecture & Technical Specification

### 1.1 Tech Stack & Dependencies
- **Framework:** Flutter (targets: `linux`, `android`)
- **State Management:** `flutter_riverpod`
- **Local Database:** `drift` + `drift_flutter` + `drift_dev` + `build_runner` *(Do NOT add `sqlite3_flutter_libs`; modern `drift_flutter` / `sqlite3` 3.x handles native libraries directly).*
- **Local HTTP Server (Laptop):** `shelf`, `shelf_router`
- **mDNS Discovery:** `bonsoir` (`^7.x`) — use `await broadcast.initialize()` and resolve peers via `service.hostAddresses` with `Uri(scheme: 'https', host: address, port: port)` (do not assume IPv4-only strings or `.local` hostname resolution).
- **Networking / TLS:** `dart:io` `HttpClient` (for strict certificate fingerprint pinning) + `http` / `shelf`.
- **Utilities:** `uuid`, `crypto` (SHA-256), `path`, `path_provider`, `file_picker`, `qr_flutter`, `mobile_scanner`, `flutter_markdown`, `open_filex`, `workmanager` (Android optional periodic sync).

### 1.2 Private Storage Layout (Identical on Linux & Android)
Inside `getApplicationSupportDirectory()/localvault/`:
```text
localvault/
├── metadata.sqlite        # Drift SQLite database
├── certs/                 # Laptop only: server_cert.pem, server_key.pem
├── blobs/                 # Content-addressed files named by SHA-256 hex digest
│   └── <sha256_hex>       # Raw note UTF-8 text, images, PDFs, or arbitrary files
└── staging/               # Temporary <uuid>.part files during HTTP upload/download
```

### 1.3 SQLite Schema (Drift)
All entities are identified by immutable **UUIDv4 (`id`)**, never by filesystem path. Sync conflict detection uses **monotonic `version` integers + SHA-256 `blob_hash`**, never wall-clock timestamps.

```sql
CREATE TABLE items (
    id TEXT PRIMARY KEY,              -- UUIDv4
    parent_id TEXT,                   -- NULL for root, else parent folder UUID
    type TEXT NOT NULL,               -- 'folder' | 'note' | 'file'
    name TEXT NOT NULL,               -- Display name (e.g., 'System Design.md')
    mime_type TEXT,                   -- 'text/markdown', 'image/png', 'application/pdf', etc.
    blob_hash TEXT,                   -- SHA-256 hex digest in blobs/ (NULL for folders)
    size_bytes INTEGER NOT NULL DEFAULT 0,
    sync_scope TEXT NOT NULL DEFAULT 'both', -- 'both' | 'laptop_only' | 'phone_only'
    version INTEGER NOT NULL DEFAULT 1,      -- Monotonic local edit counter
    last_synced_version INTEGER NOT NULL DEFAULT 0,
    is_deleted INTEGER NOT NULL DEFAULT 0,   -- Soft-delete tombstone (0 or 1)
    updated_at INTEGER NOT NULL              -- Unix epoch ms (UI display only)
);

CREATE TABLE command_queue (
    cmd_id TEXT PRIMARY KEY,          -- UUIDv4
    action TEXT NOT NULL,             -- 'DELETE_LOCAL' | 'SET_SCOPE_LOCAL_ONLY'
    item_id TEXT NOT NULL,
    target_device TEXT NOT NULL,      -- 'laptop' | 'phone'
    status TEXT NOT NULL DEFAULT 'pending', -- 'pending' | 'acked'
    created_at INTEGER NOT NULL
);

CREATE TABLE peer_config (
    peer_device_id TEXT PRIMARY KEY,
    peer_name TEXT NOT NULL,
    shared_token TEXT NOT NULL,       -- 256-bit hex Bearer token
    cert_fingerprint TEXT NOT NULL,   -- SHA-256 fingerprint of laptop TLS cert
    last_known_ip TEXT,
    port INTEGER NOT NULL DEFAULT 8080,
    last_sync_at INTEGER
);

CREATE TABLE app_settings (
    key TEXT PRIMARY KEY,             -- 'device_id', 'device_role', 'sync_enabled', 'manual_ip'
    value TEXT NOT NULL
);
```

### 1.4 Project Directory Structure
```text
lib/
├── main.dart
├── core/
│   ├── constants.dart
│   ├── storage/
│   │   ├── app_database.dart         # Drift tables & DAOs
│   │   └── blob_storage.dart         # SHA-256 content-addressed file & staging manager
│   └── security/
│       └── tls_manager.dart          # Self-signed cert generation & fingerprint pinning
├── features/
│   ├── vault/                        # Folder tree, Markdown editor, file import, preview
│   ├── delete_flow/                  # 3-way delete dialog, scope transitions, queue inspector
│   ├── pairing/                      # QR generator (Linux) & QR scanner (Android)
│   ├── sync/
│   │   ├── laptop_server.dart        # Shelf HTTPS server + /local/import-screenshot
│   │   ├── mdns_service.dart         # Bonsoir broadcast/discovery + Android MulticastLock
│   │   ├── sync_client.dart          # Phone HTTP client (Health -> Commands -> Manifest -> Blobs)
│   │   └── sync_diff.dart            # Pure Dart diff & conflict copy logic
│   ├── screenshots/                  # Linux-only Temp Screenshots drawer
│   └── export/                       # Vault-to-OS-folder exporter
scripts/
└── ubuntu/
    ├── capture_ephemeral.sh
    └── ephemeral-screenshot-cleanup.service / .timer
test/
```

---

## 2. Phased Implementation Plan

### Phase 1: Project Scaffolding, Storage Layer & Drift Schema
**Objective:** Initialize the Flutter app for Linux and Android, implement the complete SQLite schema, and build the SHA-256 blob storage engine with unit tests.

**Tasks:**
1. Create Flutter project (`localvault`) with `linux` and `android` enabled.
2. Add core dependencies to `pubspec.yaml` (`flutter_riverpod`, `drift`, `drift_flutter`, `path_provider`, `path`, `uuid`, `crypto`, plus `build_runner` & `drift_dev`).
3. Implement `AppDatabase` in `lib/core/storage/app_database.dart` matching Section 1.3 (`items`, `command_queue`, `peer_config`, `app_settings`).
4. Implement `VaultDao` with methods for:
   - Creating/renaming/moving folders, notes, and files (auto-incrementing `version` on every mutation).
   - Fetching folder tree children by `parent_id` (excluding `is_deleted == 1`).
   - Reading/writing `app_settings` (auto-generate persistent `device_id` UUID and `device_role` = `'laptop'` on Linux or `'phone'` on Android on first launch; default `sync_enabled` = `'true'`).
5. Implement `BlobStorage` in `lib/core/storage/blob_storage.dart`:
   - `writeBytes(Uint8List)` / `writeStream(Stream<List<int>>)` -> writes to `staging/<uuid>.part`, computes SHA-256, atomically renames to `blobs/<hash>`, returns `(hash, sizeBytes)`.
   - `verifyAndPromotePart(File partFile, String expectedHash)` -> deletes `.part` and throws if hash mismatches.
   - `readBlob(String hash)` and `garbageCollectUnreferencedBlobs(Set<String> activeHashes)`.
6. Write unit tests in `test/storage_test.dart` covering:
   - Nested folder creation & rename without breaking child `parent_id`.
   - Blob write, SHA-256 deduplication, and hash-mismatch rejection.

**Exit Criteria:** `flutter analyze` passes with 0 errors; `flutter test` passes all storage & DB unit tests. **STOP and deliver Phase 1 Handoff Report.**

---

### Phase 2: Offline-First Vault UI (Folder Tree, Note Editor & File Import)
**Objective:** Build the complete offline single-device Notion-like interface working smoothly on both Linux Desktop and Android.

**Tasks:**
1. Build responsive app shell:
   - **Linux Desktop:** Split-pane layout (left collapsible folder tree sidebar, right workspace editor/viewer).
   - **Android:** Navigation drawer for folder tree + full-screen workspace.
2. Build persistent **Top App Bar** containing:
   - Current folder/item breadcrumb.
   - **Top-Level Sync Toggle** (`Switch` bound to `app_settings['sync_enabled']`) + Sync status pill (`Synced` / `Sync Paused` / `Offline`).
   - Manual **Sync Now** button (wired to a stub callback until Phase 5).
3. Implement **Nested Folder Tree**:
   - Create root folder, create nested subfolder, rename folder, move item to another folder.
   - Visual badges on each item indicating sync scope (`Synced` vs `Local Only`).
4. Implement **Note Editor**:
   - Clean, distraction-free plain/Markdown writing surface with a toggle between **Edit** and **Markdown Preview**.
   - Auto-save with 800ms debounce: writes UTF-8 text to `BlobStorage`, updates `blob_hash`, increments `version`, updates `updated_at`.
5. Implement **Import Files & Images**:
   - Button in any folder to import arbitrary files/images from anywhere on the OS using `file_picker`.
   - Copies imported file into `BlobStorage` and inserts a `type = 'file'` row with detected `mime_type`.
   - Clicking an image renders an inline full-resolution viewer; clicking a PDF/other file shows file metadata (name, size, SHA-256 short hash) and an **Open Externally** button (`open_filex`).

**Exit Criteria:** App launches cleanly on Linux (`flutter run -d linux`). User can create nested folders, write/edit/preview notes, import images/PDFs, restart the app, and see all data persisted. **STOP and deliver Phase 2 Handoff Report with exact UI navigation steps.**

---

### Phase 3: Asymmetric 3-Way Delete & Persistent Command Queue
**Objective:** Implement the exact 3-way delete semantics and local command queue so offline deletions never cause re-sync loops.

**Tasks:**
1. Build `DeleteFlowService` (`lib/features/delete_flow/delete_flow_service.dart`) handling all 3 options for any note, file, or folder (with recursive traversal for folders):
   - **Option 1: Delete Here Only**
     - Soft-deletes item locally (`is_deleted = 1`), sets `sync_scope` to the *other* device only, and enqueues `SET_SCOPE_LOCAL_ONLY` targeting the other device (so the other device keeps its copy and stops trying to re-upload it).
   - **Option 2: Delete on Other Device Only** (e.g., on phone: *"Delete from Laptop, Keep on Phone"*)
     - Keeps local copy intact.
     - Sets local `sync_scope` to `'phone_only'` (if on phone) or `'laptop_only'` (if on laptop) so future local edits never re-upload it.
     - Inserts `DELETE_LOCAL` command into `command_queue` with `target_device` = other device, `status = 'pending'`.
   - **Option 3: Delete on Both Devices**
     - Soft-deletes item locally (`is_deleted = 1`).
     - Inserts `DELETE_LOCAL` command into `command_queue` with `target_device` = other device, `status = 'pending'`.
2. Add **"Re-enable Sync"** action in the item context menu for any `laptop_only` or `phone_only` item (resets `sync_scope = 'both'` and increments `version`).
3. Build **3-Way Delete Confirmation Dialog** triggered from any folder, note, or file context menu.
4. Build a **Pending Sync Queue Inspector** modal (accessible from the Top Bar sync status pill) showing all `pending` and `acked` rows in `command_queue` for easy debugging and verification.
5. Write unit tests in `test/delete_flow_test.dart` covering all 3 delete modes (single item + nested folder cascade) and verifying `sync_scope` + `command_queue` rows.

**Exit Criteria:** All unit tests pass. User can trigger all 3 delete modes in the UI, verify scope badges update, and inspect queued commands in the Pending Sync Queue modal. **STOP and deliver Phase 3 Handoff Report.**

---

### Phase 4: Laptop Local HTTPS Server, TLS Pinning & QR Pairing
**Objective:** Stand up the encrypted local HTTP server on Linux and implement one-time QR code pairing between Linux and Android.

**Tasks:**
1. Implement `TlsManager` (`lib/core/security/tls_manager.dart`):
   - On Linux first launch, generate a self-signed X.509 certificate + private key (`certs/server_cert.pem`, `certs/server_key.pem`) valid for 10 years (using `openssl` CLI if available or pure Dart ASN.1/PointyCastle fallback) and compute its SHA-256 `cert_fingerprint`.
   - Build a helper `createPinnedHttpClient(String expectedFingerprint)` returning a `dart:io` `HttpClient` whose `badCertificateCallback` accepts the connection **only** when the peer certificate's SHA-256 matches `expectedFingerprint`.
2. Implement `LaptopServer` (`lib/features/sync/laptop_server.dart`) using `shelf` + `shelf_router`:
   - Binds HTTPS server on `0.0.0.0:8080` (configurable port).
   - Auth middleware requiring `Authorization: Bearer <shared_token>` on all `/sync/*` and `/blobs/*` routes.
   - `GET /health`: returns `200 {"device_id": "...", "sync_enabled": true}` when Top-Level Sync Toggle is ON, or `503 {"device_id": "...", "sync_enabled": false}` when OFF.
   - Stub `/sync/commands`, `/sync/manifest`, `PUT /blobs/<hash>`, `GET /blobs/<hash>` endpoints (full sync logic wired in Phase 5).
   - Also bind a loopback-only HTTP listener on `127.0.0.1:8081` for `/local/import-screenshot` (used in Phase 6).
3. Implement **Pairing UI**:
   - **Laptop (`Settings -> Pair Phone`):** Generates a 256-bit `shared_token`, displays a QR code (`qr_flutter`) containing JSON:
     `{"device_id": "...", "name": "...", "token": "...", "cert_fingerprint": "...", "ip": "<current_lan_ip>", "port": 8080}`
     plus a copyable text fallback.
   - **Android (`Settings -> Pair Laptop`):** Scans QR via `mobile_scanner` (plus manual JSON paste fallback), saves to `peer_config`, and immediately calls `GET /health` using `createPinnedHttpClient` to confirm trusted HTTPS connectivity.
4. Add Android permissions in `AndroidManifest.xml`: `INTERNET`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`, `CAMERA`.

**Exit Criteria:** Laptop starts HTTPS server on port 8080; `curl -k https://127.0.0.1:8080/health` returns JSON reflecting the Top-Level Sync Toggle; QR pairing screen renders and validates pinned TLS handshake. **STOP and deliver Phase 4 Handoff Report.**

---

### Phase 5: mDNS Discovery & Pure HTTP Two-Way Sync Engine
**Objective:** Implement zero-config local discovery and the full 3-step Pure HTTP sync protocol with conflict resolution and atomic blob transfers.

**Tasks:**
1. Implement `MdnsService` (`lib/features/sync/mdns_service.dart`) using `bonsoir`:
   - **Laptop:** Broadcasts `_localvault._tcp` on port `8080` with TXT attribute `device_id`.
   - **Android:** Acquires `WifiManager.MulticastLock` via a small Kotlin `MethodChannel` in `MainActivity.kt` right before discovery and releases it immediately after resolving or timing out (8s timeout).
   - Extracts resolved IP from `service.hostAddresses` and constructs `Uri(scheme: 'https', host: addr, port: port)`.
   - Falls back to `peer_config.last_known_ip` or `app_settings['manual_ip']` (editable in Settings) if mDNS is blocked (e.g., AP isolation or UFW).
2. Implement `SyncDiff` (`lib/features/sync/sync_diff.dart`) — pure Dart, 100% unit-tested:
   - Compares Phone manifest vs Laptop DB for items where `sync_scope == 'both'`.
   - Handles: new on phone (`to_upload`), new on laptop (`to_download`), single-side edit (`version > last_synced_version`), and **simultaneous offline edit conflict** (both sides modified since `last_synced_version` -> keep laptop copy, create new item `<name> (Phone Conflict YYYY-MM-DD)` preserving phone's content).
3. Complete the 4 HTTP endpoints on `LaptopServer` and the orchestrator in `SyncClient` (`lib/features/sync/sync_client.dart`) executing strictly in this order:
   - **Step 0 (Health):** `GET /health`. If `503`, abort cleanly and display `"Laptop sync is paused"`.
   - **Step 1 (Command Queue — MUST RUN FIRST):** `POST /sync/commands` sending phone's pending commands. Laptop applies each `DELETE_LOCAL` / `SET_SCOPE_LOCAL_ONLY` (recursively if folder), marks `acked`, returns `acked_cmd_ids` + laptop's own pending commands for phone. Phone applies laptop's commands and ACKs them.
   - **Step 2 (Manifest Diff):** `POST /sync/manifest`. Exchange metadata diffs and apply metadata updates/conflict copies.
   - **Step 3 (Blobs):** `PUT /blobs/<hash>` for missing laptop blobs; `GET /blobs/<hash>` for missing phone blobs. Stream to `staging/<uuid>.part`, verify SHA-256, atomically move to `blobs/<hash>`. Update `last_synced_version = version` on both sides.
4. Wire sync triggers on Android:
   - On app foreground/open (if `sync_enabled == true`).
   - On manual **Sync Now** tap.
   - Debounced (3s) after saving a note, importing a file, or queuing a 3-way delete.
   - Optional periodic background sync via `workmanager` (15-minute minimum interval, toggleable in Settings).
5. Write comprehensive integration tests in `test/sync_engine_test.dart` spinning up a real local `LaptopServer` against a `SyncClient` with two separate in-memory Drift databases covering:
   - Two-way note & file sync.
   - Offline "Delete from Laptop Only" followed by editing on phone (confirming NO re-sync loop).
   - Simultaneous edit conflict copy creation.
   - Sync Toggle OFF returning `503` without mutating state.

**Exit Criteria:** All sync integration tests pass. End-to-end sync works between Linux app and Android device over local Wi-Fi or offline hotspot. **STOP and deliver Phase 5 Handoff Report.**

---

### Phase 6: Ubuntu Ephemeral Screenshots Module & In-App Temp Drawer
**Objective:** Implement default temporary screenshots on Ubuntu that auto-delete on shutdown/after 24h, with one-click promotion to Permanent or Synced to Phone.

**Tasks:**
1. Create `scripts/ubuntu/capture_ephemeral.sh`:
   - Ensures `/tmp/ephemeral_screenshots/` exists (`mkdir -p`).
   - Captures interactive area screenshot to `/tmp/ephemeral_screenshots/shot_$(date +%Y%m%d_%H%M%S).png` using `gnome-screenshot -a -f` (with fallback to `spectacle` or `grim`+`slurp` on Wayland).
   - Copies image to system clipboard (`wl-copy --type image/png` on Wayland, `xclip -selection clipboard -t image/png -i` on X11) so user can immediately paste into an LLM.
   - Fires `notify-send` with interactive actions (`--action="keep=Keep Permanently"` and `--action="sync=Save & Sync to Phone"`):
     - `keep`: moves file to `~/Pictures/Screenshots/`.
     - `sync`: `curl -s -X POST http://127.0.0.1:8081/local/import-screenshot -H "Content-Type: application/json" -d '{"path": "..."}'` which imports the PNG into a `/Screenshots` folder in LocalVault (`sync_scope = 'both'`).
2. Create `scripts/ubuntu/ephemeral-screenshot-cleanup.service` and `.timer` (user-level `systemd` unit) that deletes files in `/tmp/ephemeral_screenshots/` older than 24 hours (covers laptop suspend workflows) + an install helper script `scripts/ubuntu/install_screenshot_tools.sh`.
3. Implement `POST /local/import-screenshot` in `LaptopServer` (loopback `127.0.0.1:8081` only).
4. Add a **Linux-only "Temp Screenshots" Drawer/Tab** in the desktop UI:
   - Lists all images currently in `/tmp/ephemeral_screenshots/` with thumbnails.
   - Provides one-click **Keep Permanently**, **Save & Sync to Phone**, and **Delete Now** buttons (safety net if the user misses the desktop notification).

**Exit Criteria:** Running `capture_ephemeral.sh` saves to `/tmp/ephemeral_screenshots/`, copies to clipboard, shows interactive notification, and both notification actions + the in-app Temp Screenshots drawer work end-to-end. **STOP and deliver Phase 6 Handoff Report.**

---

### Phase 7: Vault Exporter, Hardening & Production Packaging
**Objective:** Add zero-lock-in folder export, firewall/setup helpers, and production release builds for Linux and Android.

**Tasks:**
1. Implement **Export Vault to Folder** (`Settings -> Export Backup`):
   - Prompts user for a destination OS directory and writes the entire non-deleted hierarchy as real nested folders, `.md` files, and raw imported files/images.
2. Add **Settings & Diagnostics Screen**:
   - Displays Device ID, current LAN IP, Laptop Server port, UFW setup command (`sudo ufw allow 8080/tcp`), Manual IP override field, Storage stats (DB size + blob count), and a "Run Blob Garbage Collection" button.
3. Add build & packaging scripts:
   - `scripts/build_linux.sh`: runs `flutter build linux --release` and packages a `.deb` (or `.AppImage`) + `.desktop` launcher entry.
   - `scripts/build_android.sh`: documents/automates signed release `.apk` build (`flutter build apk --release`) using a persistent `android/key.properties` keystore so future `adb install -r` updates preserve user data.
4. Run full regression suite (`flutter analyze`, `flutter test`, Linux release build, Android release APK build).

**Exit Criteria:** Both Linux release bundle and signed Android release APK compile cleanly; Export Backup accurately reconstructs the folder hierarchy on disk. **STOP and deliver Final Phase 7 Handoff Report.**