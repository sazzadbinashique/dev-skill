# Docker templates

Adapt the versions, extensions and paths to the project. Each template assumes the project's standard layout and build scripts.

## .dockerignore (Laravel + Vite)

```gitignore
.git
.github
.idea
.vscode
node_modules
vendor
public/build
public/hot
public/storage
storage/logs/*
storage/framework/cache/*
storage/framework/sessions/*
storage/framework/views/*
bootstrap/cache/*.php
.env
.env.*
!.env.example
tests/coverage
*.log
docker-compose.override.yml
compose.override.yaml
```

## Laravel production image (PHP-FPM)

```dockerfile
# syntax=docker/dockerfile:1
ARG PHP_VERSION=8.4
ARG NODE_VERSION=24

############################
# Base: PHP + extensions
############################
FROM php:${PHP_VERSION}-fpm-alpine AS base

# install-php-extensions handles build deps and cleans them up
COPY --from=mlocati/php-extension-installer:2 /usr/bin/install-php-extensions /usr/local/bin/
RUN install-php-extensions pdo_mysql redis intl zip bcmath opcache pcntl exif gd

WORKDIR /var/www/html

############################
# Composer dependencies (validated against the real PHP runtime)
############################
FROM base AS vendor
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer
COPY composer.json composer.lock ./
RUN --mount=type=cache,target=/root/.composer/cache \
    composer install --no-dev --no-scripts --no-autoloader --prefer-dist --no-interaction --no-progress
COPY . .
RUN composer dump-autoload --no-dev --classmap-authoritative --no-interaction

############################
# Frontend assets
############################
FROM node:${NODE_VERSION}-alpine AS assets
WORKDIR /app
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm npm ci
COPY . .
# Some Vite builds import CSS/JS from vendor packages (e.g. Livewire, Flux, Ziggy)
COPY --from=vendor /var/www/html/vendor ./vendor
RUN npm run build

############################
# Production runtime
############################
FROM base AS production
ENV APP_ENV=production \
    LOG_CHANNEL=stderr

RUN mv "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"
COPY docker/php/opcache.ini docker/php/app.ini $PHP_INI_DIR/conf.d/
COPY docker/entrypoint.sh /usr/local/bin/entrypoint
RUN chmod +x /usr/local/bin/entrypoint

COPY --chown=www-data:www-data . .
COPY --chown=www-data:www-data --from=vendor /var/www/html/vendor ./vendor
COPY --chown=www-data:www-data --from=assets /app/public/build ./public/build

USER www-data
EXPOSE 9000
# Liveness is checked end-to-end through Nginx on Laravel's /up route (11+); see the web service healthcheck
ENTRYPOINT ["entrypoint"]
CMD ["php-fpm"]
```

```ini
; docker/php/opcache.ini
opcache.enable=1
opcache.memory_consumption=256
opcache.interned_strings_buffer=16
opcache.max_accelerated_files=20000
opcache.validate_timestamps=0
opcache.save_comments=1
```

```ini
; docker/php/app.ini
expose_php=Off
memory_limit=256M
upload_max_filesize=20M
post_max_size=22M
max_execution_time=30
```

```sh
#!/bin/sh
# docker/entrypoint.sh: cache config with runtime env, then hand off to CMD
set -e

if [ "$1" = "php-fpm" ] || [ "$1" = "php" ]; then
  php artisan optimize
  # Uploads on a shared volume? Ensure the public symlink exists:
  # php artisan storage:link || true
fi

exec "$@"
```

The same image runs every role. Only the command changes:
- web: `php-fpm` (behind Nginx)
- queue: `php artisan queue:work --tries=3 --max-time=3600`, or `php artisan horizon`
- scheduler: `php artisan schedule:work`
- release step: `php artisan migrate --force`

## Nginx container for Laravel

```dockerfile
# docker/nginx/Dockerfile: serves public/ and proxies PHP to the app service
FROM nginx:1.27-alpine
COPY docker/nginx/default.conf /etc/nginx/conf.d/default.conf
COPY public /var/www/html/public
# For built assets, copy from the app image instead: COPY --from=app-image /var/www/html/public /var/www/html/public
```

```nginx
# docker/nginx/default.conf
server {
    listen 80;
    server_name _;
    root /var/www/html/public;
    index index.php;
    client_max_body_size 22m;

    location / {
        try_files $uri $uri/ /index.php?$query_string;
    }

    location ~* \.(?:css|js|woff2?|svg|png|jpe?g|gif|webp|avif|ico)$ {
        expires 1y;
        add_header Cache-Control "public, immutable";
        access_log off;
        try_files $uri =404;
    }

    location ~ ^/index\.php(/|$) {
        fastcgi_pass app:9000;
        fastcgi_split_path_info ^(.+\.php)(/.*)$;
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME /var/www/html/public/index.php;
        fastcgi_param DOCUMENT_ROOT /var/www/html/public;
        fastcgi_hide_header X-Powered-By;
    }

    location ~ \.php$ { return 404; }
    location ~ /\.(?!well-known) { deny all; }
}
```

## Local development stack (compose.yaml)

```yaml
services:
  app:
    build:
      context: .
      target: base            # dev: base image + bind-mounted source
    volumes:
      - .:/var/www/html
    environment:
      DB_HOST: mysql
      REDIS_HOST: redis
    depends_on:
      mysql: { condition: service_healthy }
      redis: { condition: service_healthy }

  web:
    image: nginx:1.27-alpine
    ports:
      - "${APP_PORT:-8080}:80"
    volumes:
      - .:/var/www/html:ro
      - ./docker/nginx/default.conf:/etc/nginx/conf.d/default.conf:ro
    depends_on: [app]
    healthcheck:
      test: ["CMD", "wget", "-qO-", "http://127.0.0.1/up"]
      interval: 10s
      timeout: 3s
      retries: 5

  mysql:
    image: mysql:8.4
    environment:
      MYSQL_DATABASE: ${DB_DATABASE:-app}
      MYSQL_USER: ${DB_USERNAME:-app}
      MYSQL_PASSWORD: ${DB_PASSWORD:-secret}
      MYSQL_ROOT_PASSWORD: ${DB_ROOT_PASSWORD:-root}
    ports:
      - "127.0.0.1:${FORWARD_DB_PORT:-3306}:3306"    # loopback only
    volumes:
      - mysql-data:/var/lib/mysql
    healthcheck:
      test: ["CMD", "mysqladmin", "ping", "-h", "127.0.0.1", "--silent"]
      interval: 5s
      timeout: 3s
      retries: 20

  redis:
    image: redis:7-alpine
    volumes:
      - redis-data:/data
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]
      interval: 5s
      timeout: 3s
      retries: 20

  queue:
    build: { context: ., target: base }
    command: php artisan queue:listen --tries=1   # listen = reloads code in dev
    volumes: [".:/var/www/html"]
    depends_on: [app]

  mailpit:
    image: axllent/mailpit
    profiles: [mail]
    ports: ["127.0.0.1:8025:8025"]

volumes:
  mysql-data:
  redis-data:
```

The dev `base` stage has no Composer. Either add `COPY --from=composer:2 /usr/bin/composer /usr/bin/composer` to `base`, or run Composer through a one-off `composer:2` container.

## Next.js (standalone output)

Requires `output: 'standalone'` in `next.config.js`. Inspect the existing config and add only that key.

```dockerfile
# syntax=docker/dockerfile:1
ARG NODE_VERSION=24

FROM node:${NODE_VERSION}-alpine AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm npm ci

FROM node:${NODE_VERSION}-alpine AS builder
WORKDIR /app
ENV NEXT_TELEMETRY_DISABLED=1
COPY --from=deps /app/node_modules ./node_modules
COPY . .
# NEXT_PUBLIC_* vars are inlined at build time: pass them as build args if needed
RUN npm run build

FROM node:${NODE_VERSION}-alpine AS runner
WORKDIR /app
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 PORT=3000 HOSTNAME=0.0.0.0
COPY --from=builder --chown=node:node /app/public ./public
COPY --from=builder --chown=node:node /app/.next/standalone ./
COPY --from=builder --chown=node:node /app/.next/static ./.next/static
USER node
EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://127.0.0.1:3000/ >/dev/null || exit 1
CMD ["node", "server.js"]
```

Point the healthcheck at a lightweight route such as `/api/health` if the home page is heavy or requires auth.

## Nuxt (Nitro node-server output)

```dockerfile
# syntax=docker/dockerfile:1
ARG NODE_VERSION=24

FROM node:${NODE_VERSION}-alpine AS builder
WORKDIR /app
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm npm ci
COPY . .
RUN npm run build

FROM node:${NODE_VERSION}-alpine AS runner
WORKDIR /app
ENV NODE_ENV=production HOST=0.0.0.0 PORT=3000
COPY --from=builder --chown=node:node /app/.output ./.output
USER node
EXPOSE 3000
CMD ["node", ".output/server/index.mjs"]
```

Runtime configuration uses `NUXT_*` env vars, for example `NUXT_API_SECRET` overrides `runtimeConfig.apiSecret`. Inject them at runtime, never at build time.
