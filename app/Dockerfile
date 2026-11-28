# LJMR web (customer, staff and admin portals). Build: docker build -t ljmr-web app
# Flutter is installed from the official repository at the exact version used in development.
FROM debian:bookworm-slim AS build
ARG FLUTTER_VERSION=3.50.0
RUN apt-get update && apt-get install -y --no-install-recommends git curl unzip xz-utils ca-certificates \
  && rm -rf /var/lib/apt/lists/* \
  && git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git /opt/flutter
ENV PATH="/opt/flutter/bin:/opt/flutter/bin/cache/dart-sdk/bin:$PATH" FLUTTER_SUPPRESS_ANALYTICS=true CI=true
RUN git config --global --add safe.directory /opt/flutter && flutter config --no-analytics --enable-web >/dev/null && flutter precache --web
WORKDIR /src
# pubspec.lock pins the exact package versions that were tested.
COPY pubspec.yaml pubspec.lock ./
COPY lib ./lib
COPY assets ./assets
COPY analysis_options.yaml ./
# The app's own unit tests, so `flutter analyze` in this image checks the same files as a normal checkout.
COPY test ./test
# The project's own web folder: JMR icons, favicon, page title and theme colour.
COPY web ./web
# `flutter create` only adds files that are missing, so the web folder above is kept as it is.
# It would also add Flutter's sample test/widget_test.dart (for a MyApp class this app does not have); remove it.
RUN flutter create --platforms=web --project-name ljmr . >/dev/null && rm -f test/widget_test.dart && flutter pub get --enforce-lockfile
# API calls go to the same domain (/api), which nginx forwards to the backend.
RUN flutter build web --release

FROM nginx:1.27-alpine
ENV API_UPSTREAM=api:4000
COPY deploy/nginx.conf /etc/nginx/templates/default.conf.template
COPY --from=build /src/build/web /usr/share/nginx/html
EXPOSE 80
