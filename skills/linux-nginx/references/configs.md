# Linux & Nginx config templates

Replace `example.com`, paths, the PHP version and users. Inspect existing configs before merging these in.

## Laravel site (HTTP→HTTPS, PHP-FPM)

```nginx
# /etc/nginx/sites-available/example.com
server {
    listen 80;
    listen [::]:80;
    server_name example.com www.example.com;

    location /.well-known/acme-challenge/ { root /var/www/letsencrypt; }
    location / { return 301 https://example.com$request_uri; }
}

server {
    listen 443 ssl;
    listen [::]:443 ssl;
    http2 on;
    server_name www.example.com;
    ssl_certificate     /etc/letsencrypt/live/example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/example.com/privkey.pem;
    return 301 https://example.com$request_uri;
}

server {
    listen 443 ssl;
    listen [::]:443 ssl;
    http2 on;
    server_name example.com;

    root /srv/example.com/current/public;
    index index.php;
    charset utf-8;
    client_max_body_size 22m;
    server_tokens off;

    ssl_certificate     /etc/letsencrypt/live/example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/example.com/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_session_cache shared:SSL:10m;
    ssl_session_timeout 1d;

    include snippets/security-headers.conf;

    access_log /var/log/nginx/example.com.access.log;
    error_log  /var/log/nginx/example.com.error.log warn;

    location / {
        try_files $uri $uri/ /index.php?$query_string;
    }

    location /build/ {
        expires 1y;
        add_header Cache-Control "public, immutable";
        include snippets/security-headers.conf;   # add_header in a location drops inherited headers
        access_log off;
        try_files $uri =404;
    }

    location = /favicon.ico { access_log off; log_not_found off; }
    location = /robots.txt  { access_log off; log_not_found off; }

    error_page 404 /index.php;

    location ~ ^/index\.php(/|$) {
        fastcgi_pass unix:/run/php/php8.4-fpm-example.sock;
        fastcgi_split_path_info ^(.+\.php)(/.*)$;
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME $realpath_root$fastcgi_script_name;
        fastcgi_param DOCUMENT_ROOT $realpath_root;
        fastcgi_hide_header X-Powered-By;
        fastcgi_read_timeout 60s;
        fastcgi_buffers 16 16k;
        fastcgi_buffer_size 32k;
    }

    location ~ \.php$ { return 404; }        # never execute other PHP files
    location ~ /\.(?!well-known).* { deny all; }
}
```

```nginx
# /etc/nginx/snippets/security-headers.conf
add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
add_header X-Content-Type-Options "nosniff" always;
add_header X-Frame-Options "SAMEORIGIN" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;
add_header Permissions-Policy "camera=(), microphone=(), geolocation=()" always;
```

```nginx
# /etc/nginx/conf.d/gzip.conf (if not already enabled in nginx.conf)
gzip on;
gzip_vary on;
gzip_comp_level 5;
gzip_min_length 1024;
gzip_proxied any;
gzip_types text/plain text/css application/json application/javascript text/xml application/xml image/svg+xml;
```

Enable and test it:

```bash
sudo ln -s /etc/nginx/sites-available/example.com /etc/nginx/sites-enabled/
sudo nginx -t && sudo systemctl reload nginx
sudo certbot --nginx -d example.com -d www.example.com   # or certonly --webroot -w /var/www/letsencrypt
```

## Dedicated PHP-FPM pool (isolation per app)

```ini
; /etc/php/8.4/fpm/pool.d/example.conf
[example]
user = www-data
group = www-data
listen = /run/php/php8.4-fpm-example.sock
listen.owner = www-data
listen.group = www-data
listen.mode = 0660

pm = dynamic
pm.max_children = 40
pm.start_servers = 8
pm.min_spare_servers = 4
pm.max_spare_servers = 12
pm.max_requests = 500
pm.status_path = /fpm-status

request_terminate_timeout = 60s
request_slowlog_timeout = 5s
slowlog = /var/log/php8.4-fpm-example-slow.log

php_admin_value[error_log] = /var/log/php8.4-fpm-example-error.log
php_admin_flag[log_errors] = on
php_admin_value[open_basedir] = /srv/example.com:/tmp
```

Test and reload with `sudo php-fpm8.4 -t && sudo systemctl reload php8.4-fpm`.

## Node app (Next.js or Nuxt) behind Nginx

```nginx
upstream web_app {
    server 127.0.0.1:3000;
    keepalive 32;
}

server {
    listen 443 ssl;
    listen [::]:443 ssl;
    http2 on;
    server_name app.example.com;
    ssl_certificate     /etc/letsencrypt/live/app.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/app.example.com/privkey.pem;
    include snippets/security-headers.conf;

    location /_next/static/ {               # Nuxt: /_nuxt/
        proxy_pass http://web_app;
        expires 1y;
        add_header Cache-Control "public, immutable";
        include snippets/security-headers.conf;
    }

    location / {
        proxy_pass http://web_app;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Upgrade $http_upgrade;       # WebSockets / HMR
        proxy_set_header Connection $connection_upgrade;
        proxy_read_timeout 60s;
    }
}

# http {} context, once:
map $http_upgrade $connection_upgrade { default upgrade; '' ''; }
```

The `Connection ""` default from the map keeps upstream keepalive working for normal requests.

## systemd units

```ini
# /etc/systemd/system/example-queue.service
[Unit]
Description=Example Laravel queue worker
After=network.target mysql.service redis-server.service

[Service]
User=www-data
Group=www-data
WorkingDirectory=/srv/example.com/current
ExecStart=/usr/bin/php artisan queue:work redis --queue=high,default --sleep=3 --tries=3 --max-time=3600
# Horizon instead: ExecStart=/usr/bin/php artisan horizon
Restart=always
RestartSec=5
KillSignal=SIGTERM
TimeoutStopSec=60
NoNewPrivileges=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
```

```ini
# /etc/systemd/system/example-scheduler.service
[Unit]
Description=Example Laravel scheduler run

[Service]
Type=oneshot
User=www-data
WorkingDirectory=/srv/example.com/current
ExecStart=/usr/bin/php artisan schedule:run
```

```ini
# /etc/systemd/system/example-scheduler.timer
[Unit]
Description=Run Laravel scheduler every minute

[Timer]
OnCalendar=*-*-* *:*:00
AccuracySec=1s
Persistent=true

[Install]
WantedBy=timers.target
```

```ini
# /etc/systemd/system/web-app.service (Next.js standalone or Nuxt .output)
[Unit]
Description=Web app (Node)
After=network.target

[Service]
User=deploy
WorkingDirectory=/srv/web-app/current
EnvironmentFile=/srv/web-app/shared/.env
ExecStart=/usr/bin/node server.js
# Nuxt: ExecStart=/usr/bin/node .output/server/index.mjs
Restart=always
RestartSec=3
NoNewPrivileges=true
MemoryMax=1G

[Install]
WantedBy=multi-user.target
```

Activate them:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now example-queue.service example-scheduler.timer
```

## Zero-downtime Laravel deploy script

Run this on the server as the deploy user. A CI job can call it over SSH (see `github-actions`).

```bash
#!/usr/bin/env bash
# /srv/example.com/deploy.sh <git-ref>
set -Eeuo pipefail

APP_DIR=/srv/example.com
REPO=git@github.com:org/example.git
REF="${1:-main}"
RELEASE="$APP_DIR/releases/$(date +%Y%m%d%H%M%S)"
KEEP=5
PHP_FPM_SERVICE=php8.4-fpm

log() { printf '\n==> %s\n' "$*"; }
trap 'log "Deploy FAILED: current release unchanged"; rm -rf "$RELEASE"' ERR

log "Cloning $REF"
git clone --depth 1 --branch "$REF" "$REPO" "$RELEASE"

log "Linking shared files"
ln -s "$APP_DIR/shared/.env" "$RELEASE/.env"
rm -rf "$RELEASE/storage"
ln -s "$APP_DIR/shared/storage" "$RELEASE/storage"

log "Installing dependencies"
cd "$RELEASE"
composer install --no-dev --prefer-dist --no-interaction --no-progress --optimize-autoloader
npm ci --no-audit --no-fund && npm run build && rm -rf node_modules

log "Migrating and caching"
php artisan migrate --force
php artisan optimize
php artisan storage:link || true

log "Switching release"
ln -sfn "$RELEASE" "$APP_DIR/current.tmp"
mv -Tf "$APP_DIR/current.tmp" "$APP_DIR/current"      # atomic rename

sudo systemctl reload "$PHP_FPM_SERVICE"              # clears OPcache; allow via sudoers for this command only
php "$APP_DIR/current/artisan" queue:restart

log "Health check"
curl -fsS --retry 5 --retry-delay 2 https://example.com/up >/dev/null

log "Pruning old releases"
ls -1dt "$APP_DIR"/releases/* | tail -n +$((KEEP + 1)) | xargs -r rm -rf

trap - ERR
log "Deployed $REF -> $RELEASE"
```

To roll back, point `current` at the previous release, then reload PHP-FPM and restart the queue:

```bash
PREV=$(ls -1dt /srv/example.com/releases/* | sed -n 2p)
ln -sfn "$PREV" /srv/example.com/current.tmp && mv -Tf /srv/example.com/current.tmp /srv/example.com/current
sudo systemctl reload php8.4-fpm && php /srv/example.com/current/artisan queue:restart
```

Database migrations are not rolled back automatically. Design them to be backward-compatible (expand/contract, see `mysql`) so the previous release works with the new schema.

The minimal sudoers rule for the deploy user (`sudo visudo -f /etc/sudoers.d/deploy`):

```
deploy ALL=(root) NOPASSWD: /usr/bin/systemctl reload php8.4-fpm
```
