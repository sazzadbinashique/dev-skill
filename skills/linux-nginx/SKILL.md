---
name: linux-nginx
description: Linux server administration and Nginx for PHP-FPM/Laravel and Node (Next.js/Nuxt) apps. Use when configuring Nginx server blocks, reverse proxies, TLS with Let's Encrypt, security headers, gzip, caching or rate limiting; tuning PHP-FPM; writing systemd services for queue workers, schedulers or Node apps; hardening a server (SSH, firewall, users, permissions, updates); writing zero-downtime deploy scripts; or debugging 502, 504 and permission errors. Includes ready-to-adapt configs and a deploy script.
---

# Linux & Nginx

Ready-to-adapt configs (Laravel vhost with TLS, Node reverse proxy, PHP-FPM pool, systemd units and a zero-downtime deploy script) are in [references/configs.md](references/configs.md).

## Golden rules for servers

1. **Inspect the live state first**: `nginx -T` shows the full effective config, `systemctl status <svc>`, `ls -la /etc/nginx/sites-enabled/`, and `php-fpm -tt` or the pool files.
2. **Back up before editing**: `sudo cp file file.bak.$(date +%F-%H%M)`. Better still, keep configs in git or configuration management.
3. **Validate, then reload, never restart blindly**: `sudo nginx -t && sudo systemctl reload nginx`. A failed reload keeps the old config running. A failed restart takes the site down.
4. Change one thing at a time and watch the logs (`journalctl -u nginx -f`, `/var/log/nginx/error.log`).
5. Never run commands that are destructive or lock you out (firewall changes, SSH config) without a fallback session open and the user's confirmation.

## Step 0: Inspect

```bash
cat /etc/os-release; uname -r
nginx -v; sudo nginx -T 2>/dev/null | head -100
systemctl list-units --type=service --state=running | grep -E 'nginx|php|mysql|redis|supervisor|node'
ls /etc/php/*/fpm/pool.d/ 2>/dev/null
sudo ss -tlnp                      # what listens where
df -h; free -m
```

## Nginx essentials

- One server block per site, in `sites-available/` and symlinked into `sites-enabled/` (Debian and Ubuntu), or in `conf.d/*.conf`. Follow the existing convention.
- Laravel: `root` is the **`public/`** directory, never the project root. Only `index.php` is executed. Deny dotfiles except `.well-known`.
- Use `$realpath_root` in `SCRIPT_FILENAME` so symlinked release directories work with OPcache.
- Behind a load balancer or CDN, use `set_real_ip_from` plus `real_ip_header`, and configure Laravel `TrustProxies` to match. Otherwise rate limits and logs see the proxy's IP.
- Use `http2 on;` (Nginx 1.25.1+; older versions use `listen 443 ssl http2`).
- Cache static assets aggressively: Vite and Next emit hashed filenames, so use `Cache-Control: public, immutable` with `expires 1y`. Never cache HTML that way.
- `client_max_body_size` must match the app's upload limits and PHP's `post_max_size`.

## Security headers (do not weaken an existing CSP)

```nginx
add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;   # only once HTTPS is solid
add_header X-Content-Type-Options "nosniff" always;
add_header X-Frame-Options "SAMEORIGIN" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;
add_header Permissions-Policy "camera=(), microphone=(), geolocation=()" always;
server_tokens off;
```

Note that `add_header` in a `location` block **replaces** all inherited headers from the server level. Repeat them, or put them in an include file. Set CSP in the application when it needs nonces (Next.js, Laravel with Vite nonces).

## Rate limiting at the edge

```nginx
# http {} context
limit_req_zone $binary_remote_addr zone=login:10m rate=10r/m;
limit_req_zone $binary_remote_addr zone=api:10m rate=10r/s;

# server {} context
location = /login { limit_req zone=login burst=5 nodelay; limit_req_status 429; try_files $uri /index.php?$query_string; }
location /api/    { limit_req zone=api burst=20 nodelay; limit_req_status 429; try_files $uri /index.php?$query_string; }
```

Edge limits complement application limits (Laravel `throttle`). They do not replace them.

## PHP-FPM tuning

```ini
; /etc/php/8.4/fpm/pool.d/app.conf
pm = dynamic
pm.max_children = 40        ; (RAM available for PHP) / (avg worker RSS); measure RSS: ps -ylC php-fpm8.4 --sort:rss
pm.start_servers = 8
pm.min_spare_servers = 4
pm.max_spare_servers = 12
pm.max_requests = 500       ; recycle workers to contain memory leaks
request_terminate_timeout = 60s
```

Too few children gives 502s and 504s under load. Too many causes swapping. Check the `pm.status_path` output and the `max children reached` warnings in the FPM log.

## Server hardening checklist

- Create a non-root deploy user with sudo. **SSH keys only** (`PasswordAuthentication no`, `PermitRootLogin no`). Keep a second session open while you change SSH config.
- Firewall with `ufw default deny incoming`, then allow `OpenSSH`, `80` and `443`. Keep MySQL and Redis on private interfaces only.
- Enable `unattended-upgrades` for security updates, and `fail2ban` for SSH and auth endpoints.
- **Laravel permissions**: code is owned by the deploy user, and only `storage/` and `bootstrap/cache/` are writable by the web user (`www-data`). Never use `chmod 777`.
  ```bash
  sudo chown -R deploy:www-data /srv/app/shared/storage
  sudo find /srv/app/shared/storage -type d -exec chmod 2775 {} \;
  sudo find /srv/app/shared/storage -type f -exec chmod 664 {} \;
  ```
- Store secrets in `.env` files with `640` permissions, owned by `deploy:www-data`, outside any web root.
- Set up TLS with `certbot --nginx -d example.com` or the webroot method. Verify auto-renewal with `systemctl list-timers | grep certbot` and `certbot renew --dry-run`.

## Processes: systemd over ad-hoc

- Queue workers, Horizon, the scheduler and Node servers run as **systemd services** (or Supervisor if the server already uses it) with `Restart=always`, a non-root `User=` and resource limits.
- For the Laravel scheduler, use a systemd timer or cron: `* * * * * cd /srv/app/current && php artisan schedule:run >> /dev/null 2>&1`.
- For Node apps, use systemd directly. PM2 is optional, so add it only if the team uses it.

## Zero-downtime deploys (releases + symlink)

```
/srv/app/
├── releases/20261209-1430/   (immutable build)
├── shared/.env  shared/storage/
└── current -> releases/20261209-1430
```

Flow: upload or build a new release → link shared files → install dependencies → `php artisan migrate --force` → `php artisan optimize` → atomically switch the `current` symlink → reload PHP-FPM (clears OPcache) → `php artisan queue:restart` → health check → prune old releases, keeping 5. Roll back by pointing `current` to the previous release. The full script is in the references.

## Debugging playbook

| Symptom | Check |
|---|---|
| 502 Bad Gateway | Upstream down or socket path wrong: `systemctl status php8.4-fpm`, socket permissions, `fastcgi_pass` path, FPM `max_children` reached |
| 504 Gateway Timeout | Slow app or DB: `fastcgi_read_timeout` or `proxy_read_timeout`, slow query log, FPM slowlog (`request_slowlog_timeout`) |
| 403 Forbidden | Wrong `root`, missing `index`, directory permissions (each parent needs `+x` for nginx) |
| 404 on all Laravel routes | Missing `try_files ... /index.php?$query_string` |
| Permission denied in Laravel logs | `storage/` or `bootstrap/cache` ownership, or SELinux contexts on RHEL-family systems |
| Old code after deploy | OPcache: reload PHP-FPM. Check `$realpath_root` is used. |

## Verification

```bash
sudo nginx -t && sudo systemctl reload nginx
curl -sSI https://example.com | head -20                 # status and headers
curl -sS -o /dev/null -w '%{http_code} %{time_total}s\n' https://example.com/up
systemctl status app-queue.service --no-pager
journalctl -u app-queue.service -n 50 --no-pager
```
