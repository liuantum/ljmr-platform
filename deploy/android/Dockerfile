# Toolchain for building the LJMR Android app (APK) on the home server, without installing Flutter or Android Studio.
# Used by deploy/build-android.sh; the app's source is mounted in at run time, not copied into the image.
FROM debian:bookworm-slim
ARG FLUTTER_VERSION=3.50.0
ARG CMDLINE_TOOLS=commandlinetools-linux-15859902_latest.zip
ARG CMDLINE_TOOLS_SHA256=4e4c464f145a7512b57d088ac6c278c03c9eea610886b35a5e0804e74eedf583
ENV ANDROID_HOME=/opt/android-sdk ANDROID_SDK_ROOT=/opt/android-sdk \
    FLUTTER_SUPPRESS_ANALYTICS=true CI=true \
    PATH="/opt/flutter/bin:/opt/flutter/bin/cache/dart-sdk/bin:/opt/android-sdk/cmdline-tools/latest/bin:/opt/android-sdk/platform-tools:$PATH"

RUN apt-get update && apt-get install -y --no-install-recommends \
      git curl unzip xz-utils zip ca-certificates openjdk-17-jdk-headless \
  && rm -rf /var/lib/apt/lists/*

# Android command-line tools (checksum from developer.android.com), licences accepted, platform tools.
# Gradle downloads the exact SDK platform, build tools and NDK the app asks for on the first build.
RUN mkdir -p "$ANDROID_HOME/cmdline-tools" \
  && curl -fsSL -o /tmp/tools.zip "https://dl.google.com/android/repository/$CMDLINE_TOOLS" \
  && echo "$CMDLINE_TOOLS_SHA256  /tmp/tools.zip" | sha256sum -c - \
  && unzip -q /tmp/tools.zip -d "$ANDROID_HOME/cmdline-tools" \
  && mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest" \
  && rm /tmp/tools.zip \
  && yes | sdkmanager --licenses >/dev/null \
  && sdkmanager "platform-tools" >/dev/null

# Flutter at the same version as the web build.
RUN git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git /opt/flutter \
  && git config --global --add safe.directory /opt/flutter \
  && flutter config --no-analytics --android-sdk "$ANDROID_HOME" >/dev/null \
  && flutter precache --android
RUN (yes | flutter doctor --android-licenses >/dev/null 2>&1) || true

WORKDIR /work
