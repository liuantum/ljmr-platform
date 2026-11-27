#!/usr/bin/env bash
# One-time setup of LJMR on an Ubuntu machine that stays on 24/7.
# Run from the repository folder:  bash deploy/home-server/setup.sh
# Safe to run again: existing secrets and data are kept.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
say() { printf '\n\033[1;31m==>\033[0m %s\n' "$*"; }

say "Installing Docker (if needed)"
if ! command -v docker >/dev/null; then curl -fsSL https://get.docker.com | sudo sh; fi
sudo systemctl enable --now docker
sudo usermod -aG docker "$USER" || true

say "Installing Cloudflare Tunnel (if needed)"
if ! command -v cloudflared >/dev/null; then
  sudo mkdir -p --mode=0755 /usr/share/keyrings
  curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg | sudo tee /usr/share/keyrings/cloudflare-main.gpg >/dev/null
  echo 'deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main' | sudo tee /etc/apt/sources.list.d/cloudflared.list >/dev/null
  sudo apt-get update -qq && sudo apt-get install -y cloudflared
fi

say "Creating settings (.env)"
if [ ! -f .env ]; then
  umask 077
  cat > .env <<ENV
COMPOSE_FILE=docker-compose.yml:deploy/home-server/compose.home.yml
COMPOSE_PROJECT_NAME=ljmr
POSTGRES_PASSWORD=$(openssl rand -hex 24)
APP_ENCRYPTION_KEY=$(openssl rand -hex 32)
PUBLIC_SITE_URL=http://localhost:8088
ADMIN_NAME=
ADMIN_EMAIL=
ADMIN_PASSWORD=
ENV
  echo "Secrets generated in $ROOT/.env (keep this file safe; the encryption key cannot be recovered)."
else
  echo "Keeping existing .env"
fi

if ! sudo docker compose exec -T db true 2>/dev/null && ! grep -q '^ADMIN_DONE=1' .env; then
  say "First admin account"
  while :; do read -rp "Admin name: " an; [ ${#an} -ge 2 ] && break; echo "Enter at least 2 characters."; done
  while :; do read -rp "Admin email: " ae; [[ $ae =~ ^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$ ]] && break; echo "Enter a valid email."; done
  while :; do
    read -rsp "Admin password (12+ characters): " ap; echo
    [ ${#ap} -lt 12 ] && { echo "Use at least 12 characters."; continue; }
    read -rsp "Repeat password: " ap2; echo
    [ "$ap" = "$ap2" ] && break; echo "Passwords did not match."
  done
  sed -i "s|^ADMIN_NAME=.*|ADMIN_NAME=${an}|; s|^ADMIN_EMAIL=.*|ADMIN_EMAIL=${ae}|" .env
  python3 - "$ap" <<'PY'
import sys,re
p=open('.env').read(); p=re.sub(r'^ADMIN_PASSWORD=.*$', lambda m:'ADMIN_PASSWORD='+sys.argv[1], p, flags=re.M); open('.env','w').write(p)
PY
fi

say "Building and starting LJMR (first build takes 10-20 minutes)"
sudo docker compose up -d --build

say "Waiting for the API to be healthy"
for i in $(seq 1 60); do
  if curl -fsS http://127.0.0.1:8088/api/health >/dev/null 2>&1; then echo "API is up"; break; fi
  sleep 5
done

ADMINS="$(sudo docker compose exec -T db psql -U ljmr -d ljmr -tAc "SELECT COUNT(*) FROM accounts WHERE role='admin'" 2>/dev/null | tr -d '[:space:]' || true)"
echo "Admin accounts: ${ADMINS:-unknown}"
if grep -q '^ADMIN_EMAIL=.\+' .env; then
  # The admin is created on first start; remove the password from the settings file.
  sed -i 's|^ADMIN_NAME=.*|ADMIN_NAME=|; s|^ADMIN_EMAIL=.*|ADMIN_EMAIL=|; s|^ADMIN_PASSWORD=.*|ADMIN_PASSWORD=|' .env
  grep -q '^ADMIN_DONE=1' .env || echo 'ADMIN_DONE=1' >> .env
  sudo docker compose up -d api
fi

say "Public HTTPS address (Cloudflare Tunnel) and auto-start on boot"
sudo install -m 755 deploy/home-server/ljmr-tunnel.sh /usr/local/bin/ljmr-tunnel
sudo tee /etc/systemd/system/ljmr-tunnel.service >/dev/null <<UNIT
[Unit]
Description=LJMR public address (Cloudflare quick tunnel)
After=network-online.target docker.service
Wants=network-online.target

[Service]
Environment=LJMR_ROOT=$ROOT
ExecStart=/usr/local/bin/ljmr-tunnel
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
UNIT
sudo systemctl daemon-reload
sudo systemctl enable --now ljmr-tunnel
sudo systemctl restart ljmr-tunnel

say "Daily database backup at 02:30 (kept 14 days in ~/ljmr-backups)"
mkdir -p "$HOME/ljmr-backups"
( { crontab -l 2>/dev/null || true; } | grep -v ljmr-backup || true; echo "30 2 * * * cd $ROOT && docker compose exec -T db pg_dump -U ljmr ljmr | gzip > $HOME/ljmr-backups/ljmr-\$(date +\%F).sql.gz && find $HOME/ljmr-backups -name 'ljmr-*.sql.gz' -mtime +14 -delete # ljmr-backup" ) | crontab -

say "Keep the laptop awake with the lid closed"
sudo sed -i 's/^#\?HandleLidSwitch=.*/HandleLidSwitch=ignore/; s/^#\?HandleLidSwitchExternalPower=.*/HandleLidSwitchExternalPower=ignore/' /etc/systemd/logind.conf
sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target >/dev/null

say "Waiting for the public address"
for i in $(seq 1 30); do [ -s /var/lib/ljmr/public-url ] && break; sleep 2; done
URL="$(cat /var/lib/ljmr/public-url 2>/dev/null || true)"
echo
echo "LJMR is running."
echo "  Public address: ${URL:-not ready yet - run: cat /var/lib/ljmr/public-url}"
echo "  On this laptop: http://localhost:8088"
echo "Note: the free temporary address changes if the tunnel restarts (for example after a reboot)."
echo "      Check the current one any time with: cat /var/lib/ljmr/public-url"
