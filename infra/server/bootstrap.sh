#!/usr/bin/env bash
# Prepares a fresh Ubuntu 24.04 server. Runs as root, once, at first boot (EC2
# user data), and is safe to run again.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

apt-get update -q
apt-get install -yq ca-certificates curl git fail2ban ufw unattended-upgrades certbot python3-certbot-dns-route53

# Docker from Docker's own repository
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
. /etc/os-release
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable" > /etc/apt/sources.list.d/docker.list
apt-get update -q
apt-get install -yq docker-ce docker-ce-cli containerd.io docker-compose-plugin
command -v aws > /dev/null || snap install aws-cli --classic

# "deploy" runs the applications. Membership of the docker group is equivalent
# to root, so nobody logs in as this user with a password.
id deploy > /dev/null 2>&1 || useradd --create-home --shell /bin/bash --groups docker deploy
install -d -o deploy -g deploy -m 0750 /opt/nexu-cloudops

# SSH: named users with keys only
cat > /etc/ssh/sshd_config.d/10-nexu.conf <<'S'
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
AuthenticationMethods publickey
MaxAuthTries 3
LoginGraceTime 20
X11Forwarding no
AllowAgentForwarding no
ClientAliveInterval 300
ClientAliveCountMax 2
S
sshd -t
systemctl reload ssh || true

# Firewall. This is the second layer; the AWS security group is the first.
# Docker's published ports bypass ufw, which is why MongoDB publishes none.
ufw default deny incoming
ufw default allow outgoing
ufw limit 22/tcp
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable

systemctl enable --now fail2ban docker unattended-upgrades

# 2 GB of swap as a cushion while two versions run side by side during a deploy
if [ ! -f /swapfile ]; then
  fallocate -l 2G /swapfile
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

# Monitoring runs all the time; backups are copied to S3 every hour.
cat > /etc/systemd/system/nexu-monitor@.service <<'S'
[Unit]
Description=NEXU monitor (%i)
After=docker.service
Requires=docker.service
[Service]
User=deploy
ExecStart=/usr/bin/bash /opt/nexu-cloudops/scripts/monitor.sh %i
Restart=always
RestartSec=5
[Install]
WantedBy=multi-user.target
S
cat > /etc/systemd/system/nexu-s3-backup@.service <<'S'
[Unit]
Description=Copy NEXU backups to S3 (%i)
[Service]
Type=oneshot
ExecStart=/usr/bin/bash /opt/nexu-cloudops/scripts/backup-to-s3.sh %i
S
cat > /etc/systemd/system/nexu-s3-backup@.timer <<'S'
[Unit]
Description=Hourly copy of NEXU backups to S3 (%i)
[Timer]
OnCalendar=*:15
Persistent=true
[Install]
WantedBy=timers.target
S
systemctl daemon-reload
echo "bootstrap finished"
