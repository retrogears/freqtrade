# OctoBot on a Hostinger VPS (Kraken spot, Tailscale) Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A hardened Hostinger VPS running OctoBot against Kraken spot, reachable only over Tailscale, taken from paper trading to a small live stake.

**Architecture:** OctoBot's official image (`drakkarsoftware/octobot:stable`) in Docker via `deploy/octobot/docker-compose.yml`, web UI published on `127.0.0.1:5001` only and exposed to the tailnet with `tailscale serve`. Configuration is done in the OctoBot web UI. Paper trading (Trader Simulator) first; live only after review. Replaces the freqtrade plan (`2026-12-18-freqtrade-vps-setup.md`); the VPS hardening, Tailscale, backup and dry-run-first principles carry over unchanged.

**Tech Stack:** Hostinger VPS (Ubuntu 24.04), Docker + compose, OctoBot, Tailscale, ufw.

**Spec:** `docs/superpowers/specs/2026-12-18-freqtrade-vps-setup-design.md` (goals, non-goals and anti-goals carry over with "freqtrade" read as "OctoBot"; the Kraken-data, API-key and exposure rules below are the OctoBot versions).

## Global Constraints

- Kraken **spot** only. No futures/margin.
- Paper trading (Trader Simulator) for 1-2 weeks before any live trading.
- Bot UI never reachable from the public internet; inbound allowed: SSH only. UI published as `127.0.0.1:5001` on the host.
- **Do not use upstream's `docker-compose.yml` as shipped:** it publishes UI on `0.0.0.0:80`, plus 8000 and 5001-5010, and runs Watchtower with the Docker socket mounted. Use `deploy/octobot/docker-compose.yml`.
- OctoBot web UI password **on** (it is off by default), even though access is tailnet-only.
- Kraken API key permissions: query funds, query orders, create/modify orders, cancel orders. **No withdraw.**
- No auto-updates; pin the image tag once live; update by hand after reading the changelog.
- Exchange keys are entered in the web UI (stored encrypted in `user/config.json`); never committed, never pasted into chat.
- VPS: 2 vCPU / 4 GB RAM / ~20 GB disk; plain Ubuntu 24.04, not a prebuilt app template; shortest billing term while testing (check renewal price).

## Review Focus

- Public exposure: after startup, `http://<vps-ip>:5001`, `:80` and `:8000` must all fail from off-tailnet (Task 4).
- Web password: must be required on first load from a tailnet device (Task 5).
- Reboot: Docker, OctoBot and Tailscale all return with no manual action (Task 9).
- Simulator realism: simulated fees and starting portfolio must match what the real Kraken account will have, or paper results mislead (Task 6).
- Order sizes: simulated orders smaller than Kraken's minimum order size will fail live (Task 8).
- Unverified, check in Task 7: whether OctoBot's backtesting can obtain enough Kraken history (Kraken's API serves only ~720 recent candles; if not, rely on paper trading only).
- Unverified, check in Task 4: the web UI works through `tailscale serve` (websocket updates).

---

### Task 1: Create the Hostinger VPS

- [ ] **Step 1:** Buy the cheapest VPS plan with 2 vCPU / 4 GB RAM; OS **Ubuntu 24.04 (plain, no app template)**; pick an Australian/Asia-Pacific location if offered (not required). Add your SSH public key in the panel (create with `ssh-keygen -t ed25519 -f ~/.ssh/ft_vps`). Enable backups/snapshots if offered. Note the panel's names may differ from what I describe; I have not seen it.
- [ ] **Step 2: Verify.** `ssh -i ~/.ssh/ft_vps root@<IP>` logs in with the key.

### Task 2: Harden

**Files:** reuse `deploy/vps/harden.sh`.

- [ ] **Step 1:** `scp -i ~/.ssh/ft_vps deploy/vps/harden.sh root@<IP>:/root/`; on the server `./harden.sh "$(head -1 ~/.ssh/authorized_keys)"`.
- [ ] **Step 2: Verify** (second terminal): `ssh ft@<IP>` works; `ssh root@<IP>` refused; the script printed `permitrootlogin no` / `passwordauthentication no`; `sudo ufw status` allows only OpenSSH; `timedatectl` shows clock synchronized. If the Hostinger panel has its own firewall, add an inbound allow for TCP 22 only.

### Task 3: Docker and the kit

**Files:** Create on VPS: `~/octobot/docker-compose.yml` (from `deploy/octobot/`).

- [ ] **Step 1:** As `ft`, install Docker exactly as in `deploy/vps/hetzner-tasks-1-2.md` §2a (provider-independent), re-login.
- [ ] **Step 2:** `mkdir -p ~/octobot && scp -i ~/.ssh/ft_vps deploy/octobot/docker-compose.yml deploy/octobot/backup.sh ft@<IP>:~/octobot/`.
- [ ] **Step 3:** `cd ~/octobot && docker compose pull`.
- [ ] **Step 4: Verify.** `docker compose config` prints one service with ports `127.0.0.1:5001:5001`, and no watchtower.

### Task 4: Tailscale and exposure check

- [ ] **Step 1:** Install Tailscale on the VPS, `sudo tailscale up --hostname octobot-vps`, authenticate; disable key expiry for it in the admin console; install Tailscale on your laptop/phone; enable MagicDNS + HTTPS.
- [ ] **Step 2:** `cd ~/octobot && docker compose up -d`, then `sudo tailscale serve --bg 5001`.
- [ ] **Step 3: Verify.** From a tailnet device `https://octobot-vps.<tailnet>.ts.net` loads the OctoBot UI and it updates live. From a device off the tailnet, `http://<IP>:5001`, `http://<IP>:80`, `http://<IP>:8000` all fail to connect; `nmap -p 80,5001,8000 <IP>` shows closed/filtered.

### Task 5: First start and web password

- [ ] **Step 1:** In the UI accept the terms; open the **configuration** tab -> web interface -> turn on **requires password** and set a long password. Restart: `docker compose restart`.
- [ ] **Step 2: Verify.** In a private browser window the UI asks for the password before showing anything.

### Task 6: Configure Kraken paper trading

- [ ] **Step 1:** In the UI add the **kraken** exchange with no API keys; enable the **Trader Simulator** (paper trading) and keep the real trader off.
- [ ] **Step 2:** In the profile: set the simulated starting portfolio to the amount and currency (USD/EUR/USDT, matching what you will fund) you intend to use live; set simulated maker/taker fees to Kraken's current fees for your account tier (look them up; do not guess).
- [ ] **Step 3:** Pick one simple trading mode (Grid or DCA are documented and need no code), a small set of liquid pairs, and order sizes above Kraken's minimum order size for each pair.
- [ ] **Step 4: Verify.** Within the first hours the UI shows simulated orders being created; `docker compose logs --tail 100 octobot` has no repeated errors; portfolio shows the simulated starting amount.

### Task 7: Backtest (optional, but check the Kraken data limit)

- [ ] **Step 1:** In the UI use the backtesting tool for your chosen mode on Kraken pairs.
- [ ] **Step 2: Verify.** Data shown must span months, not just the last ~12 hours of 1-minute or ~2.5 days of 5-minute candles (720 candles). If history is that short, backtests are meaningless: skip them and rely on Task 8.

### Task 8: Paper-trade 1-2 weeks

- [ ] **Step 1:** Leave it running; check the UI and logs daily: `docker compose logs --since 24h octobot | grep -iE "error|exception"`.
- [ ] **Step 2: Verify (go/no-go).** Orders open and fill as expected; no recurring exceptions; results acceptable after simulated fees; no order below Kraken's minimum size. Write the decision down before Task 9.

### Task 9: Go live, small

- [ ] **Step 1:** Create a Kraken API key (query funds, query orders, create/modify orders, cancel orders; no withdraw; optionally restrict to the VPS IP). Enter it in the UI under the Kraken exchange (the key is encrypted into `user/config.json`).
- [ ] **Step 2:** Fund a small amount in the same currency used in Task 6; switch from the simulator to the real trader; keep the amount small.
- [ ] **Step 3: Verify.** Real portfolio in the UI matches the Kraken balance; the first real order appears in Kraken's order history; no simulator banner remains.

### Task 10: Operations

- [ ] **Step 1:** `crontab -e`: `0 3 * * * ~/octobot/backup.sh` (backups contain your encrypted keys; keep them private).
- [ ] **Step 2:** Pin the image: replace `:stable` with the version tag you are running (`docker compose images`). Update by hand: read the changelog, `docker compose pull && docker compose up -d`.
- [ ] **Step 3: Verify.** Run `backup.sh` once and check the tarball lists `user/config.json`. `sudo reboot`; afterwards `docker ps` shows `octobot` Up, `tailscale status` is connected and the tailnet URL loads, with no manual action.

---

## Self-review notes
- Covers: provisioning (1), hardening (2), Docker (3), private access (4), password (5), paper trading (6), backtest check (7), review (8), live (9), operations (10).
- What I read vs. did not: I read OctoBot's compose file, entrypoint, README and docs (web interface, simulator, exchanges, install). I did not run OctoBot, and I could not confirm Kraken's trading specifics from its docs (it is supported through CCXT and has tests in the repo, but is not in README's headline exchange list). Hostinger's panel was not inspected.
- Strategy (Grid vs DCA, pairs, amounts) is still your decision (Task 6).
