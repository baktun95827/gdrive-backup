#!/usr/bin/env bash
set -euo pipefail

CONFIG_FILE="${GDRIVE_BACKUP_ENV:-${HOME}/.config/restic/gdrive-backup.env}"
if [[ -f "${CONFIG_FILE}" ]]; then
  # shellcheck disable=SC1090
  source "${CONFIG_FILE}"
fi

export PATH="${HOME}/.local/bin:${PATH}"

SOURCE_DIR="${BACKUP_SOURCE_DIR:-${HOME}/Dropbox/sync}"
EXCLUDES_FILE="${RESTIC_EXCLUDES_FILE:-${HOME}/.config/restic/sync-gdrive.excludes}"
RESTIC_SYNC="${RESTIC_SYNC_BIN:-$(command -v restic-sync)}"
RCLONE_BIN="${RCLONE_BIN:-$(command -v rclone)}"
RCLONE_REMOTE="${RCLONE_REMOTE:-gdrive:}"
RESTIC_TAG="${RESTIC_TAG:-gdrive-backup}"
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/restic-sync-gdrive.lock"

KEEP_DAILY="${KEEP_DAILY:-30}"
KEEP_WEEKLY="${KEEP_WEEKLY:-12}"
KEEP_MONTHLY="${KEEP_MONTHLY:-12}"
PRUNE_DAY="${PRUNE_DAY:-01}"
PRUNE_MAX_UNUSED="${PRUNE_MAX_UNUSED:-10%}"
PRUNE_MAX_REPACK_SIZE="${PRUNE_MAX_REPACK_SIZE:-1G}"

ENABLE_CLASH_SYNC="${ENABLE_CLASH_SYNC:-false}"
CLASH_SRC="${CLASH_CONFIG_SRC:-${HOME}/.config/mihomo-party}"
CLASH_DST="${CLASH_CONFIG_DST:-${SOURCE_DIR}/clash-config/mihomo-party}"
CLASH_EXTRA_INCLUDES="${CLASH_EXTRA_INCLUDES:-}"

sync_clash_config() {
  if [[ "${ENABLE_CLASH_SYNC}" != "true" ]] && [[ "${1:-}" != "--force" ]]; then
    return 0
  fi

  if [[ -d "${CLASH_SRC}" ]]; then
    echo "[$(date --iso-8601=seconds)] Syncing Clash Party configs into ${CLASH_DST}..."
    mkdir -p "${CLASH_DST}"

    local -a rsync_args=(
      -a --delete --delete-excluded
      --exclude=.git/
      --exclude=*.log
      --include=/config.yaml
      --include=/mihomo.yaml
      --include=/override.yaml
      --include=/profile.yaml
      --include=/override/***
      --include=/profiles/***
      --include=/rules/***
      --include=/substore/***
      --include=/themes/***
    )

    if [[ -n "${CLASH_EXTRA_INCLUDES}" ]]; then
      local -a extra_patterns=()
      local pattern
      read -r -a extra_patterns <<< "${CLASH_EXTRA_INCLUDES}"
      for pattern in "${extra_patterns[@]}"; do
        rsync_args+=("--include=${pattern}")
      done
    fi

    rsync_args+=(--exclude=* "${CLASH_SRC}/" "${CLASH_DST}/")
    rsync "${rsync_args[@]}"
  fi
}

if [[ "${1:-}" == "--sync-clash-only" ]]; then
  sync_clash_config --force
  exit 0
fi

exec 9>"${LOCK_FILE}"
if ! flock -n 9; then
  echo "[$(date --iso-8601=seconds)] Another backup is already running; exiting."
  exit 0
fi

if [[ ! -d "${SOURCE_DIR}" ]] || [[ -z "$(ls -A "${SOURCE_DIR}")" ]]; then
  echo "[$(date --iso-8601=seconds)] ERROR: Source directory ${SOURCE_DIR} is missing or empty; aborting." >&2
  exit 1
fi

sync_clash_config

# Wait up to 2 minutes for network / TUN proxy + rclone route readiness
ready=0
for i in $(seq 1 12); do
  if "${RCLONE_BIN}" about "${RCLONE_REMOTE}" --timeout 10s --contimeout 8s --retries 1 --low-level-retries 1 >/dev/null 2>&1; then
    ready=1
    break
  fi
  echo "[$(date --iso-8601=seconds)] Waiting for Google Drive connectivity via rclone (${i}/12)..."
  sleep 10
done

if [[ "${ready}" -ne 1 ]]; then
  echo "[$(date --iso-8601=seconds)] ERROR: Cannot reach Google Drive via rclone after 120s; exiting for systemd retry." >&2
  exit 1
fi

echo "[$(date --iso-8601=seconds)] Cleaning any stale restic locks..."
"${RESTIC_SYNC}" unlock || true

echo "[$(date --iso-8601=seconds)] Starting restic backup of ${SOURCE_DIR}..."
"${RESTIC_SYNC}" backup \
  "${SOURCE_DIR}" \
  --exclude-file "${EXCLUDES_FILE}" \
  --tag "${RESTIC_TAG}" \
  --retry-lock 15m \
  --verbose

echo "[$(date --iso-8601=seconds)] Applying snapshot retention policy..."
if [[ "$(date +%d)" == "${PRUNE_DAY}" ]] || [[ "${1:-}" == "--prune" ]]; then
  "${RESTIC_SYNC}" forget \
    --tag "${RESTIC_TAG}" \
    --keep-daily "${KEEP_DAILY}" \
    --keep-weekly "${KEEP_WEEKLY}" \
    --keep-monthly "${KEEP_MONTHLY}" \
    --prune \
    --max-unused "${PRUNE_MAX_UNUSED}" \
    --max-repack-size "${PRUNE_MAX_REPACK_SIZE}"
else
  "${RESTIC_SYNC}" forget \
    --tag "${RESTIC_TAG}" \
    --keep-daily "${KEEP_DAILY}" \
    --keep-weekly "${KEEP_WEEKLY}" \
    --keep-monthly "${KEEP_MONTHLY}"
fi

echo "[$(date --iso-8601=seconds)] Backup finished successfully."
