#!/usr/bin/env bash
# Starts everything for local testing, each in its own Terminal window:
#   1. API + local database   2. website (http://localhost:8080)   3. iPhone simulator app   4. Android emulator app
# Usage: bash ~/Downloads/LJMR/start-all.sh            (all four)
#        bash ~/Downloads/LJMR/start-all.sh api web    (only some: api, web, ios, android)
ROOT="$(cd "$(dirname "$0")" && pwd)"
IPHONE="${IPHONE_ID:-9E5E38B8-0EBF-4948-A979-7BD080AE88C4}"   # iPhone 18 Pro simulator
ARGS=("$@")
want() { [ ${#ARGS[@]} -eq 0 ] && return 0; for a in "${ARGS[@]}"; do [ "$a" = "$1" ] && return 0; done; return 1; }

# Each part is a small script in a temp file, so no quoting gymnastics are needed.
run_in_window() {
  local f; f="$(mktemp -t ljmr-start).command"
  printf '#!/usr/bin/env bash\n%s\n' "$1" > "$f"; chmod +x "$f"
  open -a Terminal "$f"
}

if want api; then
  run_in_window "cd '$ROOT/backend' && npm run db:start && npm run db:migrate && npm run dev"
  sleep 8   # let the API come up before the apps connect
fi
if want web; then
  run_in_window "cd '$ROOT/app' && flutter run -d web-server --web-port 8080 --dart-define=API_BASE_URL=http://localhost:8080"
fi
if want ios; then
  run_in_window "cd '$ROOT/app' && (xcrun simctl boot $IPHONE 2>/dev/null; true) && flutter run -d $IPHONE"
fi
if want android; then
  run_in_window "SDK=\"\$HOME/Library/Android/sdk\"
cd '$ROOT/app'
if ! \"\$SDK/platform-tools/adb\" devices | grep -q emulator; then
  (\"\$SDK/emulator/emulator\" -avd \"\$(\"\$SDK/emulator/emulator\" -list-avds | head -1)\" >/dev/null 2>&1 &)
fi
\"\$SDK/platform-tools/adb\" wait-for-device
until [ \"\$(\"\$SDK/platform-tools/adb\" shell getprop sys.boot_completed | tr -d '\\r')\" = 1 ]; do sleep 2; done
flutter run -d emulator-5554"
fi
echo "Started. Each part runs in its own Terminal window. To stop a part, press q (apps) or Ctrl+C (API) in its window."
