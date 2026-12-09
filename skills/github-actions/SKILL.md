---
name: github-actions
description: GitHub Actions CI/CD for Laravel/PHP and JavaScript (React, Next.js, Vue, Nuxt) projects. Use when creating, fixing or speeding up workflows; running tests with MySQL or Redis service containers; linting and static analysis; caching Composer and npm; building and pushing Docker images; deploying over SSH or to cloud with OIDC; environments and approvals; secrets; reusable workflows; Dependabot; or hardening workflow security (permissions, pinning, script injection, pull_request_target). Includes templates.
---

# GitHub Actions & CI/CD

Templates (Laravel CI, JS CI, Docker build and push, SSH deploy, Dependabot) are in [references/workflows.md](references/workflows.md).

## Step 0: Inspect

```bash
ls -la .github/workflows/ .github/actions/ .github/dependabot.yml 2>/dev/null
cat .github/workflows/*.yml
cat composer.json package.json | grep -A15 '"scripts"'    # reuse project scripts in CI
cat phpunit.xml | grep -E '<env name="(DB_|CACHE|QUEUE|SESSION)'   # env overrides that affect CI
```

- Extend the existing workflows rather than adding parallel ones that duplicate work. Keep job names stable, because branch protection "required checks" reference them.
- CI should run **the same commands developers run locally** (`composer test`, `npm run lint`). Do not invent CI-only logic.

## Pipeline design

```
PR / push ─► lint + static analysis ─┐
          └► tests (matrix if needed) ┼─► build artifact or image ─► deploy staging ─► (approval) ─► deploy production
          └► security audit ──────────┘
```

- Fail fast: put cheap checks (lint, format) in a separate job running in parallel with tests.
- **Build once, deploy the same artifact** (image digest or tarball) to every environment.
- Deploy from `main` (or tags) only, through **environments** (`staging`, `production`) with protection rules and required reviewers for production.
- Use a `concurrency` group per workflow and ref. Cancel superseded PR runs, but **never cancel in-progress deploys** (`cancel-in-progress: false` for deploy jobs).
- Set `timeout-minutes` on every job. The default is 6 hours.

## Security hardening (mandatory)

```yaml
permissions:
  contents: read          # workflow-level least privilege; grant more per job only where needed
```

- **Pin actions**: official `actions/*` and well-known vendors (`docker/*`, `shivammathur/setup-php`) to a major tag at minimum. Pin third-party or low-trust actions to a **full commit SHA** with a version comment. Let Dependabot keep them updated.
- **Prevent script injection**: never interpolate untrusted context directly into `run:`. This includes PR titles, branch names, issue bodies and commit messages.
  ```yaml
  # BAD:  run: echo "${{ github.event.pull_request.title }}"
  # GOOD:
  env:
    PR_TITLE: ${{ github.event.pull_request.title }}
  run: echo "$PR_TITLE"
  ```
- **`pull_request_target`** runs with secrets in the base repo context. Never check out and execute PR code in it. Use `pull_request` for building and testing contributions.
- Store secrets in **environment secrets** for deploy credentials, so only jobs bound to that environment can read them. Never `echo` secrets, and mask derived values with `::add-mask::`.
- Prefer **OIDC** (`permissions: id-token: write`) for cloud deploys (AWS, GCP, Azure) over long-lived keys.
- For SSH deploys, use a dedicated deploy key with restricted server permissions, and pin `known_hosts` from a secret. Never disable host key checking.
- Run dependency audits (`composer audit`, `npm audit --omit=dev`) and image scans in CI.

## Caching

- Node: `actions/setup-node` with `cache: npm` (or `pnpm`/`yarn`), keyed on the lockfile automatically.
- Composer: `actions/cache` on the Composer cache directory, keyed on `hashFiles('composer.lock')`.
- Docker: `cache-from: type=gha` and `cache-to: type=gha,mode=max` with `docker/build-push-action`.
- Cache **downloaded packages**, not `vendor/` or `node_modules/` directly, unless measured faster for the project.

## Laravel CI essentials

- Use `shivammathur/setup-php` with the extensions the app needs and `coverage: none` unless you are collecting coverage.
- Use MySQL and Redis **service containers** that match production versions, with health checks.
- Check `phpunit.xml` for forced `DB_CONNECTION=sqlite` env entries. Job-level env vars only override `<env>` entries that lack `force="true"`.
- Build frontend assets (`npm ci && npm run build`) before tests if feature tests render Vite-backed views. Otherwise Laravel throws a Vite manifest error.
- Run `php artisan test --parallel` for large suites, with `brianium/paratest` installed.

## Reuse (DRY) without over-abstraction

- **Composite action** (`.github/actions/setup-app/action.yml`) for repeated setup steps within one repo.
- **Reusable workflow** (`on: workflow_call`) for whole pipelines shared across repos.
- Do not create these for a single workflow. Duplication across two jobs is fine.

## Debugging failing workflows

- Read the failing step's log first. Re-run with debug logging by setting the secret or variable `ACTIONS_STEP_DEBUG=true`.
- "Works locally, fails in CI" usually comes from env differences (missing `.env`, APP_KEY, extensions), service readiness (no health check), timezone or locale, case-sensitive filesystem paths (Linux runners versus Windows or macOS dev machines), or the Node or PHP version.
- Validate workflow syntax locally with `actionlint` if available.

## Verification

- Run `actionlint` locally if installed.
- Push to a branch and open a draft PR to exercise the workflow, then confirm every job is green and caches are hit on the second run.
- For deploy workflows, test against staging first. Confirm that environment protection rules are configured in the repository settings, which the user must do in the GitHub UI.
