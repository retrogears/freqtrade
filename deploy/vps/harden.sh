#!/usr/bin/env bash
# Run as root on a fresh Ubuntu LTS VPS. Creates user "ft", locks down SSH, enables ufw + time sync.
# Usage: sudo ./harden.sh "<ssh public key>"
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "run as root"; exit 1; }
[ $# -eq 1 ] || { echo "usage: $0 \"<ssh public key>\""; exit 1; }
id ft >/dev/null 2>&1 || adduser --disabled-password --gecos "" ft
usermod -aG sudo ft
echo "ft ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/90-ft && chmod 440 /etc/sudoers.d/90-ft
install -d -m 700 -o ft -g ft /home/ft/.ssh
echo "$1" >> /home/ft/.ssh/authorized_keys
chown ft:ft /home/ft/.ssh/authorized_keys && chmod 600 /home/ft/.ssh/authorized_keys
cat > /etc/ssh/sshd_config.d/01-hardening.conf <<CONF
PermitRootLogin no
PasswordAuthentication no
CONF
apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get install -y ufw unattended-upgrades chrony
ufw default deny incoming
ufw default allow outgoing
ufw allow OpenSSH
ufw --force enable
systemctl enable --now chrony unattended-upgrades
sshd -t && systemctl reload ssh
sshd -T | grep -E "^(permitrootlogin|passwordauthentication) "
echo "Done. In a SECOND terminal verify: ssh ft@<ip> works and ssh root@<ip> is refused."
