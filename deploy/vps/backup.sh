#!/usr/bin/env bash
# Daily backup of trade DB + non-secret config. Usage: backup.sh [freqtrade_dir] [dest_dir]
set -euo pipefail
SRC="${1:-$HOME/freqtrade}"; DEST="${2:-$HOME/backups}"
STAMP="$(date +%Y%m%d-%H%M%S)"; mkdir -p "$DEST"
# sqlite3 .backup gives a consistent copy while the bot is running
sqlite3 "$SRC/user_data/tradesv3.sqlite" ".backup '$DEST/tradesv3-$STAMP.sqlite'"
cp "$SRC/user_data/config.json" "$DEST/config-$STAMP.json"   # never copy config-private.json
find "$DEST" -type f -mtime +30 -delete
echo "backup ok: $DEST/tradesv3-$STAMP.sqlite"
