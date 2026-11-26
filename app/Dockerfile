# LJMR web (customer, staff and admin portals). Build: docker build -t ljmr-web app
FROM ghcr.io/cirruslabs/flutter:3.50.0 AS build
WORKDIR /src
# pubspec.lock pins the exact package versions that were tested.
COPY pubspec.yaml pubspec.lock ./
COPY lib ./lib
COPY assets ./assets
COPY analysis_options.yaml ./
# The project's own web folder: JMR icons, favicon, page title and theme colour.
COPY web ./web
# `flutter create` only adds files that are missing, so the web folder above is kept as it is.
RUN flutter create --platforms=web --project-name ljmr . >/dev/null && flutter pub get --enforce-lockfile
# API calls go to the same domain (/api), which nginx forwards to the backend.
RUN flutter build web --release

FROM nginx:1.27-alpine
ENV API_UPSTREAM=api:4000
COPY deploy/nginx.conf /etc/nginx/templates/default.conf.template
COPY --from=build /src/build/web /usr/share/nginx/html
EXPOSE 80
