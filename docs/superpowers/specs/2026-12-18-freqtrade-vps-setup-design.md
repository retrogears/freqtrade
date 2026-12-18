# Freqtrade on a VPS (Kraken spot) — setup design

Date: 2026-12-18 · Status: awaiting approval

## Intent and why
Run freqtrade 24/7 on a rented VPS, trading **Kraken spot**, starting in
dry-run and moving to small live trading only after evidence. Remote access to
FreqUI/REST API goes over a private Tailscale network (tailnet), so the bot is never
exposed on a public port. The bot holds exchange keys, so security outweighs
convenience.

## Goals
- Reproducible, dockerised install using the repo's `docker-compose.yml`
  (`freqtradeorg/freqtrade:stable`, API bound to `127.0.0.1:8080`).
- Remote monitoring: FreqUI over Tailscale (only the user's own devices can reach it); Telegram for alerts.
- A staged path: backtest -> dry-run (1-2 weeks) -> small live stake.
- Survives reboots and bot/server failure (restart policy, stoploss on exchange).

## Non-goals
- Kraken Futures, margin, FreqAI, hyperopt tuning, strategy development.
- Multi-bot or multi-exchange setups.
- Cloudflare (dropped by the user), public domains, and public reverse proxies.

## Anti-goals (failure even if it "works")
- Any bot port reachable from the public internet.
- API keys with withdrawal permission.
- Going live without a completed dry-run review.
- Secrets committed to git or placed in the image.

## Constraints
- The VPS comes from any provider (e.g. Hetzner, DigitalOcean, Vultr). 2 vCPU / 2-4 GB RAM / ~20 GB disk is enough.
- Kraken's API returns only ~720 candles (`ohlcv_has_history: False` in
  `freqtrade/exchange/kraken.py`), so backtest data cannot come from a plain
  `download-data`. It needs `--dl-trades` or Kraken's quarterly trade CSVs in
  `user_data/data/kraken/trades_csv` (see `docs/exchanges.md`). Dry-run/live are unaffected.
- Kraken availability depends on the user's country and verification level.
- Tailscale free tier (personal) is enough; no domain required. Each device that needs the UI must run Tailscale.

## Approaches considered
1. **Docker on VPS + Tailscale for UI (chosen, recommended).** No domain, no inbound ports,
   access limited to the user's authenticated devices; works from phone. Cost: Tailscale app on each device.
2. Docker on VPS, UI via SSH tunnel only. Most minimal, no extra service, but awkward from a phone;
   fallback if the user dislikes a third-party VPN.
3. Self-run WireGuard. Same security as Tailscale, more manual key/peer management.
4. Public domain + Caddy/Nginx with auth (or Cloudflare). Exposes the API on a public IP; rejected
   for a bot holding trading keys.

*Cloudflare was dropped at the user's request; Tailscale is my recommendation. Spot-only confirmed by the user.*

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
  `127.0.0.1:8080`; strong generated `jwt_secret_key`, username and password; CORS set to the tailnet hostname/IP.
- Telegram token/chat id and exchange key/secret supplied via environment variables
  (`FREQTRADE__...`) or a git-ignored `config-private.json`, never in the committed config.

### 4. Private remote access (Tailscale)
- Install Tailscale on the VPS (`tailscale up`, key-authenticated to the user's account; disable key expiry for the server).
- Install Tailscale on the user's laptop/phone.
- Publish the API on the tailnet only: either bind the compose port to the VPS's Tailscale IP
  (`<100.x.y.z>:8080:8080`) or keep `127.0.0.1:8080` and use `tailscale serve` for HTTPS on the tailnet name.
- Firewall: allow SSH (optionally only over the `tailscale0` interface) and nothing else inbound.
- Verify: from a non-tailnet network the port is closed; from a tailnet device FreqUI loads and requires the freqtrade login.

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
- Provider choice and exact VPS size.
- Exact pairlist, stake currency/amount, and strategy.
- Bind-to-Tailscale-IP vs. `tailscale serve`.
- Backup destination.

## Open items needing the user
- Whether they're happy to use Tailscale (else SSH tunnel).
- Which strategy to run (default: SampleStrategy for pipeline testing only).
