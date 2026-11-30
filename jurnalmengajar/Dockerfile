ARG FLUTTER_VERSION=3.47.9-003

FROM jfxs/flutter:${FLUTTER_VERSION} AS builder

WORKDIR /app
ENV PUB_CACHE=/app/.pub-cache

COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get

COPY . .
RUN flutter build web --release --base-href=/

FROM nginx:1.27-alpine

COPY --from=builder /app/build/web /usr/share/nginx/html
COPY nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 80
