# gdrive-backup

Automated, high-throughput daily incremental backup of a local Linux directory (e.g. `~/Dropbox/sync`) to **Google Drive** using **`restic` + `rclone` + `systemd` user timers**, with optional **Clash Party (`mihomo-party`)** process-level routing to send only `rclone` upload traffic through low-multiplier (`0.3X`) proxy nodes.

## Why `restic` + `rclone` for Google Drive?

Google Drive API throttles file creation to ~2–3 files/second. Uploading 100k+ small files directly with `rclone sync` can take 15+ hours.

- **`restic --pack-size 64`**: packs tens of thousands of small files into 64 MiB pack files (turning 150k files into <1k Drive objects) so uploads saturate bandwidth.
- **Deduplication + zstd `auto` compression**: skips already-compressed media, compresses text/JSON/DBs, and completes daily incremental backups in ~1 minute.
- **Resilient `systemd` user timer**: runs daily with `Persistent=true` (catches up after sleep/shutdown) and `Restart=on-failure` (auto-retries if Wi-Fi/TUN proxy is still coming up after wake).
- **Isolated `0.3X` proxy routing** *(optional)*: routes only `PROCESS-NAME,rclone` to a `url-test` group of `[0.3X]` nodes without touching normal browsing, Google, or AI proxy groups.

---

## Repository Layout

```text
gdrive-backup/
├── README.md                           # Documentation
├── config.env.example                  # Local configuration template
├── restic-sync                         # Wrapper CLI around restic + tuned rclone backend
├── backup-sync-gdrive.sh               # Daily backup + retention script (flock, network wait, optional Clash config mirror)
├── sync-gdrive.excludes                # Default exclude patterns
├── install.sh                          # Symlinks scripts and installs systemd user units
├── clash/
│   └── rclone-backup-03x-override.js   # Optional Clash Party (mihomo-party) global JS override
└── systemd/
    ├── restic-sync-gdrive.service      # Oneshot-style exec service with failure auto-retry
    └── restic-sync-gdrive.timer        # Daily 03:30 timer with Persistent=true
```

---

## Quick Start

### 1. Install `rclone` and `restic`
Install recent versions of [`rclone`](https://rclone.org/downloads/) and [`restic`](https://github.com/restic/restic/releases) into `~/.local/bin/` (or via your package manager).

### 2. Authorize Google Drive in `rclone`
Creating your own free [Google Cloud OAuth Desktop Client ID](https://rclone.org/drive/#making-your-own-client-id) is strongly recommended to avoid public API rate limits (remember to set OAuth Audience publishing status to **In production** so tokens don't expire every 7 days):

```bash
rclone config create gdrive drive scope=drive \
  client_id=YOUR_CLIENT_ID \
  client_secret=YOUR_CLIENT_SECRET
```

### 3. Install scripts, local config, and systemd timer
```bash
./install.sh
```

Then edit `~/.config/restic/gdrive-backup.env` to set your `BACKUP_SOURCE_DIR`, `RESTIC_REPOSITORY`, and options, and create your repository password file:

```bash
openssl rand -base64 24 > ~/.config/restic/sync-gdrive.password
chmod 600 ~/.config/restic/sync-gdrive.password
```
> Keep a copy of `~/.config/restic/sync-gdrive.password` in your password manager — losing it makes the backup unrecoverable.

### 4. Initialize the repository and start the first backup
```bash
restic-sync init
systemctl --user start --no-block restic-sync-gdrive.service
```

### 5. *(Optional)* Route `rclone` through `0.3X` nodes in Clash Party (`mihomo-party`)
Add `clash/rclone-backup-03x-override.js` as a global local JS override in Clash Party (**Override → New Local JS Override → Enable Globally**). It creates:
- Top rule: `PROCESS-NAME,rclone,📦 Rclone Backup`
- Auto `url-test` group `📦 Rclone 0.3X 自动` across all nodes matching `0.3X` / `0.3倍`

---

## Everyday Operations

### Check status & logs
```bash
systemctl --user status restic-sync-gdrive.timer restic-sync-gdrive.service
journalctl --user -u restic-sync-gdrive.service -f
restic-sync snapshots
rclone size gdrive:Backups/sync-restic
```

### Run manually
```bash
systemctl --user start --no-block restic-sync-gdrive.service

# Sync Clash Party config snapshot only (if ENABLE_CLASH_SYNC=true)
backup-sync-gdrive.sh --sync-clash-only
```

### Pause & resume
```bash
# Stop only the current run (keep daily schedule)
systemctl --user stop restic-sync-gdrive.service

# Fully pause (stop current run + disable daily timer)
systemctl --user disable --now restic-sync-gdrive.timer
systemctl --user stop restic-sync-gdrive.service

# Re-enable daily timer
systemctl --user enable --now restic-sync-gdrive.timer
```

### Browse or restore backups
```bash
# Mount all historical snapshots read-only (Ctrl+C to unmount)
mkdir -p ~/mnt/sync-backup
restic-sync mount ~/mnt/sync-backup

# Restore a specific subfolder from the latest snapshot
restic-sync restore latest --target /tmp/restore --include "${HOME}/Dropbox/sync/notes"
```

---

## Recovery on a New Machine

1. Install `rclone` and `restic`.
2. Re-authorize `rclone` remote `gdrive`.
3. Recreate `~/.config/restic/sync-gdrive.password` (`chmod 600`) with your repository password.
4. Restore your files:
   ```bash
   restic -r rclone:gdrive:Backups/sync-restic \
     -p ~/.config/restic/sync-gdrive.password \
     restore latest --target /
   ```
5. Re-run `./install.sh` to restore symlinks and the daily timer.
