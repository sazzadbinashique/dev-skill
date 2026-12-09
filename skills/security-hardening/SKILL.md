---
name: security-hardening
description: Application and infrastructure security for Laravel/PHP, JavaScript, React/Next.js, Vue/Nuxt, MySQL, Redis, Docker, Nginx and GitHub Actions, aligned with the OWASP Top 10 and ASVS. Use when implementing authentication or authorization, handling user input, file uploads, payments or PII, reviewing code for vulnerabilities (injection, XSS, CSRF, IDOR, SSRF, mass assignment, open redirects), managing secrets, configuring CORS, CSP or security headers, auditing dependencies and the supply chain, or hardening deployments.
---

# Security Hardening

Security is part of every change, not a final pass. Use this skill for security-sensitive work and for reviews. For a branch-level review, the built-in `/security-review` command complements it.

## Workflow for a security-sensitive change

1. **Threat-model lite (2 minutes)**: What assets are involved (money, PII, credentials, admin powers)? What are the entry points (routes, actions, jobs, webhooks, uploads)? Where are the trust boundaries (browser → server, server → third party, tenant → tenant)? Who are the attackers (anonymous, authenticated user, other tenant, insider)?
2. **Inspect existing controls**: auth guards and middleware, policies, validation patterns, CSP and headers, rate limiters, encryption. Reuse them and do not create parallel mechanisms.
3. **Implement with secure defaults**: deny by default, validate on the server, encode on output, use least privilege.
4. **Write tests for abuse cases**, not just happy paths: unauthenticated, another user's resource, malformed input, oversized input, replay.
5. **Review the diff** against the checklist below.

## Checklist by vulnerability class

### Broken access control (most common and most damaging)
- Check authorization **on the server for every request**, at the object level: "can *this* user act on *this* record?" Hiding a button is not access control.
- **IDOR**: scope queries to the owner or tenant (`$request->user()->orders()->findOrFail($id)`), or use policies. Test with a second user.
- Never take ownership, role or price fields from the request (mass assignment). Use `$fillable` allow-lists and `validated()` data.
- Next.js Server Actions and Nuxt server routes are public endpoints, so authenticate and authorize inside each one. Middleware or proxy is not sufficient on its own.
- Protect admin and debug tools (Horizon, Telescope, Pulse, phpMyAdmin) with gates and network restrictions, or do not deploy them.

### Injection
- **SQL**: use parameter binding only (Eloquent, the query builder, `?` placeholders). Whitelist dynamic identifiers (sort column, direction).
- **Command**: avoid shell. In PHP, use `Process::run([...array])` or `escapeshellarg`. In Node, use `execFile` or `spawn` with argument arrays.
- **Template and code**: no `eval`, no `unserialize()` of user input (use JSON), no user-controlled `include` paths.

### XSS
- Blade `{{ }}`, React JSX and Vue `{{ }}` escape by default. The danger zones are `{!! !!}`, `dangerouslySetInnerHTML`, `v-html` and `innerHTML`. Use them only with server-side sanitized HTML (HTMLPurifier, DOMPurify).
- Validate URL schemes for user-supplied links (`https:` or `mailto:` only) to block `javascript:` URLs.
- Add a **CSP** as defence in depth: nonce-based for apps with inline scripts (Laravel Vite `useCspNonce()`, Next.js proxy or middleware nonces). Start in `Content-Security-Policy-Report-Only` when adding one to an existing app.

### CSRF and CORS
- Laravel web routes are CSRF-protected by default, so never exclude routes casually. SPAs on cookie auth use the Sanctum CSRF cookie flow.
- Use `SameSite=Lax` (or `Strict`) cookies, and never use GET for state changes.
- For CORS, list explicit origins. Never use `*` together with credentials. Keep allowed methods and headers minimal (`config/cors.php`, `allowed_origins`).

### Authentication and sessions
- Use framework auth (Laravel Fortify, Breeze or the starter kits, Sanctum, or Auth.js for Next) rather than rolling your own. Hash passwords with bcrypt or argon2id through the framework.
- Rate-limit login, registration, password reset and OTP endpoints by account and by IP. Use generic error messages ("invalid credentials") to avoid account enumeration.
- Regenerate the session on login and privilege change (Laravel does this in its auth scaffolding), and invalidate other sessions on password change.
- Session cookies: `HttpOnly`, `Secure` and `SameSite`. Do not store auth tokens in `localStorage`.
- Support MFA for privileged accounts. Make reset tokens single-use and short-lived.

### SSRF and outbound requests
- When fetching user-supplied URLs (webhooks, previews, imports), allow only `https`, resolve DNS and block private, loopback and link-local ranges (`10/8`, `172.16/12`, `192.168/16`, `127/8`, `169.254/16`, `::1`, `fc00::/7`), turn off or re-validate redirects, and set timeouts and size limits.

### File uploads
- Validate type by content (`mimetypes:`, `mimes:`) and size (`max:`). Never trust the client filename or extension.
- Store outside the web root or on a private disk with generated names. Serve through an authorized controller or temporary signed URLs.
- Never execute uploads. Ensure Nginx does not pass the uploads directory to PHP. Strip EXIF metadata from images when privacy matters.

### Secrets and configuration
- Secrets live in env or secret managers, never in code, git, Docker images, client bundles or logs. Commit `.env.example` with placeholders only.
- **If a secret has leaked**, rotating it is the fix. Removing it from git history is not enough.
- Production: `APP_DEBUG=false`, `APP_ENV=production`, a strong unique `APP_KEY`, and no stack traces or `phpinfo()` exposed.
- Only `NEXT_PUBLIC_*`, `VITE_*` and `runtimeConfig.public` values reach browsers. Treat them as public.

### Cryptography and data protection
- Never roll your own crypto. Use the Laravel `Crypt` facade or `encrypted` casts, Node `crypto` with vetted algorithms, or the Web Crypto API.
- Use `random_bytes`, `Str::random` or `crypto.randomUUID()` for tokens, never `rand()` or `Math.random()`. Compare secrets in constant time (`hash_equals`, `crypto.timingSafeEqual`).
- Use TLS everywhere (with HSTS once stable). Encrypt sensitive columns. Minimize PII collected and retained.

### Webhooks and third-party callbacks
- Verify signatures (HMAC with the provider's secret, constant-time compare). Check timestamps to prevent replay. Make processing idempotent and keyed by event ID.

### Logging and monitoring
- Log security events: login failures, permission denials, password and MFA changes, admin actions.
- **Never log** passwords, tokens, full card numbers or secrets. Mask PII. Laravel `#[SensitiveParameter]` keeps arguments out of stack traces.
- Alert on anomalies such as spikes in 401, 403 or 429 responses and errors.

### Dependencies and supply chain
- Commit lockfiles. Use `npm ci` and `composer install` from the lockfile in CI.
- Run `composer audit` and `npm audit --omit=dev` in CI, and enable Dependabot or Renovate. **Patch critical framework advisories promptly**: React and Next.js RSC issues and Laravel or Livewire advisories have been exploited quickly.
- Vet new packages: maintainers, age, downloads, recent ownership changes, install scripts and typosquatting.
- CI: least-privilege `permissions:`, pinned actions, no untrusted interpolation in `run:` (see `github-actions`).

### Infrastructure (see `linux-nginx`, `docker`, `mysql`, `redis`)
- Keep MySQL and Redis off the public internet, use authentication on both, and give the app DB user least privilege.
- Run containers as non-root and scan images. Use SSH keys only, a firewall, and automatic security updates.
- Send security headers: HSTS, `X-Content-Type-Options`, `Referrer-Policy`, `frame-ancestors` or `X-Frame-Options`, and `Permissions-Policy`.

## Security test examples

```php
it('forbids accessing another tenant\'s invoice', function () {
    $invoice = Invoice::factory()->create();               // belongs to another user
    actingAs(User::factory()->create())
        ->getJson("/api/invoices/{$invoice->id}")
        ->assertForbidden();                               // or assertNotFound(): be consistent
});

it('ignores privileged fields in mass assignment', function () {
    $user = User::factory()->create(['is_admin' => false]);
    actingAs($user)->patchJson('/api/profile', ['name' => 'X', 'is_admin' => true])->assertOk();
    expect($user->fresh()->is_admin)->toBeFalse();
});

it('rate limits login attempts', function () {
    foreach (range(1, 5) as $_) {
        postJson('/login', ['email' => 'a@b.co', 'password' => 'wrong']);
    }
    postJson('/login', ['email' => 'a@b.co', 'password' => 'wrong'])->assertTooManyRequests();
});
```

## Audit commands

```bash
composer audit
npm audit --omit=dev
git log -p | grep -iE 'api[_-]?key|secret|password|BEGIN (RSA|OPENSSH) PRIVATE' | head   # quick leak sniff; prefer gitleaks if available
trivy image <image>        # or docker scout cves <image>
curl -sI https://example.com | grep -iE 'strict-transport|content-security|x-content-type|referrer|x-frame'
```

## Reporting findings

For each finding, give the **location** (file:line), **vulnerability class**, **concrete exploit scenario** (who can do what), **severity** (impact × likelihood) and the **fix**. Prioritize exploitable issues over theoretical ones, and do not pad the report with generic advice.
