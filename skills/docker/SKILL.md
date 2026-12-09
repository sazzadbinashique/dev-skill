---
name: docker
description: Docker and Docker Compose for Laravel/PHP, Node, Next.js and Nuxt apps with MySQL, Redis and Nginx. Use when writing or reviewing a Dockerfile, a multi-stage build, compose.yaml for local development or production, .dockerignore, image size and caching problems, container security (non-root, secrets, scanning), healthchecks, or containerizing an existing project. Includes production-ready templates.
---

# Docker & Compose

Production templates for Laravel (PHP-FPM + Nginx), Next.js (standalone), Nuxt (Nitro) and a dev compose stack are in [references/templates.md](references/templates.md).

## Step 0: Inspect

```bash
ls Dockerfile* compose.y*ml docker-compose.y*ml .dockerignore docker/ 2>/dev/null
grep -q laravel/sail composer.json && echo "Laravel Sail in use"
docker --version; docker compose version
cat .nvmrc 2>/dev/null; grep '"php"' composer.json      # match runtime versions
```

- If the project uses **Laravel Sail** or has an existing Docker setup, extend it. Do not replace it without asking.
- Read every existing Dockerfile and compose file in full before editing. Keep service names, volumes and ports stable, because other tooling such as CI and `.env` files depends on them.
- Match base-image versions to the project: PHP from `composer.json`, Node from `.nvmrc` or `engines`, and MySQL and Redis from production.

## Dockerfile principles

1. **Use multi-stage builds**: build tools (Composer, Node, compilers) stay in builder stages, and the final image holds only runtime artifacts.
2. **Use official, pinned base images**: `php:8.4-fpm-alpine`, `node:24-alpine`, `nginx:1.27-alpine`. Pin a minor or patch version, and pin a digest (`@sha256:...`) for maximum reproducibility. Never use bare `latest`.
3. **Order layers for the cache**: copy the lockfiles, install dependencies, then copy the source. Source edits then do not reinstall dependencies.
4. **Use BuildKit cache mounts** for package caches: `RUN --mount=type=cache,target=/root/.npm npm ci`.
5. **Run as non-root**: `USER www-data`, `USER node` or a dedicated UID. Copy files with `--chown`.
6. **Keep secrets out of images.** Never `COPY .env` and never pass secrets with `ARG`/`ENV`. Use build secrets (`RUN --mount=type=secret,id=composer_auth ...`) for private registries, and runtime env vars or orchestrator secrets for app config.
7. **Use a `.dockerignore`** to exclude `.git`, `node_modules`, `vendor`, `.env*`, logs, tests output and local storage. This speeds builds and prevents secret leaks.
8. **Run one concern per container**: PHP-FPM, Nginx, the queue worker and the scheduler are separate services from the same app image with different commands.
9. **Define a healthcheck** for each long-running service, either in the image or in compose.
10. **Use exec-form `CMD`/`ENTRYPOINT`** (`["php-fpm"]`) so signals reach the process and shutdowns are graceful.

## Laravel in containers: key decisions

- **Config caching** needs runtime env vars, so run `php artisan optimize` at container start (entrypoint), not at build time. Route and view caching could be done at build time, but keeping it all in one place is simpler.
- **Migrations** run once per deploy as a separate release step or one-off job (`docker compose run --rm app php artisan migrate --force`), never in every replica's entrypoint.
- **Storage**: use S3 or another object store for uploads in multi-replica setups. Local `storage/app` needs a shared volume. Logs go to `stderr` (`LOG_CHANNEL=stderr`) so the platform collects them.
- **Queue and scheduler**: run the same image with `php artisan queue:work` (or `horizon`) and `php artisan schedule:work`.
- **OPcache** in production uses `opcache.validate_timestamps=0`. The code is immutable in the image, so a new deploy means a new container.

## Compose guidelines

- Name the file `compose.yaml` and omit the top-level `version:` key, which is obsolete in Compose v2.
- Use `depends_on` with `condition: service_healthy` so the app waits for MySQL and Redis to be ready.
- Use named volumes for database data, and bind mounts only for source code in development.
- Put configuration in `.env` with `${VAR:-default}` substitution, and commit an `.env.example`, never `.env`.
- Use `profiles:` for optional services (mailpit, phpMyAdmin) so the default `up` stays lean.
- In production, drop source bind mounts, set `restart: unless-stopped` and resource limits, and publish only the reverse proxy's ports. Do not publish database ports on public hosts.

## Security checklist

- Run as non-root, use a minimal base, install no build tools in the final stage, and remove package caches.
- Scan images with `docker scout cves <image>` or `trivy image <image>` in CI, and fail on critical findings with available fixes.
- Use a read-only root filesystem where feasible (`read_only: true` plus `tmpfs` for `/tmp` and writable paths), and `cap_drop: [ALL]` for app containers.
- Never mount the Docker socket into app containers.
- Rebuild regularly to pick up base-image security patches. Use Dependabot or Renovate on Dockerfiles.

## Performance and size

- Alpine images are small, but musl can affect some native modules. Use `-slim` (Debian) variants if you hit compatibility issues.
- Use `composer install --no-dev --classmap-authoritative`, and `npm ci` followed by `npm prune --omit=dev` (or standalone output for Next.js).
- Inspect image layers with `docker history <image>` or `dive`.
- Use `cache-from` and `cache-to` with `type=gha` or a registry cache in CI (see `github-actions`).

## Verification

```bash
docker compose config --quiet            # validate compose syntax and interpolation
docker build --target production -t app:test .
docker run --rm app:test php -v          # smoke test
docker compose up -d && docker compose ps    # all healthy?
docker compose logs -f app
trivy image app:test                     # or docker scout cves app:test
```
