# Freqtrade VPS kit (Kraken spot, Tailscale)

Helper files for `docs/superpowers/plans/2026-12-18-freqtrade-vps-setup.md`.

| File | Use |
|------|-----|
| `harden.sh` | Task 1: run as root on a fresh Ubuntu VPS: `sudo ./harden.sh "$(cat ~/.ssh/id_ed25519.pub)"` |
| `kraken-spot.example.json` | Task 3: copy to `user_data/config.json`; set `stake_currency`, `stake_amount`, the tailnet name in `CORS_origins` |
| `private.example.json` | Task 3: copy to `user_data/config-private.json`, `chmod 600`, fill in secrets (`openssl rand -hex 32` for `jwt_secret_key`). Already git-ignored (`config*.json`). |
| `backup.sh` | Task 8: `0 3 * * * ~/freqtrade/deploy/vps/backup.sh` via `crontab -e` (needs `sudo apt install sqlite3`) |

Compose change (Task 3): add a second config file to `command:` in `docker-compose.yml`:

```
--config /freqtrade/user_data/config.json
--config /freqtrade/user_data/config-private.json
```

Checked here: shell syntax, JSON syntax, and the config against freqtrade's schema (only the
secrets, supplied by the private file, are missing). Not checked here (no Docker daemon, no exchange access):
anything that runs on the VPS.
