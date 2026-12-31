# NoteSync

An offline-first, private **notes, files, and local sync** app for **Linux** and **Android** — built with **Flutter**.

Your notes, images, and PDFs live directly on your own devices and sync over **direct local HTTPS** on your Wi-Fi or phone hotspot. There is **no cloud server, no account, no subscription, and no third-party telemetry**.

## Key Features

- **Notion-style free-form editor:** Single-line page titles, headings (`H1`–`H3`), bullet & numbered lists, callouts, dividers, soft text colors, inline images (independent 4-edge resize), inline file attachments, and nested sub-pages.
- **Built-in offline PDF viewer:** Opens PDFs right inside the app (`pdfrx`) with smooth scrolling, zoom controls, file info popup, and an open-externally option.
- **Direct LAN/Hotspot HTTPS sync:** Fast peer-to-peer sync between Linux and Android over your local network with zero cloud middleman.
- **3-way delete control:** Choose *Delete Here Only*, *Delete on Other Device Only*, or *Delete on Both*.
- **Content-addressed deduplication:** Identical files are stored once (by SHA-256) and never duplicated on re-import or sync.
- **Linux Temp Screenshots (RAM-only, PC-only):** Capture area or full-screen screenshots straight into RAM (`tmpfs`). They never sync to your phone, clear automatically on shutdown, and can be kept permanently in `~/Pictures/Screenshots/` with one click.
- **Persistent light & dark mode** and **zero-lock-in folder export**.

## Contents

- [1. Download & Install](#1-download--install)
- [2. Pair & Start Syncing](#2-pair--start-syncing)
- [3. Linux Temp Screenshots (Optional)](#3-linux-temp-screenshots-optional)
- [4. How Data Transfer Works](#4-how-data-transfer-works)
- [5. Security & Privacy](#5-security--privacy)
- [6. Storage & Deduplication](#6-storage--deduplication)
- [7. Where Your Data Lives](#7-where-your-data-lives)
- [8. Troubleshooting](#8-troubleshooting)
- [9. Build From Source](#9-build-from-source)

---

## 1. Download & Install

Download the latest installers from the **[Releases](https://github.com/nitesh-0/NoteSync/releases)** page.

### Linux (Ubuntu / Debian, x64)

```bash
sudo dpkg -i localvault_1.0.0_amd64.deb
```

- Installer size: **~14 MB** (~38 MB installed).
- Launch **NoteSync** from your app menu, or run `localvault` in a terminal.
- Updates install in place with the same `dpkg -i` command — your existing notes and pairing are preserved.

### Android

1. Download `app-release.apk` (~96 MB) onto your phone.
2. Tap the file to install it (enable **Install unknown apps** for your browser or file manager if prompted).
3. Open **NoteSync**.

> **Note:** Internal package ID (`com.localvault.localvault`) and data directory (`localvault`) are intentionally retained so updates preserve existing user data.

---

## 2. Pair & Start Syncing

### Step 1: Put both devices on the same network
Connect your Linux laptop and Android phone to the **same Wi-Fi network** (or turn on your phone's hotspot and connect your laptop to it).

*(If you run a firewall on Linux such as `ufw`, allow TCP port `8080` on your local network:)*
```bash
sudo ufw allow 8080/tcp
```

### Step 2: Open pairing on Linux
1. Open **NoteSync** on your laptop.
2. Click **Settings** (bottom of the left sidebar).
3. On the **Pairing** tab, leave the **QR code** open.

### Step 3: Scan from Android
1. Open **NoteSync** on your phone.
2. Tap **Menu → Settings → Pairing**.
3. Tap **Scan Laptop QR Code** and point your camera at the laptop's screen.
4. NoteSync saves the pinned TLS certificate fingerprint and auth token, then immediately verifies the encrypted HTTPS connection.

Once paired, the laptop's top navbar displays the connected device count (hover or tap it to see your phone's name).

### Step 4: How syncing runs day to day
- **Automatic on edits:** Edits trigger a debounced sync after **2 seconds**.
- **Automatic foreground sync on Android:** While open, the phone polls the laptop every **4 seconds**.
- **Manual sync:** Tap the **Refresh** (`↻`) button in the top navbar on either device anytime.
- **Pause/resume:** Toggle the **Sync switch** in the top navbar to pause sync temporarily.
- **Optional background sync (Android):** Enable **Periodic background sync (15 min)** in **Settings → Pairing** to sync periodically via Android WorkManager on Wi-Fi.
- **If mDNS is blocked:** Enter your laptop's LAN IP (shown in **Settings → Diagnostics & Backup**) into **Manual Laptop IP Fallback** on your phone and tap **Save**.

---

## 3. Linux Temp Screenshots (Optional)

Temp screenshots let you take quick throwaway screenshots on Linux **without cluttering `~/Pictures/Screenshots/`**:

- Stored strictly in RAM (`$XDG_RUNTIME_DIR/localvault_temp_shots`, `0700`/`0600` permissions).
- **PC-only** — never synced to your phone.
- **Auto-cleared on shutdown** when the RAM `tmpfs` clears.
- **One-click keep:** Hover any thumbnail in **NoteSync → Temp screenshots** and click the bookmark icon (**Keep permanently**) to move it into `~/Pictures/Screenshots/`.
- **Toggle on/off anytime:** Use the switch in the **Temp Screenshots** window header or in **Settings → Diagnostics & Backup**.

### Shortcut Setup

The Linux `.deb` **already bundles** the capture helper scripts and installs two commands for you:

- `/usr/local/bin/notesync-shot` *(area screenshot)*
- `/usr/local/bin/notesync-shot-full` *(full-screen screenshot)*

Bind them in **Settings → Keyboard → View and Customize Shortcuts → Custom Shortcuts**:

| Action | Suggested Shortcut | Command |
| --- | --- | --- |
| Temp area screenshot | `Super + Print` | `notesync-shot` |
| Temp full-screen | `Ctrl + F12` | `notesync-shot-full` |

1. **Close the Settings window** (shortcuts won't fire cleanly while capturing inside the Settings dialog).
2. Press your shortcut once. *(On Wayland, the first full-screen capture prompts **"Allow Applications to Take Screenshots?"** — click **Allow**.)*
3. Captured images are automatically copied to your clipboard **and** appear inside **NoteSync → Temp screenshots**.

> **Dependencies:** Ubuntu desktop includes these by default. On minimal setups or X11, ensure the recommended packages are installed:
> ```bash
> sudo apt install python3 python3-dbus python3-gi wl-clipboard xclip libnotify-bin
> ```
> *(On X11 instead of Wayland, also install `gnome-screenshot` or `spectacle`.)*

---

## 4. How Data Transfer Works

NoteSync uses a **client–server model over your local network** — the Linux laptop runs an embedded HTTPS server (`shelf` / `shelf_router`), and the Android phone initiates sync connections directly to it.

```text
+-----------------------+       Local HTTPS (TLS)       +-----------------------+
|     Android Phone     |  <------------------------->  |     Linux Laptop      |
|  (Sync Client, 4s     |   Port 8080 (LAN / Hotspot)   |  (Embedded HTTPS      |
|   foreground poll)    |   Pinned cert + Bearer token  |   Server + Vault)     |
+-----------------------+                               +-----------------------+
```

### Sync Protocol Endpoints

| Method & Path | Purpose |
| --- | --- |
| `GET /health` | Reachability and sync-enabled check (returns `503` when sync is paused). |
| `POST /sync/manifest` | Exchanges item metadata (IDs, parent IDs, names, monotonic `version`, `blob_hash`, `sync_scope`, and device name) and determines what needs upload/download. |
| `POST /sync/commands` | Delivers and acknowledges queued 3-way delete / scope commands (`DELETE_LOCAL`, `SET_SCOPE_LOCAL_ONLY`). |
| `PUT /blobs/<sha256>` | Streams missing file/note content to the laptop into `staging/` before verification and atomic promotion. |
| `GET /blobs/<sha256>` | Streams missing file/note content to the phone. |
| `POST /local/import-screenshot` | Bound strictly to **`127.0.0.1:8081` (loopback only)** for local Linux screenshot imports; unreachable from other devices. |

### Conflict Handling & 3-Way Deletes

- Every note, folder, and file has a monotonic integer **`version`**.
- Sync operates directly on `metadata.sqlite` + content-addressed `blobs/`. Unchanged pages never bump `version`.
- Deleting an item gives you three explicit choices:
  1. **Delete Here Only:** Removes it on this device and marks it local-only on the other device (`SET_SCOPE_LOCAL_ONLY`).
  2. **Delete on Other Device Only:** Keeps your copy locally (scoped to this device) and queues `DELETE_LOCAL` for the other device.
  3. **Delete on Both:** Deletes it locally and queues `DELETE_LOCAL` for the peer.
- Queued commands persist in `command_queue` and are delivered on the next sync even if the other device is currently offline.

---

## 5. Security & Privacy

- **Zero cloud, zero accounts:** All data stays inside your devices and moves strictly across your LAN or hotspot.
- **Self-signed TLS with certificate pinning:** During first launch, the laptop generates its own self-signed TLS certificate (`certs/`). Scanning the QR code pins the exact **DER SHA-256 certificate fingerprint** on the phone, blocking impersonation and MITM attacks on shared Wi-Fi.
- **256-bit Bearer token authentication:** Every sync and blob endpoint (except `/health`) requires the paired device's random Bearer token. You can rotate the token anytime from **Settings → Pairing → New Token**.
- **Strict input & path validation:**
  - Blob hashes must match lowercase 64-character SHA-256 hex (`^[0-9a-f]{64}$`).
  - Uploaded blobs are streamed into `staging/`, checked against the **512 MiB** size limit, SHA-256 verified, and only then moved atomically into `blobs/`.
  - Local screenshot imports verify the file resides inside the private RAM buffer (`0700`/`0600`), reject symlinks escaping the folder, and verify PNG magic bytes.
- **No unintended disk access:** NoteSync only reads/writes inside its own private storage folder (plus `~/Pictures/Screenshots/` only when you click **Keep permanently**, or a folder you pick during **Export Backup**).

---

## 6. Storage & Deduplication

NoteSync stores file contents in a **content-addressed blob store** (`blobs/`), named by the file's **SHA-256 hash**:

- **No duplicate storage:** Importing the exact same PDF or image twice (on the same page or across different pages) hashes to the same SHA-256 digest and stores **only one copy** in `blobs/`.
- **Fast, resumable-safe writes:** Incoming files stream to `staging/<name>.part`, are hash-verified, and are promoted atomically into `blobs/<sha256>`. Interrupted transfers never corrupt existing data.
- **Blob Garbage Collection:** Deleting files removes their metadata references immediately. Whenever you want to reclaim disk space from orphaned blobs, open **Settings → Diagnostics & Backup → Run Blob Garbage Collection** (safe check — skips while sync is active).
- **Zero lock-in backups:** Open **Settings → Diagnostics & Backup → Export Backup to Folder** to dump your entire non-deleted hierarchy as plain folders, Markdown notes, and original files.

---

## 7. Where Your Data Lives

| Platform | Location |
| --- | --- |
| **Linux** | `~/.local/share/com.localvault.localvault/localvault/` |
| **Android** | App-private storage (`/data/user/0/com.localvault.localvault/files/localvault/`) |

Inside `localvault/`:
- `metadata.sqlite` — Page hierarchy, titles, versions, sync state, and command queue
- `blobs/` — Content-addressed note bodies, images, PDFs, and attached files
- `certs/` — Device TLS certificate & private key *(never commit or share)*
- `staging/` — Temporary directory for in-flight atomic uploads

---

## 8. Troubleshooting

- **Phone cannot reach laptop:**
  - Confirm both devices are on the same Wi-Fi (disable router **AP/Client Isolation**, or use a phone hotspot).
  - Allow port `8080/tcp` in your Linux firewall (`sudo ufw allow 8080/tcp`).
  - Set the laptop's IP manually in **Settings → Pairing → Manual Laptop IP Fallback** on Android.
- **NoteSync says "Sync Paused":** Toggle the **Sync switch** in the top navbar back on.
- **Linux Temp Screenshot shortcut does nothing:**
  - Avoid `Alt + Print` (reserved by Linux kernel Magic SysRq) and `Fn + Print` (hardware-only). Use `Super + Print` (area) or `Ctrl + F12` (full-screen).
  - Close the GNOME Settings dialog before testing your shortcut.
  - Test the command directly in a terminal: `notesync-shot` or `notesync-shot-full`.

---

## 9. Build From Source

Prerequisites: **Flutter SDK** (`>= 3.14.4` Dart), Linux GTK build dependencies (for Linux `.deb`), and Android SDK/JDK (for Android `.apk`).

```bash
# 1. Install dependencies
flutter pub get

# 2. Run static analysis & tests
flutter analyze
flutter test

# 3. Build Linux release bundle + .deb installer
./scripts/build_linux.sh
# Output: build/dist/localvault_1.0.0_amd64.deb

# 4. Build Android release APK
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk
```

> **Android signing:** To build updates signed with your own release key, create `android/key.properties` pointing to your keystore (`.jks`). Keep `*.jks`, `*.keystore`, `android/key.properties`, and `certs/` **out of git** (already covered by `.gitignore`).
