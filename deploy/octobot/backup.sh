#!/usr/bin/env bash
# Daily backup of OctoBot's user/ dir (config with ENCRYPTED exchange keys, profiles, trade history).
# Keep backups private: they contain your encrypted keys. Usage: backup.sh [octobot_dir] [dest_dir]
set -euo pipefail
SRC="${1:-$HOME/octobot}"; DEST="${2:-$HOME/backups}"
STAMP="$(date +%Y%m%d-%H%M%S)"; mkdir -p "$DEST"; chmod 700 "$DEST"
tar -czf "$DEST/octobot-user-$STAMP.tar.gz" -C "$SRC" user
find "$DEST" -name 'octobot-user-*.tar.gz' -mtime +30 -delete
echo "backup ok: $DEST/octobot-user-$STAMP.tar.gz"
