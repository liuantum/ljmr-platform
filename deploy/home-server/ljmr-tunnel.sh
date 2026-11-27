#!/usr/bin/env bash
# Runs a free Cloudflare quick tunnel to the local LJMR website and keeps PUBLIC_SITE_URL in step with its address.
set -uo pipefail
ROOT="${LJMR_ROOT:?}"
mkdir -p /var/lib/ljmr
: > /var/lib/ljmr/public-url
cloudflared tunnel --no-autoupdate --url http://127.0.0.1:8088 2>&1 | while IFS= read -r line; do
  echo "$line"
  if [[ $line =~ (https://[a-z0-9-]+\.trycloudflare\.com) ]]; then
    url="${BASH_REMATCH[1]}"
    echo "$url" > /var/lib/ljmr/public-url
    sed -i "s|^PUBLIC_SITE_URL=.*|PUBLIC_SITE_URL=${url}|" "$ROOT/.env"
    (cd "$ROOT" && docker compose up -d api >/dev/null 2>&1) &
    echo "LJMR public address: $url"
  fi
done
