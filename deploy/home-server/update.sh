#!/usr/bin/env bash
# Get the latest code from GitHub and rebuild. Run from anywhere: bash ~/ljmr/deploy/home-server/update.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
git pull --ff-only
sudo docker compose up -d --build
sudo docker image prune -f >/dev/null
echo "Updated. Public address: $(cat /var/lib/ljmr/public-url 2>/dev/null)"
