# Freqtrade on a VPS (Kraken spot, Tailscale) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A hardened VPS running freqtrade in Docker against Kraken spot, monitored privately over Tailscale, taken from dry-run to a small live stake.

**Architecture:** Freqtrade runs from the repo's `docker-compose.yml` (`freqtradeorg/freqtrade:stable`), API published on `127.0.0.1:8080` only. `tailscale serve` exposes it to the user's tailnet over HTTPS. Secrets live in a git-ignored `config-private.json`. "Tests" in this plan are verification commands with expected output.

**Tech Stack:** Ubuntu LTS VPS, Docker + compose plugin, freqtrade, Tailscale, ufw, Telegram bot, Kraken API.

**Spec:** `docs/superpowers/specs/2026-12-18-freqtrade-vps-setup-design.md`

## Global Constraints

- Kraken **spot** only; `trading_mode: spot`; no futures/margin.
- Start with `dry_run: true`; live only after a 1-2 week dry-run review.
- Bot port never reachable from the public internet; inbound allowed: SSH only.
- Kraken API key permissions: query funds, query orders, create/modify orders, cancel orders. **No withdraw.**
- `order_types.stoploss_on_exchange: true`.
- API server published as `127.0.0.1:8080` on the host; `jwt_secret_key`, username, password generated, not defaults.
- Secrets (exchange key/secret, Telegram token, API password, jwt secret) only in `user_data/config-private.json` (mode 600, git-ignored), never committed or in the image.
- Kraken backtest data requires `--dl-trades` / quarterly trade CSVs in `user_data/data/kraken/trades_csv`.
- VPS: 2 vCPU / 2-4 GB RAM / ~20 GB disk.

## Review Focus

- Kraken pair naming: configure `BTC/USD`, not `XBT/USD`; a wrong whitelist entry must fail loudly (Task 3 check).
- Stake currency vs. funded balance: wallet holds a different currency than `stake_currency`, or less than Kraken's minimum order size, so no trades open (Task 7 check).
- Server reboot: containers and Tailscale must come back with no manual action (Task 4, Task 8 check).
- Clock drift: Kraken rejects requests with a bad nonce; time sync must be active (Task 1 check).
- Public exposure: port 8080 must be closed from outside even if ufw is misconfigured, because the bind is loopback-only (Task 4 check).

---

### Task 1: Provision and harden the VPS

**Files:** none in repo (server-side only).

**Interfaces:**
- Produces: a sudo user `ft`, SSH on key auth, host reachable by name `ft-vps`.

- [ ] **Step 1:** Create an Ubuntu LTS VPS (2 vCPU / 2-4 GB) with your SSH public key; record its IP.
- [ ] **Step 2:** As root: create user `ft` with sudo, copy `authorized_keys`, then set `PermitRootLogin no` and `PasswordAuthentication no` in `/etc/ssh/sshd_config.d/99-hardening.conf`; `systemctl reload ssh`.
- [ ] **Step 3:** `ufw default deny incoming; ufw allow OpenSSH; ufw enable`. Install `unattended-upgrades` and `chrony`; enable both.
- [ ] **Step 4: Verify.** In a *second* terminal, `ssh ft@<ip>` works; `ssh root@<ip>` is refused; `sudo ufw status` shows only OpenSSH allowed; `chronyc tracking` shows "Leap status: Normal"; `timedatectl` shows "System clock synchronized: yes".

### Task 2: Install Docker and freqtrade

**Files:**
- Create (on VPS): `~/freqtrade/` (copy of this repo's `docker-compose.yml`, plus `user_data/`)

**Interfaces:**
- Produces: `docker compose run --rm freqtrade <cmd>` works from `~/freqtrade`; `user_data/` populated.

- [ ] **Step 1:** Install Docker Engine and the compose plugin from Docker's apt repo; `sudo usermod -aG docker ft`; re-login.
- [ ] **Step 2:** `git clone https://github.com/retrogears/freqtrade ~/freqtrade` (or copy only `docker-compose.yml`); `cd ~/freqtrade && docker compose pull`.
- [ ] **Step 3:** `docker compose run --rm freqtrade create-userdir --userdir user_data`.
- [ ] **Step 4: Verify.** `docker compose run --rm freqtrade --version` prints a freqtrade version; `ls user_data` shows `strategies data logs backtest_results`; `docker compose run --rm freqtrade list-exchanges | grep -i kraken` shows Kraken as supported.

### Task 3: Configure Kraken spot, dry-run, secrets, Telegram

**Files:**
- Create: `user_data/config.json` (non-secret settings)
- Create: `user_data/config-private.json` (mode 600, secrets)
- Modify: `docker-compose.yml` (`command:` gains a second `--config /freqtrade/user_data/config-private.json`)
- Modify: `.gitignore` (ensure `user_data/config-private.json` is ignored; check first, it may already be covered)

**Interfaces:**
- Consumes: working compose from Task 2.
- Produces: bot config with `exchange.name=kraken`, `dry_run=true`, API server enabled with credentials, `show-config` output that loads cleanly.

- [ ] **Step 1:** Run `docker compose run --rm freqtrade new-config --config user_data/config.json` choosing: spot, dry-run yes, stake currency USD (or EUR/USDT, must match your funded currency), exchange kraken, enable API server, enable Telegram.
- [ ] **Step 2:** Edit `config.json`: `dry_run_wallet: 1000`, `max_open_trades: 3`, `stoploss: -0.10`, `order_types: {"stoploss_on_exchange": true, "stoploss": "limit" or "market"}`, `pairlists: VolumePairList` (`number_assets: 10`, `sort_key: quoteVolume`) followed by `SpreadFilter`, `exchange.pair_blacklist` including leveraged/odd pairs; `api_server.enabled: true`, `listen_ip_address: 0.0.0.0` (container-internal), `listen_port: 8080`, `CORS_origins` set after Task 4 to the tailnet URL.
- [ ] **Step 3:** Put in `config-private.json` only: `exchange.key/secret` (empty while dry-run), `telegram.token/chat_id`, `api_server.username/password/jwt_secret_key` (generate with `openssl rand -hex 32`). `chmod 600`.
- [ ] **Step 4:** Edit compose `command:` to include both `--config` files; keep `ports: 127.0.0.1:8080:8080`.
- [ ] **Step 5: Verify.** `docker compose run --rm freqtrade show-config` runs without error and prints `dry_run: true`, exchange `kraken`, and secrets redacted; `git status` does not list `config-private.json`; `docker compose run --rm freqtrade test-pairlist --config user_data/config.json --config user_data/config-private.json` lists only valid `BASE/QUOTE` pairs (e.g. `BTC/USD`) with no errors. Mis-spell one pair in a temp whitelist and confirm it errors.

### Task 4: Private remote access with Tailscale

**Files:**
- Modify: `user_data/config.json` (`api_server.CORS_origins`)

**Interfaces:**
- Consumes: API on `127.0.0.1:8080` from Task 3.
- Produces: `https://ft-vps.<tailnet>.ts.net` reachable only from tailnet devices.

- [ ] **Step 1:** Install Tailscale on the VPS (`curl -fsSL https://tailscale.com/install.sh | sh`), `sudo tailscale up --hostname ft-vps`, authenticate in the browser; in the admin console disable key expiry for `ft-vps`.
- [ ] **Step 2:** Install Tailscale on your laptop and phone, same account; enable MagicDNS and HTTPS certificates in the admin console.
- [ ] **Step 3:** `sudo tailscale serve --bg 8080` on the VPS (persisted across reboots by tailscaled); add the resulting `https://ft-vps.<tailnet>.ts.net` URL to `api_server.CORS_origins`.
- [ ] **Step 4:** `docker compose up -d`.
- [ ] **Step 5: Verify.** From a tailnet device, open the URL: FreqUI loads and asks for the login; `curl -s -u user:pass https://ft-vps.<tailnet>.ts.net/api/v1/ping` returns `{"status":"pong"}`. From a device **off** the tailnet (phone on mobile data with Tailscale disabled), `https://ft-vps...` and `http://<vps-ip>:8080` both fail to connect; `nmap -p 8080 <vps-ip>` shows filtered/closed.

### Task 5: Kraken historical data and backtest

**Files:**
- Create: `user_data/data/kraken/trades_csv/` (Kraken quarterly trades zips, unzipped)

**Interfaces:**
- Consumes: working config from Task 3.
- Produces: OHLCV data for the whitelisted pairs and a `backtest_results/` entry.

- [ ] **Step 1:** Download Kraken's "time and sales" quarterly CSVs for your pairs (link in `docs/exchanges.md`, Kraken section), unzip into `user_data/data/kraken/trades_csv/` keeping filenames.
- [ ] **Step 2:** `docker compose run --rm freqtrade download-data --exchange kraken --dl-trades -p BTC/USD ETH/USD -t 5m 1h --timerange 20250101-` (add your pairs).
- [ ] **Step 3:** `docker compose run --rm freqtrade list-data --exchange kraken` to confirm coverage.
- [ ] **Step 4:** `docker compose run --rm freqtrade backtesting --strategy SampleStrategy --timeframe 5m --timerange 20250101-`.
- [ ] **Step 5: Verify.** `list-data` shows candles spanning the timerange (not just the last ~720); backtesting prints a results table with a non-zero trade count and writes a file in `user_data/backtest_results/`. Treat the numbers as a pipeline smoke test only.

### Task 6: Dry-run

**Files:** none new.

**Interfaces:**
- Consumes: Tasks 3-5.
- Produces: 1-2 weeks of dry-run trade history in `user_data/tradesv3.sqlite`.

- [ ] **Step 1:** `docker compose up -d`; confirm Telegram receives the "Bot started" message and `/status` works.
- [ ] **Step 2:** Over 1-2 weeks, check FreqUI and Telegram daily; `docker compose logs --since 24h freqtrade | grep -iE "error|exception|warn"`.
- [ ] **Step 3: Verify (review checklist).** At least a handful of closed trades; no unhandled exceptions or repeated rate-limit / nonce errors; stoploss orders exist on the dry-run order book (`/status` shows stoploss); drawdown and win rate are in the same ballpark as the backtest. Write findings in `docs/superpowers/plans/dry-run-review.md` (or notes) and decide go/no-go. If the wallet holds a different currency than `stake_currency`, or minimum order size exceeds the stake, trades will not open: fix before going live.

### Task 7: Go live with a small stake

**Files:**
- Modify: `user_data/config.json` (`dry_run: false`, `stake_amount`, `max_open_trades`)
- Modify: `user_data/config-private.json` (real `exchange.key` / `secret`)

**Interfaces:**
- Consumes: a go decision from Task 6.
- Produces: live trading with a small stake.

- [ ] **Step 1:** In Kraken, create an API key with query funds, query open/closed orders, create/modify orders, cancel orders only (no withdraw). Optionally restrict to the VPS IP. Put key/secret in `config-private.json`.
- [ ] **Step 2:** Fund the Kraken spot account with a small amount in `stake_currency`; set `dry_run: false`, `stake_amount` to a small fixed value (above Kraken's minimum), `max_open_trades: 1` initially.
- [ ] **Step 3:** `docker compose up -d`.
- [ ] **Step 4: Verify.** Telegram shows "Bot started" without a dry-run label; `docker compose logs freqtrade | grep -i "dry"` shows nothing claiming dry-run; `/balance` matches the Kraken balance; the first live trade appears in Kraken's order history with a matching stoploss order. Do not raise stake until a stable period (e.g. a week) with correct fills.

### Task 8: Operations: restart safety, backups, updates

**Files:**
- Create (on VPS): `~/bin/backup-freqtrade.sh` (copies `user_data/tradesv3.sqlite`, `config.json`; not secrets, to a destination you choose)
- Modify: `docker-compose.yml` (pin `image:` to a specific freqtrade version tag once live)

**Interfaces:**
- Consumes: running bot from Task 7.

- [ ] **Step 1:** Add the backup script and a daily cron entry (`crontab -e`); choose the destination (local dir synced off-box, or object storage).
- [ ] **Step 2:** Pin the image tag. Update procedure: read the changelog, then `docker compose pull && docker compose up -d`, then `docker compose logs --tail 50 freqtrade`.
- [ ] **Step 3: Verify.** Run the backup script once and confirm the file exists and `sqlite3 <copy> 'select count(*) from trades;'` works. `sudo reboot`; after boot, with no manual action: `docker ps` shows `freqtrade` Up, `tailscale status` shows connected, the Tailscale URL loads, and Telegram receives a "Bot started" message.

---

## Self-review notes
- Every spec section maps to a task: hardening (1), install (2), config (3), access (4), data/backtest (5), dry-run (6), live (7), operations (8).
- Decisions made here that the spec left to the builder: `tailscale serve` over binding to the Tailscale IP (avoids a boot-order race); Telegram folded into Task 3; starting values `max_open_trades: 3`, `stoploss: -0.10`, `number_assets: 10`. Adjust to taste.
