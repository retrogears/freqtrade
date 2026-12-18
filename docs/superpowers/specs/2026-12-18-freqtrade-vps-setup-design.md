# Freqtrade on a VPS (Kraken spot) — setup design

Date: 2026-12-18 · Status: awaiting approval

## Intent and why
Run freqtrade 24/7 on a rented VPS, trading **Kraken spot**, starting in
dry-run and moving to small live trading only after evidence. Remote access to
FreqUI/REST API goes through Cloudflare (Tunnel + Access), so the bot is never
exposed on a public port. The bot holds exchange keys, so security outweighs
convenience.

## Goals
- Reproducible, dockerised install using the repo's `docker-compose.yml`
  (`freqtradeorg/freqtrade:stable`, API bound to `127.0.0.1:8080`).
- Remote monitoring: FreqUI via Cloudflare Tunnel behind Cloudflare Access; Telegram for alerts.
- A staged path: backtest -> dry-run (1-2 weeks) -> small live stake.
- Survives reboots and bot/server failure (restart policy, stoploss on exchange).

## Non-goals
- Kraken Futures, margin, FreqAI, hyperopt tuning, strategy development.
- Multi-bot or multi-exchange setups.
- Hosting the bot on Cloudflare itself (Workers/Containers).

## Anti-goals (failure even if it "works")
- Any bot port reachable from the public internet.
- API keys with withdrawal permission.
- Going live without a completed dry-run review.
- Secrets committed to git or placed in the image.

## Constraints
- Cloudflare does not rent VPSs; the VPS comes from another provider
  (e.g. Hetzner, DigitalOcean, Vultr). 2 vCPU / 2-4 GB RAM / ~20 GB disk is enough.
- Kraken's API returns only ~720 candles (`ohlcv_has_history: False` in
  `freqtrade/exchange/kraken.py`), so backtest data cannot come from a plain
  `download-data`. It needs `--dl-trades` or Kraken's quarterly trade CSVs in
  `user_data/data/kraken/trades_csv` (see `docs/exchanges.md`). Dry-run/live are unaffected.
- Kraken availability depends on the user's country and verification level.
- Cloudflare Access (free Zero Trust tier) and a domain on Cloudflare DNS are required for the Tunnel.

## Approaches considered
1. **Docker on VPS + Cloudflare Tunnel/Access for UI (chosen, recommended).**
   Outbound-only connection, TLS and login handled by Cloudflare, no inbound ports except SSH.
   Cost: some extra setup.
2. Docker on VPS, UI via SSH tunnel only. Most minimal and secure, but awkward from phone;
   kept as a fallback.
3. Public domain through Cloudflare proxy + Nginx. Conventional but exposes the API on a public
   IP; rejected for a bot holding trading keys.

*Choice 1 was made by the user's request for a VPS "through cloudflare or a similar service" and
the recommendation above; spot-only confirmed by the user.*

## Design

### 1. VPS and hardening
- Ubuntu LTS; region near Kraken is not important (not latency-sensitive).
- Non-root sudo user, SSH key auth only, root login and passwords disabled.
- Firewall (ufw): allow SSH only inbound. Unattended security upgrades on. Optional fail2ban.

### 2. Freqtrade install
- Install Docker + compose plugin. Clone/copy the project to e.g. `~/freqtrade`.
- `docker compose pull`; `docker compose run --rm freqtrade create-userdir --userdir user_data`;
  `docker compose run --rm freqtrade new-config --config user_data/config.json`.
- Keep `restart: unless-stopped`. Persist `user_data/` (config, DB, data, logs) on the host; back it up.

### 3. Configuration (`user_data/config.json`)
- `exchange.name: kraken`, `trading_mode: spot`, `dry_run: true`, small `dry_run_wallet`.
- Stake in a quote currency Kraken lists (USD/EUR/USDT); conservative `max_open_trades`.
- Pairlist: `VolumePairList` with a small number of pairs plus basic filters; blacklist leveraged/odd pairs.
- Stoploss: set `stoploss` and enable `order_types.stoploss_on_exchange: true`
  (Kraken supports market or limit stops).
- `api_server`: enabled, `listen_ip_address: 0.0.0.0` *inside the container only*, published on host
  `127.0.0.1:8080`; strong generated `jwt_secret_key`, username and password; CORS set to the Tunnel hostname.
- Telegram token/chat id and exchange key/secret supplied via environment variables
  (`FREQTRADE__...`) or a git-ignored `config-private.json`, never in the committed config.

### 4. Cloudflare access
- Domain on Cloudflare DNS. Run `cloudflared` (container or systemd) on the VPS, tunnel
  `bot.example.com` -> `http://127.0.0.1:8080` (or the compose service).
- Cloudflare Access application on that hostname with an allow-policy for the user's email (one-time PIN or IdP).
- Verify: the origin port is closed externally; an unauthenticated request to the hostname is blocked.

### 5. Data and backtesting
- Download Kraken's quarterly trades zips into `user_data/data/kraken/trades_csv`, then
  `download-data --dl-trades` for the pairs and timeframes needed.
- Backtest `SampleStrategy` (smoke test of the pipeline) and any chosen strategy. Treat results as
  a sanity check, not proof of profitability.

### 6. Dry-run
- Run 1-2 weeks with the intended pairlist and strategy; monitor via FreqUI and Telegram.
- Review: fills vs. expected prices, stoploss behaviour, errors in logs, drawdown, win rate vs. backtest.

### 7. Go live
- Create a Kraken API key with: query funds, query open/closed orders, create/modify orders,
  cancel orders. **No withdraw permission.** Optionally restrict by IP to the VPS.
- Set `dry_run: false`, tiny `stake_amount`, keep stoploss on exchange, confirm with `forcebuy`-free
  observation of the first trades. Scale only after a stable period.

### 8. Operations
- Updates: `docker compose pull && docker compose up -d`, after reading the changelog.
- Logs: `user_data/logs`, rotated. Alerts via Telegram on errors/exits.
- Backups: nightly copy of `user_data/tradesv3.sqlite` and config (excluding secrets from shared locations).
- Rollback: pin a specific image tag once live.

## Left to the builder
- Provider choice and exact VPS size, domain name, tunnel hostname.
- Exact pairlist, stake currency/amount, and strategy.
- `cloudflared` as container vs. systemd service.
- Backup destination.

## Open items needing the user
- Whether they already have a domain on Cloudflare.
- Which strategy to run (default: SampleStrategy for pipeline testing only).
