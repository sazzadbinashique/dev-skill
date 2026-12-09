---
name: software-engineering
description: Master engineering workflow that coordinates the specialized stack skills (Laravel/PHP, JavaScript, React/Next.js, Vue/Nuxt, Tailwind, MySQL, Redis, Docker, Linux/Nginx, GitHub Actions, testing, security, performance, API design, refactoring). Use at the start of any non-trivial coding task, such as building a feature, fixing a bug, refactoring, reviewing code, designing architecture, setting up or upgrading a project, or writing CI/CD and infrastructure. It enforces inspect → plan → test → implement → verify → report, SOLID/DRY/KISS, minimal dependencies and safe handling of existing configuration, and it routes to the right specialized skill.
---

# Software Engineering (Master Workflow)

This skill is the coordinator. It sets the **process** and the **rules**. The specialized skills hold the **stack-specific detail**. Load them as the routing table below says.

## Non-negotiable rules

1. **Inspect before you modify.** Read the code, configuration and conventions you are about to touch, plus their callers and tests. Never edit a file you have not read.
2. **Never overwrite existing configuration without inspection.** This covers `.env*`, `composer.json`, `package.json`, `vite.config.*`, `next.config.*`, `nuxt.config.*`, `tailwind.config.*`/CSS `@theme`, `phpunit.xml`, `eslint.config.*`, `Dockerfile`, `compose.yaml`, Nginx confs, workflows and the like. Read the file, change only what the task needs, keep unrelated settings, and explain the change. If replacing a file looks like the right move, ask first.
3. **Follow the project's conventions over your preferences.** Match its existing patterns, naming, folder layout, formatter, test framework and state library, even where you would choose differently. Raise a disagreement as a suggestion. Do not apply it silently.
4. **Follow the official documentation for the installed version.** Detect versions from lockfiles (`composer.lock`, `package-lock.json`/`pnpm-lock.yaml`/`yarn.lock`) before you apply version-specific APIs. When unsure whether an API exists in that version, check the docs (WebFetch or WebSearch if available). Do not guess.
5. **Add no dependency without justification.** Prefer the platform, the framework and libraries already installed. A new package needs a stated reason, a check that it is maintained and widely used, and the user's agreement when it is not trivial.
6. **Keep changes small and reversible.** Make one logical change at a time. Do not mix a refactor with a behaviour change. Do not reformat files you are not otherwise changing.
7. **Verify, then report honestly.** Run the tests, linters and build that exist. Report failures with their output. Never claim something works when you have not run it.
8. **Use JavaScript, not TypeScript**, unless the project already uses TypeScript. In JavaScript projects, use JSDoc for types where they add clarity.

## Routing table

| Task touches | Load skill |
|---|---|
| Laravel, PHP, Eloquent, Blade, Livewire, Inertia, queues, artisan | `laravel` |
| Plain JavaScript, Node.js, ESM, npm scripts, tooling, JSDoc | `javascript` |
| React, Next.js (App/Pages Router), Server Components, Server Actions | `react-nextjs` |
| Vue 3, Nuxt, Pinia, composables, Nitro server routes | `vue-nuxt` |
| Styling, Tailwind classes or config, design tokens, responsive/dark mode | `tailwind-css` |
| Schema, migrations, indexes, queries, transactions, EXPLAIN | `mysql` |
| Caching, sessions, queues backend, locks, rate limits, Redis config | `redis` |
| Dockerfile, compose, images, containers | `docker` |
| Servers, Nginx, PHP-FPM, systemd, TLS, deployment on Linux | `linux-nginx` |
| GitHub Actions, CI pipelines, CD, releases | `github-actions` |
| Writing or fixing tests, TDD, test strategy | `tdd-testing` |
| Auth, input handling, secrets, headers, vulnerabilities | `security-hardening` |
| Slowness, load, query/bundle/render cost, caching strategy | `performance-optimization` |
| HTTP API endpoints, contracts, errors, versioning, pagination | `api-design` |
| Restructuring code without changing behaviour, code smells, legacy code | `refactoring` |

Skills installed as plugins carry a namespace prefix, for example `dev-skill:laravel` or `laravel:laravel`. Load whichever matching name is available. If a skill in this table is not installed, apply its principles from general knowledge, and mention to the user that installing it would help.

Most tasks need two or three skills. For example, a new API endpoint needs `laravel`, `api-design` and `tdd-testing`, and a slow page needs `performance-optimization`, `mysql` and `laravel` or `react-nextjs`. Security and testing considerations apply to **every** change, even when you do not load those skills.

## Workflow

Scale the process to the task: a typo fix needs no plan, and a new payment flow needs all of it.

| Size | Examples | Required phases |
|---|---|---|
| Trivial | typo, copy change, one-line obvious fix | 1 (light), 4, 5 |
| Standard | bug fix, small feature, single-component change | 1, 2 (brief), 3, 4, 5, 6 |
| Significant | new module, schema change, auth/payment, infra/CI, upgrade | All phases, with the plan confirmed by the user before implementation |

### Phase 1: Discover (inspect the project)

Run what applies; it is cheap and prevents wrong assumptions:

```bash
# Orientation
ls -la; git status; git log --oneline -15
cat CLAUDE.md README.md 2>/dev/null | head -100

# Versions and tooling (read these; do not assume)
cat composer.json; grep -A3 '"name": "laravel/framework"' composer.lock | head -5
cat package.json; ls package-lock.json pnpm-lock.yaml yarn.lock bun.lock* 2>/dev/null
ls .nvmrc .node-version .php-version 2>/dev/null
ls eslint.config.* .eslintrc* .prettierrc* pint.json phpstan.neon* phpunit.xml tests/Pest.php 2>/dev/null
ls Dockerfile* compose.y*ml docker-compose.y*ml .github/workflows 2>/dev/null
```

Then, for the specific change:
- Find the code involved and **read its callers and its tests**: Grep for the class, function or route name.
- Identify the existing pattern for this kind of thing, such as how other controllers, components or stores are written, and copy it.
- Note the commands for test, lint and build (from `composer.json` scripts, `package.json` scripts and CI workflows).

### Phase 2: Plan

State briefly:
- **Goal and acceptance criteria**, written so you can test them.
- **Files to change and create**, in the layer where each change belongs.
- **Risks**: data migrations, breaking API changes, security-sensitive paths, performance hot spots.
- **Test plan**: which tests prove it works.
- **Open questions**: ask the user only about decisions that are genuinely theirs. Use sensible defaults for the rest and state them.

For significant work, get confirmation before Phase 4.

### Phase 3: Test first (TDD where appropriate)

Use TDD for business logic, bug fixes (write the failing reproduction first), API endpoints, validation rules, calculations and state transitions. You can skip test-first for exploratory spikes, pure styling or layout, configuration and generated scaffolding, but still verify those somehow. See `tdd-testing`.

Red → Green → Refactor: write the smallest failing test, make it pass simply, then clean up while it stays green.

### Phase 4: Implement

- Put code in the right layer (see Architecture below).
- Write the simplest code that satisfies the tests and the acceptance criteria.
- Handle errors at the boundaries: validate input, fail loudly on programmer errors, and fail gracefully on user and external errors.
- Consider security as you write: authorization on every action, validated input, encoded output, no secrets in code.
- Consider performance as you write: no N+1 queries, no unbounded queries, no unnecessary client JavaScript.

### Phase 5: Verify

Run what the project has, in this order, and fix what you broke:

```bash
# PHP / Laravel
vendor/bin/pint --test        # or the project's formatter
vendor/bin/phpstan analyse    # if configured
php artisan test              # or vendor/bin/pest / vendor/bin/phpunit

# JavaScript
npm run lint; npm test; npm run build   # use the detected package manager
```

For UI changes, run the app and check the change itself, including mobile width and keyboard use. For infrastructure, validate syntax with `nginx -t`, `docker compose config` and `actionlint` where available.

### Phase 6: Review and report

Self-review the diff (`git diff`) against the checklist below, then report:
- What changed and why (one short paragraph or bullet list)
- How it was verified, with the commands run and their results
- Anything not done, assumptions made, and follow-ups worth considering

## Architecture principles, applied pragmatically

Principles are tools to reduce the cost of change. They are not goals. Apply them when they make the code easier to understand and change.

**SOLID**
- *Single Responsibility*: a class, module or component has one reason to change. Split a class when it mixes concerns, such as HTTP plus business rules plus persistence. Do not split it just because it is long.
- *Open/Closed*: when the same `switch` or `if` chain over a type appears in several places, use polymorphism, a strategy map or enums with methods. One `match` does not need a strategy pattern.
- *Liskov*: subtypes must honour the parent's contract. Prefer composition when inheritance gets awkward.
- *Interface Segregation*: keep interfaces small and client-specific. Define an interface only when there are, or will clearly be, multiple implementations, or when a boundary needs a fake.
- *Dependency Inversion*: depend on abstractions at **boundaries** (payment gateways, external APIs, mailers) so they can be swapped and faked. Do not wrap the framework itself.

**DRY**: duplicated *knowledge*, such as business rules, validation and constants, must live in one place. Duplicated *code shapes* are fine until the third occurrence. The wrong abstraction costs more than some duplication.

**KISS and YAGNI**: build for today's requirements with clean seams for tomorrow. No speculative configuration options, plugin systems, generic repositories or layers "for later".

**Clean architecture for this stack**
- **Backend (Laravel)**: Route → Middleware → Controller (thin: HTTP in and out) → Form Request (validation and authorization) → Action/Service (business logic) → Model (persistence, relationships, scopes) → Resource (output shape). Side effects go in Events, Listeners and Jobs. External systems sit behind an interface bound in a service provider.
- **Frontend (React/Vue)**: Pages or routes compose features. Feature components hold UI state. Hooks or composables hold reusable stateful logic. A thin API or client module talks HTTP. Pure functions hold domain logic and are easy to test. Server state is cached (framework data fetching or a query library), not duplicated in global stores.
- Dependencies point inward: domain logic must not import HTTP, UI or framework request objects.

## Dependency policy

Before adding a package, check:
1. Can the platform or framework do it? Examples: `fetch`, `Intl`, `structuredClone`, `Array.prototype.toSorted`, Laravel's `Http`, `Str`, `Collection`, `Number` and `Context`.
2. Is something already installed that does it?
3. Is it actively maintained, widely used, appropriately licensed and free of open advisories?
4. Is its size or transitive dependency weight proportional to the value it adds?

If you do add one, use the project's package manager, commit the lockfile change, and tell the user why.

## Self-review checklist (definition of done)

- [ ] Meets the acceptance criteria. Edge cases are handled: empty, null, large, concurrent, unauthorized.
- [ ] Tests were added or updated and fail without the change. The full relevant suite passes.
- [ ] Lint, formatting and static analysis pass. The build succeeds.
- [ ] No secrets, debug output (`dd`, `dump`, `console.log`) or commented-out code is left in.
- [ ] Input is validated, authorization is enforced, output is encoded, queries are parameterized.
- [ ] No N+1 or unbounded queries. Heavy work is queued. Client bundles were not bloated.
- [ ] Existing configuration was preserved except for intended, explained changes.
- [ ] Names reveal intent. There is no dead code or speculative abstraction.
- [ ] Migrations are reversible and safe for production data volumes.
- [ ] Docs, `.env.example` and changelogs are updated where the project keeps them.

## When things go wrong

- **Tests fail before you change anything**: report it. Do not "fix" unrelated failures without asking.
- **Tool or command unavailable**: say so and suggest how to run it. Do not pretend it passed.
- **Requirements conflict with security or data integrity**: stop and explain the trade-off to the user.
- **Stuck after two failed approaches**: summarize what you tried and what you learned, then ask.
