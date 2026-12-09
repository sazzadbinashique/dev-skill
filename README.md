# dev-skill: Claude Code engineering skill library

Reusable [Claude Code skills](https://code.claude.com/docs/en/skills) for a Laravel/PHP + JavaScript stack: React/Next.js, Vue/Nuxt, Tailwind, MySQL, Redis, Docker, Linux/Nginx and GitHub Actions.

A master `software-engineering` skill sets the workflow (inspect → plan → test → implement → verify → report) and routes to 15 specialized skills. Every skill enforces SOLID, DRY and KISS, uses the official docs for the installed version, inspects code before changing it, never overwrites configuration blindly, keeps dependencies minimal, and applies TDD where it fits.

This repo works three ways: as a **Claude Code plugin marketplace** (install from git), as a **personal skill install** and as a **project skill install**.

## Quick start

Requires [Claude Code](https://code.claude.com). Run in any terminal:

```bash
claude plugin marketplace add sazzadbinashique/dev-skill
claude plugin install dev-skill@dev-skill-marketplace
```

Inside a Claude Code session, the equivalents are:

```text
/plugin marketplace add sazzadbinashique/dev-skill
/plugin install dev-skill@dev-skill-marketplace
```

Restart Claude Code. The skills then trigger automatically, or you can call one explicitly, for example `/dev-skill:software-engineering build a password reset flow`.

## Skills

| Skill | Use it for |
|---|---|
| `software-engineering` | **Master workflow.** Any non-trivial task. Routes to the others. |
| `laravel` | Laravel/PHP: controllers, Form Requests, actions, Eloquent, queues, policies, Pest |
| `javascript` | Modern JS/Node, ESM, JSDoc types (JS over TS), tooling, async, fetch |
| `react-nextjs` | React 18/19, Next.js App/Pages Router, Server Actions, caching |
| `vue-nuxt` | Vue 3 `<script setup>`, composables, Pinia, Nuxt 3/4, Nitro server routes |
| `tailwind-css` | Tailwind v3/v4, design tokens, component variants, a11y, upgrades |
| `mysql` | Schema, indexes, EXPLAIN, transactions, locking, zero-downtime migrations |
| `redis` | Caching, stampedes, locks, rate limits, queues/Horizon, server config |
| `docker` | Multi-stage Dockerfiles, compose, security, templates for Laravel/Next/Nuxt |
| `linux-nginx` | Nginx vhosts, PHP-FPM, TLS, systemd, hardening, zero-downtime deploys |
| `github-actions` | CI/CD pipelines, caching, service containers, deploys, workflow security |
| `tdd-testing` | Red-green-refactor, bug reproduction, fakes, Vitest/RTL/Playwright |
| `security-hardening` | OWASP-aligned checklists, auth, IDOR, XSS, SSRF, secrets, supply chain |
| `performance-optimization` | Measure-first workflow, N+1, Web Vitals, bundles, load testing |
| `api-design` | REST conventions, status codes, errors, pagination, Sanctum, versioning |
| `refactoring` | Characterization tests, smell → refactoring catalog, legacy strategies |

## Repository layout

```
dev-skill/
├── .claude-plugin/
│   ├── plugin.json         # this repo is a plugin ("dev-skill")…
│   └── marketplace.json    # …and its own marketplace ("dev-skill-marketplace")
├── skills/<name>/SKILL.md  # one folder per skill; some include references/*.md
├── install.ps1             # copy installer (Windows)
└── install.sh              # copy installer (Linux/macOS/Git Bash/WSL)
```

## Installation: pick one method per machine

### Method A: plugin from GitHub (recommended)

One-time setup: push this repo to GitHub (see "Publishing" below). Then, on any machine:

```bash
claude plugin marketplace add sazzadbinashique/dev-skill
claude plugin install dev-skill@dev-skill-marketplace            # user scope: all your projects
```

Inside a Claude Code session, the equivalents are `/plugin marketplace add sazzadbinashique/dev-skill` and `/plugin install dev-skill@dev-skill-marketplace`.

#### Add the plugin to one project (shared with the team through git)

```bash
cd C:\laragon\www\my-project
claude plugin marketplace add sazzadbinashique/dev-skill --scope project
claude plugin install dev-skill@dev-skill-marketplace --scope project
git add .claude/settings.json && git commit -m "chore: enable dev-skill Claude plugin"
```

These commands write the following into the project's `.claude/settings.json`:

```json
{
  "extraKnownMarketplaces": {
    "dev-skill-marketplace": { "source": { "source": "github", "repo": "sazzadbinashique/dev-skill" } }
  },
  "enabledPlugins": { "dev-skill@dev-skill-marketplace": true }
}
```

Each teammate trusts the folder when Claude Code asks, then runs `claude plugin install dev-skill@dev-skill-marketplace --scope project` once per clone.

Plugin skills are namespaced, for example `/dev-skill:laravel` and `/dev-skill:software-engineering`.

#### Updating the plugin

Third-party marketplaces do not auto-update by default. After pushing changes:

```bash
claude plugin marketplace update dev-skill-marketplace
claude plugin update dev-skill@dev-skill-marketplace
```

Then run `/reload-plugins` or restart Claude Code. `plugin.json` has no `version` on purpose, so every pushed commit counts as a new release. Add `"version"` only if you want explicit releases, and then bump it on every release.

### Method B: personal copy (no GitHub needed; works offline)

```powershell
.\install.ps1 -DryRun     # preview
.\install.ps1             # install all into ~/.claude/skills
.\install.ps1 -Skill laravel,mysql
```

The skills become available as `/laravel`, `/software-engineering` and so on, in every project on this machine. Re-run the installer after you pull changes. It skips skills that are unchanged, and it backs up any skill that differs to `~/.claude/skill-backups/<timestamp>/` before replacing it. Skills that do not come from this repo are never touched.

### Method C: copy into one project's `.claude/skills/` (committed with that project)

```powershell
.\install.ps1 -Project C:\laragon\www\my-app -Skill software-engineering,laravel,mysql,tdd-testing,security-hardening
```

```bash
./install.sh --project ~/code/my-app software-engineering vue-nuxt tailwind-css
```

Commit `my-app/.claude/skills/`. Teammates then get the skills with no setup. The trade-off is that the copies do not update by themselves, so re-run the installer to refresh them.

### Do not combine methods on one machine

Personal skills and plugin skills **both** load (`/laravel` and `/dev-skill:laravel`), so Claude sees every skill twice. That wastes context and makes triggering less predictable. If you switch to the plugin, remove the personal copies:

```powershell
'software-engineering','laravel','javascript','react-nextjs','vue-nuxt','tailwind-css','mysql','redis','docker','linux-nginx','github-actions','tdd-testing','security-hardening','performance-optimization','api-design','refactoring' |
  ForEach-Object { Remove-Item -Recurse -Force "$env:USERPROFILE\.claude\skills\$_" -ErrorAction SilentlyContinue }
```

## Using the skills

Skills **trigger automatically** when your request matches a skill's description. You can also call one explicitly:

```text
/software-engineering add order cancellation with refund to the orders API
/laravel fix the N+1 on the dashboard
/tdd-testing reproduce issue #42 (totals off by one cent) with a failing test first
/security-hardening review app/Http/Controllers/UploadController.php
/performance-optimization the /products page takes 4s — find out why
```

With the plugin, prefix the names: `/dev-skill:laravel …`.

**Typical flow for a feature.** Claude inspects the project (versions, conventions, tests), proposes a plan for significant work, writes failing tests, implements in the right layers, runs tests, linters and the build, then reports what changed and how it was verified.

**Optional: make the master workflow the default.** Add this line to `~/.claude/CLAUDE.md` (all projects) or to a project's `CLAUDE.md`:

```markdown
For any non-trivial coding task, follow the software-engineering skill workflow and use the specialized stack skills it routes to.
```

## Developing the skills

1. Edit `skills/<name>/SKILL.md`. Keep the frontmatter `name` equal to the folder name and `description` under 1024 characters and rich in trigger words. Keep `SKILL.md` focused, and move long examples to `references/`.
2. Validate: `claude plugin validate .`
3. Test locally: `.\install.ps1` (Method B), or start Claude with `claude --plugin-dir .`.
4. Commit and push. Plugin users then run the update commands above.

To add a new skill, create `skills/<new-name>/SKILL.md` and add it to the routing table in `skills/software-engineering/SKILL.md`.

## Contributing

Issues and pull requests are welcome. Keep skills stack-accurate (cite the official docs for version-specific APIs), production-ready and free of unnecessary dependencies. Run `claude plugin validate .` before opening a PR.

## License

[MIT](LICENSE)
