---
name: javascript
description: Modern JavaScript (ES2022+, ESM) and Node.js engineering with a JavaScript-over-TypeScript preference. Use when writing or changing plain JS modules, Node scripts or services, npm tooling, ESLint/Prettier/Vitest setup, async code, fetch and HTTP clients, utilities, or when adding JSDoc types and editor type-checking without converting to TypeScript. Covers project inspection, package-manager detection, module design, error handling, async patterns, supply-chain security, performance and testing.
---

# JavaScript & Node.js

**Language policy:** write JavaScript. Use JSDoc annotations for public functions and complex shapes, which gives editor IntelliSense and optional `checkJs` type-checking with no build step. If the project is already TypeScript, follow it. Never convert a project between JS and TS unasked.

## Step 0: Inspect

```bash
cat package.json                  # "type": "module"? engines? scripts? existing deps
ls package-lock.json pnpm-lock.yaml yarn.lock bun.lock* 2>/dev/null   # use THAT package manager
cat .nvmrc .node-version 2>/dev/null; node -v
ls eslint.config.* .eslintrc* .prettierrc* prettier.config.* jsconfig.json vitest.config.* jest.config.* 2>/dev/null
```

- Package manager: `package-lock.json` → npm, `pnpm-lock.yaml` → pnpm, `yarn.lock` → yarn, `bun.lock` → bun. Never mix them or create a second lockfile.
- Module system: `"type": "module"` or `.mjs` means ESM. Otherwise the project is CommonJS, and you should not switch it unasked.
- Linting: ESLint 9+ uses flat config (`eslint.config.js`). A legacy `.eslintrc` means do not migrate unless asked.
- Tests: use whatever exists (Vitest, Jest or `node:test`). For new Vite-based projects, Vitest is the default choice.

## Code conventions

- `const` by default, `let` when reassigned, never `var`. Use strict equality.
- Small modules with **named exports** (easier to refactor and tree-shake) and a default export only where a framework requires it, such as pages and components.
- Pure functions for domain logic. Keep I/O (network, storage, DOM) at the edges.
- Return early and avoid deep nesting. Prefer descriptive names to comments, and use comments for *why*.
- Prefer immutability: spread, `toSorted()`, `toReversed()`, `with()`, `structuredClone()`.
- Prefer native APIs to libraries: `fetch`, `AbortController`, `URL`/`URLSearchParams`, `Intl.*` (dates, numbers, plurals), `crypto.randomUUID()`, `Object.groupBy`, `Array.prototype.at`, `Promise.allSettled` and `AbortSignal.timeout`.
- Use `??` and `?.` deliberately. Do not mask bugs with blanket optional chaining.

### JSDoc types (no TypeScript build)

```js
// jsconfig.json, optional editor checking: { "compilerOptions": { "checkJs": true, "module": "ESNext", "target": "ES2022", "moduleResolution": "Bundler" } }

/**
 * @typedef {Object} Money
 * @property {number} amount   Minor units (cents)
 * @property {string} currency ISO 4217 code
 */

/**
 * Format money for display.
 * @param {Money} money
 * @param {string} [locale='en-US']
 * @returns {string}
 */
export function formatMoney({ amount, currency }, locale = 'en-US') {
  return new Intl.NumberFormat(locale, { style: 'currency', currency }).format(amount / 100);
}
```

## Error handling

```js
export class HttpError extends Error {
  /** @param {Response} response @param {unknown} body */
  constructor(response, body) {
    super(`HTTP ${response.status} ${response.statusText}`);
    this.name = 'HttpError';
    this.status = response.status;
    this.body = body;
  }
}
```

- Throw `Error` subclasses, never strings. Wrap with context using `new Error('Failed to load user', { cause: err })`.
- Catch only where you can handle, translate or report the error. Never swallow it silently.
- Every promise is awaited, returned or explicitly handled. A floating promise is a bug (enable the `no-floating-promises` equivalent or review for it).
- Node services: handle `unhandledRejection` and `uncaughtException` by logging and exiting. Let the process manager restart the service.

## Production example: a resilient HTTP client

```js
// src/lib/http.js
const DEFAULT_TIMEOUT_MS = 10_000;
const RETRYABLE_STATUS = new Set([408, 429, 500, 502, 503, 504]);
const IDEMPOTENT = new Set(['GET', 'HEAD', 'OPTIONS', 'PUT', 'DELETE']);

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/**
 * fetch wrapper: JSON in and out, timeout, retries for idempotent requests, typed errors.
 * @param {string | URL} url
 * @param {RequestInit & { json?: unknown, timeoutMs?: number, retries?: number }} [options]
 * @returns {Promise<any>}
 */
export async function request(url, options = {}) {
  const { json, timeoutMs = DEFAULT_TIMEOUT_MS, retries = 2, headers, signal, ...init } = options;
  const method = (init.method ?? 'GET').toUpperCase();
  const maxAttempts = IDEMPOTENT.has(method) ? retries + 1 : 1;

  for (let attempt = 1; ; attempt++) {
    const timeoutSignal = AbortSignal.timeout(timeoutMs);
    try {
      const response = await fetch(url, {
        ...init,
        method,
        headers: {
          Accept: 'application/json',
          ...(json !== undefined && { 'Content-Type': 'application/json' }),
          ...headers,
        },
        body: json !== undefined ? JSON.stringify(json) : init.body,
        signal: signal ? AbortSignal.any([signal, timeoutSignal]) : timeoutSignal,
      });

      if (response.ok) {
        return response.status === 204 ? null : await response.json();
      }

      const body = await response.json().catch(() => null);
      if (attempt < maxAttempts && RETRYABLE_STATUS.has(response.status)) {
        await sleep(backoffMs(attempt, response.headers.get('Retry-After')));
        continue;
      }
      throw new HttpError(response, body);
    } catch (error) {
      const isNetworkError = error instanceof TypeError || error?.name === 'TimeoutError';
      if (attempt < maxAttempts && isNetworkError && !signal?.aborted) {
        await sleep(backoffMs(attempt));
        continue;
      }
      throw error;
    }
  }
}

/** Exponential backoff with full jitter; honours Retry-After seconds. */
function backoffMs(attempt, retryAfter) {
  const seconds = Number(retryAfter);
  if (Number.isFinite(seconds) && seconds > 0) return seconds * 1000;
  return Math.random() * Math.min(8_000, 250 * 2 ** attempt);
}
```

Test it with Vitest by stubbing `fetch`:

```js
// src/lib/http.test.js
import { afterEach, describe, expect, it, vi } from 'vitest';
import { request, HttpError } from './http.js';

const jsonResponse = (status, body) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

describe('request', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('retries idempotent requests on 503 then succeeds', async () => {
    const fetchMock = vi.fn()
      .mockResolvedValueOnce(jsonResponse(503, {}))
      .mockResolvedValueOnce(jsonResponse(200, { ok: true }));
    vi.stubGlobal('fetch', fetchMock);

    await expect(request('https://api.test/x', { retries: 1 })).resolves.toEqual({ ok: true });
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it('never retries POST and throws HttpError with body', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue(jsonResponse(503, { message: 'down' })));

    const error = await request('https://api.test/x', { method: 'POST', json: {} }).catch((e) => e);
    expect(error).toBeInstanceOf(HttpError);
    expect(error.status).toBe(503);
    expect(fetch).toHaveBeenCalledTimes(1);
  });
});
```

## Async patterns

```js
// Independent work runs in parallel, not sequential awaits
const [user, orders] = await Promise.all([getUser(id), getOrders(id)]);

// Many tasks with a concurrency limit (no dependency needed)
export async function mapLimit(items, limit, fn) {
  const results = new Array(items.length);
  let next = 0;
  const worker = async () => {
    while (next < items.length) {
      const i = next++;
      results[i] = await fn(items[i], i);
    }
  };
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker));
  return results;
}

// Cancel stale requests (search-as-you-type)
let controller;
export async function search(term) {
  controller?.abort();
  controller = new AbortController();
  return request(`/api/search?${new URLSearchParams({ q: term })}`, { signal: controller.signal });
}
```

## Tooling setup (only when missing, and after asking for anything substantial)

```js
// eslint.config.js (ESLint 9 flat config, minimal)
import js from '@eslint/js';
import globals from 'globals';

export default [
  { ignores: ['dist/', 'build/', 'coverage/', '.next/', '.nuxt/', '.output/', 'public/build/'] },
  js.configs.recommended,
  { languageOptions: { ecmaVersion: 'latest', sourceType: 'module', globals: { ...globals.browser, ...globals.node } } },
];
```

Framework projects should use the framework's ESLint preset (`eslint-config-next`, `@nuxt/eslint`) instead of hand-rolling one.

## Security

- No `eval`, `new Function` or string `setTimeout`. Do not use `innerHTML` with untrusted data; use `textContent`, and sanitize with DOMPurify if HTML is truly required.
- Prototype pollution: never deep-merge untrusted objects into plain objects. Use `Map` or `Object.create(null)` for user-keyed dictionaries, and reject `__proto__`, `constructor` and `prototype` keys.
- Avoid regexes with nested quantifiers on user input (ReDoS). Bound the input length.
- Secrets never belong in client bundles. Only explicitly public variables (`NEXT_PUBLIC_*`, `VITE_*`, `NUXT_PUBLIC_*`) may reach the browser.
- Node: validate and normalize file paths (`path.resolve` plus a prefix check) against traversal. Use `execFile` or `spawn` with argument arrays, never `exec` with interpolated strings.
- **Supply chain**: commit the lockfile and install with `npm ci` in CI. Vet new packages for maintainers, downloads, recent ownership changes and install scripts. Run `npm audit --omit=dev`. Consider `--ignore-scripts` in CI where builds allow it. Compromised npm packages have spread through install scripts.

## Performance

- Avoid `await` in loops for independent work. Use `Promise.all` or `mapLimit`.
- Debounce input handlers and throttle scroll and resize handlers. Use `requestAnimationFrame` for visual updates.
- Lazy-load heavy modules with dynamic `import()`. Move CPU-heavy work to Web Workers or `worker_threads`.
- Batch DOM reads and writes to avoid layout thrashing. Use `IntersectionObserver` instead of scroll listeners.
- Node: stream large files (`stream/promises` `pipeline`) instead of buffering them. Reuse HTTP connections (undici keep-alive is the default for `fetch`).

## Verification

```bash
npm run lint && npm test && npm run build     # substitute pnpm/yarn/bun per lockfile
npx vitest run path/to/file.test.js           # focused run
npm audit --omit=dev
```
