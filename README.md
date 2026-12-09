# dev-skill: Claude Code engineering skill library

Reusable [Claude Code skills](https://code.claude.com/docs/en/skills) for a Laravel/PHP + JavaScript stack: React/Next.js, Vue/Nuxt, Tailwind, MySQL, Redis, Docker, Linux/Nginx and GitHub Actions.

A master `software-engineering` skill sets the workflow (inspect → plan → test → implement → verify → report) and routes to 15 specialized skills. Every skill enforces SOLID, DRY and KISS, uses the official docs for the installed version, inspects code before changing it, never overwrites configuration blindly, keeps dependencies minimal, and applies TDD where it fits.

Everything installs **straight from this git repo** through Claude Code's plugin system. No npm or Composer package and no install script are needed.

## Quick start

Requires [Claude Code](https://code.claude.com).

**1. Add the marketplace (once per machine):**

```bash
claude plugin marketplace add sazzadbinashique/dev-skill
```

**2. Install everything, or only the skills you need:**

```bash
# everything (16 skills)
claude plugin install dev-skill@dev-skill-marketplace

# or individual skills
claude plugin install laravel@dev-skill-marketplace
claude plugin install mysql@dev-skill-marketplace
claude plugin install software-engineering@dev-skill-marketplace
```

**3. Restart Claude Code**, or run `/reload-plugins`.

Inside a Claude Code session, the same commands are `/plugin marketplace add sazzadbinashique/dev-skill` and `/plugin install laravel@dev-skill-marketplace`. Running `/plugin` on its own opens a browsable menu.

## Available plugins

| Install name | What you get |
|---|---|
| `dev-skill` | **All 16 skills** below |
| `software-engineering` | Master workflow that routes to the other skills. Install it alongside any of them. |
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

**Install either `dev-skill` or individual skills, not both.** Otherwise each skill loads twice, which wastes context.

### Suggested sets

```bash
M=dev-skill-marketplace
# Laravel API / backend
for s in software-engineering laravel api-design mysql redis tdd-testing security-hardening; do claude plugin install $s@$M; done
# Next.js or Nuxt frontend
for s in software-engineering javascript react-nextjs tailwind-css tdd-testing; do claude plugin install $s@$M; done   # swap react-nextjs → vue-nuxt
# DevOps
for s in software-engineering docker linux-nginx github-actions security-hardening; do claude plugin install $s@$M; done
```

## Add skills to one project (shared with your team through git)

Use `--scope project` inside the project folder:

```bash
cd my-project
claude plugin marketplace add sazzadbinashique/dev-skill --scope project
claude plugin install laravel@dev-skill-marketplace --scope project
claude plugin install mysql@dev-skill-marketplace --scope project
git add .claude/settings.json
git commit -m "chore: add Claude Code skills"
```

This records the marketplace and plugins in `.claude/settings.json`:

```json
{
  "extraKnownMarketplaces": {
    "dev-skill-marketplace": { "source": { "source": "github", "repo": "sazzadbinashique/dev-skill" } }
  },
  "enabledPlugins": {
    "laravel@dev-skill-marketplace": true,
    "mysql@dev-skill-marketplace": true
  }
}
```

When teammates open the project, Claude Code asks them to trust the folder. They then run the same `claude plugin install … --scope project` lines once per clone.

Scopes:

| Scope | Applies to |
|---|---|
| `user` (default) | You, in all projects |
| `project` | Everyone on the project; committed in `.claude/settings.json` |
| `local` | Only you, only this project; stored in `.claude/settings.local.json`, which is not committed |

## Using the skills

Skills **trigger automatically** when your request matches what a skill is for. You can also call one directly. Plugin skills are prefixed with their plugin name:

```text
/dev-skill:software-engineering add order cancellation with refund      ← installed via dev-skill
/laravel:laravel fix the N+1 on the dashboard                          ← installed individually
/tdd-testing:tdd-testing reproduce issue #42 with a failing test first
```

Typing `/` and part of a name autocompletes it.

**Typical flow for a feature.** Claude inspects the project (versions, conventions, tests), proposes a plan for significant work, writes failing tests, implements in the right layers, runs tests, linters and the build, then reports what changed and how it was verified.

**Optional: make the master workflow the default.** Add this line to `~/.claude/CLAUDE.md` (all projects) or to a project's `CLAUDE.md`:

```markdown
For any non-trivial coding task, follow the software-engineering skill workflow and use the specialized stack skills it routes to.
```

## Updating

Plugins from third-party marketplaces do not auto-update by default. To get the latest version:

```bash
claude plugin marketplace update dev-skill-marketplace
claude plugin update laravel@dev-skill-marketplace      # repeat for each installed plugin
```

Then run `/reload-plugins` or restart Claude Code. Inside a session, `/plugin` → **Marketplaces** also lets you turn on auto-update for this marketplace.

To remove a plugin, run `claude plugin uninstall laravel@dev-skill-marketplace`, adding `--scope project` if it was installed that way.

## Without the plugin system (plain git copy)

To copy a skill's files directly, for example to customize it, use plain git:

```bash
git clone --depth 1 https://github.com/sazzadbinashique/dev-skill.git
# then copy one skill folder into your personal skills…
cp -r dev-skill/skills/laravel ~/.claude/skills/
# …or into a project (commit it with the project)
cp -r dev-skill/skills/laravel my-project/.claude/skills/
```

Copied skills are invoked without a prefix (`/laravel`) and do not update themselves.

## Repository layout

```
dev-skill/
├── .claude-plugin/
│   ├── marketplace.json    # the catalog: "dev-skill" (all) + one plugin per skill
│   └── plugin.json         # metadata for the all-in-one "dev-skill" plugin
└── skills/<name>/
    ├── SKILL.md            # frontmatter (name, description) + instructions
    └── references/*.md     # longer examples, loaded only when needed
```

## Contributing / adding a skill

1. Create `skills/<new-name>/SKILL.md`. Keep the frontmatter `name` equal to the folder name and `description` under 1024 characters and rich in trigger words. Keep `SKILL.md` focused, and move long examples to `references/`.
2. Add a plugin entry for it in `.claude-plugin/marketplace.json` (copy an existing single-skill entry), and add it to the routing table in `skills/software-engineering/SKILL.md`.
3. Validate with `claude plugin validate .`, and try it with `claude --plugin-dir .`.
4. Open a pull request.

Skills must stay stack-accurate (cite the official docs for version-specific APIs), production-ready and free of unnecessary dependencies.

## License

[MIT](LICENSE)
