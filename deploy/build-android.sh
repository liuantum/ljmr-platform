#!/usr/bin/env bash
# Builds the JMR customer Android app (signed release APK) inside Docker, so this machine needs no Flutter or Android Studio.
#   bash deploy/build-android.sh                      # uses the current public address in /var/lib/ljmr/public-url
#   bash deploy/build-android.sh https://app.example  # or the address the app should talk to
# The APK is written to build/android/. The first run downloads the Android SDK and takes a while; later runs are faster.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
API_URL="${1:-$(cat /var/lib/ljmr/public-url 2>/dev/null || true)}"
API_URL="${API_URL%/}"
if [[ ! $API_URL =~ ^https:// ]]; then
  echo "Give the public https address the app should use, for example: bash deploy/build-android.sh https://your-address" >&2
  exit 1
fi
if curl -fsS --max-time 10 "$API_URL/api/health" >/dev/null 2>&1; then
  echo "Server answers at $API_URL"
else
  echo "Warning: $API_URL/api/health did not answer. The app will not work until the server is reachable there." >&2
fi

KEYS="$HOME/ljmr-keys"          # release signing key: outside the repository, never commit or share it
OUT="$ROOT/build/android"
mkdir -p "$KEYS" "$OUT"
chmod 700 "$KEYS"

echo "==> Preparing the Android build tools (first time: 10-20 minutes)"
sudo docker build -t ljmr-android-builder "$ROOT/deploy/android"

if [ ! -f "$KEYS/key.properties" ]; then
  echo "==> Creating the JMR release signing key (once)"
  PASS="$(openssl rand -hex 16)"
  sudo docker run --rm -v "$KEYS:/keys" ljmr-android-builder keytool -genkeypair -noprompt \
    -keystore /keys/jmr-release.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias jmr \
    -storepass "$PASS" -keypass "$PASS" -dname "CN=Lalitha JMR Transport Services, O=JMR Transport, C=IN" >/dev/null
  printf 'storeFile=/keys/jmr-release.jks\nstorePassword=%s\nkeyAlias=jmr\nkeyPassword=%s\n' "$PASS" "$PASS" > "$KEYS/key.properties"
  sudo chown -R "$(id -u):$(id -g)" "$KEYS"
  chmod 600 "$KEYS"/*
  echo "Saved in $KEYS. Back this folder up: every future app update must be signed with this same key."
fi

# Always increasing, so each new APK installs over the previous one.
BUILD_NUMBER=$(( $(date +%s) / 60 ))

echo "==> Checking and building the app (first time: 15-30 minutes)"
sudo docker run --rm \
  -v "$ROOT/app:/src:ro" -v "$KEYS:/keys:ro" -v "$OUT:/out" \
  -v ljmr-gradle-cache:/root/.gradle -v ljmr-pub-cache:/root/.pub-cache \
  -e API_URL="$API_URL" -e BUILD_NUMBER="$BUILD_NUMBER" -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" \
  ljmr-android-builder bash -euc '
    cp -r /src/. /work/ && cd /work
    rm -rf build .dart_tool android/local.properties android/.gradle
    cp /keys/key.properties android/key.properties
    # This laptop has less memory than the 8 GB the project asks Gradle for.
    sed -i "s/^org.gradle.jvmargs=.*/org.gradle.jvmargs=-Xmx3G -XX:MaxMetaspaceSize=1G -XX:+HeapDumpOnOutOfMemoryError/" android/gradle.properties
    flutter pub get --enforce-lockfile
    echo "--- flutter analyze"; flutter analyze
    echo "--- flutter test";    flutter test
    echo "--- building APK for $API_URL"
    flutter build apk --release --dart-define=API_BASE_URL="$API_URL" --build-number="$BUILD_NUMBER"
    VERSION=$(grep "^version:" pubspec.yaml | sed "s/version: *//; s/+.*//")
    NAME="JMR-Transport-$VERSION-$BUILD_NUMBER.apk"
    cp build/app/outputs/flutter-apk/app-release.apk "/out/$NAME"
    echo "$NAME" > /out/latest.txt
    echo "$API_URL" > /out/latest-api-url.txt
    chown "$HOST_UID:$HOST_GID" /out/*
  '
echo
echo "Done: $OUT/$(cat "$OUT/latest.txt")"
echo "The app talks to: $API_URL"
