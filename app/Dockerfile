# LJMR web (customer, staff and admin portals). Build: docker build -t ljmr-web app
FROM ghcr.io/cirruslabs/flutter:3.50.0 AS build
WORKDIR /src
COPY pubspec.yaml ./
COPY lib ./lib
COPY assets ./assets
COPY analysis_options.yaml ./
RUN flutter create --platforms=web --project-name ljmr . >/dev/null && flutter pub get
# API calls go to the same domain (/api), which nginx forwards to the backend.
RUN flutter build web --release

FROM nginx:1.27-alpine
ENV API_UPSTREAM=api:4000
COPY deploy/nginx.conf /etc/nginx/templates/default.conf.template
COPY --from=build /src/build/web /usr/share/nginx/html
EXPOSE 80
