#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

mkdir -p "${HOME}/.local/bin" "${HOME}/.config/restic" "${HOME}/.config/systemd/user"
chmod 700 "${HOME}/.config/restic"

chmod 700 "${SCRIPT_DIR}/restic-sync" "${SCRIPT_DIR}/backup-sync-gdrive.sh" "${SCRIPT_DIR}/install.sh"

ln -sfn "${SCRIPT_DIR}/restic-sync" "${HOME}/.local/bin/restic-sync"
ln -sfn "${SCRIPT_DIR}/backup-sync-gdrive.sh" "${HOME}/.local/bin/backup-sync-gdrive.sh"
ln -sfn "${SCRIPT_DIR}/sync-gdrive.excludes" "${HOME}/.config/restic/sync-gdrive.excludes"

if [[ ! -f "${HOME}/.config/restic/gdrive-backup.env" ]]; then
  install -m 600 "${SCRIPT_DIR}/config.env.example" "${HOME}/.config/restic/gdrive-backup.env"
  echo "Created ${HOME}/.config/restic/gdrive-backup.env from config.env.example — edit it to match your paths."
fi

install -m 644 "${SCRIPT_DIR}/systemd/restic-sync-gdrive.service" "${HOME}/.config/systemd/user/restic-sync-gdrive.service"
install -m 644 "${SCRIPT_DIR}/systemd/restic-sync-gdrive.timer" "${HOME}/.config/systemd/user/restic-sync-gdrive.timer"

if [[ ! -f "${HOME}/.config/restic/sync-gdrive.password" ]]; then
  echo "NOTE: ${HOME}/.config/restic/sync-gdrive.password does not exist yet."
  echo "Create it with a strong passphrase, e.g.:"
  echo "  openssl rand -base64 24 > ~/.config/restic/sync-gdrive.password && chmod 600 ~/.config/restic/sync-gdrive.password"
fi

systemctl --user daemon-reload
systemctl --user enable --now restic-sync-gdrive.timer

echo "Installed scripts and enabled restic-sync-gdrive.timer successfully."
