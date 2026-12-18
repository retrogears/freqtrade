# Hetzner: Tasks 1-2 (VPS, hardening, Docker, freqtrade)

Replace `<IP>` with the server's IPv4 address. Commands marked **[laptop]** run on your computer,
**[root]** on the new server as root, **[ft]** on the server as user `ft`.

## Task 1: Create and harden the server

### 1a. Create the server (Hetzner Cloud Console)
1. console.hetzner.cloud -> create a Project -> **Add Server**.
2. Location: any (latency is not important). Image: **Ubuntu 24.04**.
3. Type: a shared-vCPU plan with **2 vCPU / 4 GB RAM** (x86 is simplest; Arm also works, the freqtrade image supports it).
4. Networking: keep IPv4 on. SSH key: **Add SSH key** and paste the key from step 1b.
5. Tick **Backups** (small monthly extra). Name it `ft-vps`. Create.
6. Optional second firewall layer: Firewalls -> create, inbound rule **TCP 22** only, apply to `ft-vps`.

### 1b. Make an SSH key  **[laptop]**
```bash
ssh-keygen -t ed25519 -C "freqtrade-vps" -f ~/.ssh/ft_vps
cat ~/.ssh/ft_vps.pub          # paste this into Hetzner (step 1a-4)
```

### 1c. Harden  **[laptop] then [root]**
```bash
# from the repo checkout on your laptop
scp -i ~/.ssh/ft_vps deploy/vps/harden.sh root@<IP>:/root/
ssh -i ~/.ssh/ft_vps root@<IP>
```
```bash
# [root] on the server
sudo ./harden.sh "$(cat ~/.ssh/authorized_keys | head -1)"
```
The script prints `permitrootlogin no` and `passwordauthentication no` at the end.
If either says `yes`, stop and fix `/etc/ssh/sshd_config.d/` before continuing.

### 1d. Verify (second terminal, keep the root session open until this passes)  **[laptop]**
```bash
ssh -i ~/.ssh/ft_vps ft@<IP> 'sudo ufw status; chronyc tracking | grep "Leap status"; timedatectl | grep synchronized'
ssh -i ~/.ssh/ft_vps root@<IP>     # must be REFUSED
```
Expected: ufw `Status: active` with only `OpenSSH` allowed; `Leap status : Normal`;
`System clock synchronized: yes`; root login refused. Then close the root session.
Tip: add to `~/.ssh/config`: `Host ft-vps / HostName <IP> / User ft / IdentityFile ~/.ssh/ft_vps`.

## Task 2: Docker and freqtrade  **[ft]** (`ssh ft-vps`)

### 2a. Install Docker Engine and compose (official apt repo)
```bash
sudo apt-get update && sudo apt-get install -y ca-certificates curl git sqlite3
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" | sudo tee /etc/apt/sources.list.d/docker.list
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker ft
exit        # log out, then ssh back in so the group applies
```

### 2b. Get the project
```bash
git clone -b claude/vigilant-goldberg-zqkugb https://github.com/retrogears/freqtrade ~/freqtrade
cd ~/freqtrade && docker compose pull
docker compose run --rm freqtrade create-userdir --userdir user_data
```
If the clone asks for credentials (private repo), instead copy the files from your laptop:
`scp -r deploy docker-compose.yml ft-vps:~/freqtrade/` after `ssh ft-vps mkdir -p ~/freqtrade`.
Only `docker-compose.yml` and `deploy/` are needed on the server.

### 2c. Verify
```bash
docker --version && docker compose version
docker compose run --rm freqtrade --version                      # prints a freqtrade version
ls user_data                                                      # strategies data logs backtest_results ...
docker compose run --rm freqtrade list-exchanges | grep -i kraken  # Kraken listed as supported
```

Next: Task 3 (config). Copy `deploy/vps/kraken-spot.example.json` to `user_data/config.json` and
`deploy/vps/private.example.json` to `user_data/config-private.json` (`chmod 600`).
