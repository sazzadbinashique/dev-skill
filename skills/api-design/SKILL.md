---
name: api-design
description: Design and implementation of HTTP/REST APIs, mainly Laravel backends consumed by React, Next.js, Vue, Nuxt or third parties. Use when adding or changing endpoints, choosing URLs, methods and status codes, shaping JSON responses and error formats, validation errors, pagination, filtering and sorting, authentication (Sanctum SPA cookies or tokens), CORS, rate limiting, idempotency, versioning and backward compatibility, OpenAPI documentation, or writing a frontend API client.
---

# API Design

## Step 0: Inspect existing API conventions

```bash
php artisan route:list --path=api --except-vendor
ls app/Http/Resources/ 2>/dev/null; grep -rn "withExceptions" bootstrap/app.php
grep -E '"(laravel/sanctum|dedoc/scramble|darkaonline/l5-swagger|spatie/laravel-query-builder|spatie/laravel-data)"' composer.json
```

Read two or three existing endpoints end-to-end (route, request, controller, resource, test). **Consistency with the existing API beats any rule below.** Mixed conventions inside one API are the worst outcome.

## Resource and URL design

```
GET    /api/orders               list (paginated, filterable)
POST   /api/orders               create              → 201 + Location header + body
GET    /api/orders/{order}       read                → 200
PATCH  /api/orders/{order}       partial update      → 200 (or 204)
PUT    /api/orders/{order}       full replace (rarely needed)
DELETE /api/orders/{order}       delete              → 204
GET    /api/orders/{order}/items nested (only for true ownership; max 1 level deep)
POST   /api/orders/{order}/cancel  state transition that isn't CRUD → 200 with the updated resource
```

- Use plural nouns, kebab-case paths and snake_case JSON keys, or the existing convention. Laravel resources default to the model's attribute names.
- Use HTTP methods by their semantics. GET is safe (no side effects). PUT and DELETE are idempotent.
- Use IDs that do not leak business information. Use ULIDs or UUIDs when sequential IDs enable enumeration that matters.

## Status codes

| Code | Use |
|---|---|
| 200 | Success with body |
| 201 | Created (include `Location`) |
| 202 | Accepted for async processing (return a status URL) |
| 204 | Success, no body |
| 400 | Malformed request (bad JSON, wrong types the validator can't express) |
| 401 | Not authenticated |
| 403 | Authenticated but not allowed (or 404 to hide existence: pick one policy and apply it consistently) |
| 404 | Not found |
| 409 | Conflict (version mismatch, duplicate, invalid state transition) |
| 422 | Validation failed (Laravel's default) |
| 429 | Rate limited (`Retry-After` header) |
| 500 | Server error, with no internal details in production |

## Response shape

Successful responses go through **API Resources**, never raw models. Raw models leak hidden columns and couple the API to the schema.

```json
{ "data": { "id": 42, "status": "pending", "total": 3000, "created_at": "2026-12-09T10:00:00Z" } }
```

Collections with cursor pagination (Laravel `cursorPaginate` + `Resource::collection`):

```json
{ "data": [ ... ], "links": { "next": "...?cursor=eyJ...", "prev": null }, "meta": { "per_page": 20, "next_cursor": "eyJ..." } }
```

- Express money as integer minor units plus a currency, or as a decimal string. **Never use floats.**
- Send dates as ISO 8601 in UTC (`toIso8601String()`). Let clients format them for display.
- Use explicit `null`s rather than omitting keys inconsistently. Use `whenLoaded()` for optional relations.
- Booleans should be real booleans and enums their string values.

## Errors (one consistent format)

Laravel's default validation format is a good standard, and frontends already handle it:

```json
{ "message": "The items field is required.", "errors": { "items": ["The items field is required."] } }
```

For non-validation errors, keep the same top-level `message`, and add a machine-readable `code` when clients need to branch:

```php
// bootstrap/app.php (Laravel 11+)
->withExceptions(function (Exceptions $exceptions) {
    $exceptions->render(function (OrderNotCancellable $e, Request $request) {
        if ($request->expectsJson()) {
            return response()->json([
                'message' => 'This order can no longer be cancelled.',
                'code' => 'order_not_cancellable',
            ], 409);
        }
    });
})
```

Never return stack traces, SQL or internal class names to clients. `APP_DEBUG=false` handles this in production. If the API is public or multi-client, RFC 9457 Problem Details (`application/problem+json`) is a solid standard. Adopt it API-wide or not at all.

## Filtering, sorting and pagination

```php
// Whitelist everything client-controlled
$validated = $request->validate([
    'status' => ['nullable', Rule::enum(OrderStatus::class)],
    'sort' => ['nullable', Rule::in(['created_at', '-created_at', 'total', '-total'])],
    'per_page' => ['nullable', 'integer', 'min:1', 'max:100'],
]);

$sort = $validated['sort'] ?? '-created_at';

$orders = $request->user()->orders()
    ->when($validated['status'] ?? null, fn ($q, $status) => $q->where('status', $status))
    ->orderBy(ltrim($sort, '-'), str_starts_with($sort, '-') ? 'desc' : 'asc')
    ->orderBy('id', 'desc')                                  // deterministic tiebreaker
    ->cursorPaginate($validated['per_page'] ?? 20);
```

Always cap `per_page`. Never pass a raw `sort` or `filter` value into `orderBy` or `where`. If `spatie/laravel-query-builder` is already installed, use it, since it does this whitelisting for you.

## Authentication and CORS

- **First-party SPA** (React or Vue on the same top-level domain): Sanctum **cookie** auth. Configure `SANCTUM_STATEFUL_DOMAINS` and `SESSION_DOMAIN`, use the `/sanctum/csrf-cookie` flow, and set `supports_credentials: true` in `config/cors.php` with explicit origins.
- **Mobile, third-party or server-to-server**: Sanctum **personal access tokens** with abilities (`$user->createToken('ci', ['orders:read'])`), checked with `tokenCan` or the `abilities` middleware.
- Next.js or Nuxt server-side calling Laravel: use a server-held token or forward the user's session cookie from the server. Never expose server tokens to the browser.
- Rate-limit with named limiters per user or token and per IP. Return 429 with `Retry-After` (Laravel's `throttle` does this).

## Idempotency and concurrency

- For POSTs that charge money or create external side effects, accept an `Idempotency-Key` header. Store the key with the response for about 24 hours (unique DB constraint or Redis `SET NX`) and replay the stored response on retry.
- For lost-update protection on edits, use an `updated_at` or `version` precondition (`If-Match` with an ETag, or a `version` field) and return 409 or 412 on mismatch.

## Versioning and evolution

- **Additive changes are non-breaking**: new endpoints, new optional fields, new optional parameters. Prefer them.
- **Breaking changes** (removing or renaming fields, changing types or semantics, new required input) need a new version (`/api/v2/...`) or a deprecation period with the `Deprecation` and `Sunset` headers and communication to consumers.
- Do not version a first-party API that ships in lockstep with its single frontend. Add `/v1` when there are external consumers.

## Documentation

Generate OpenAPI from code if a tool is installed. **Scramble** infers it from FormRequests and Resources with minimal annotations. Otherwise, keep a hand-written `openapi.yaml` next to the routes and update it in the same PR. Docs that drift are worse than none.

## Frontend client pattern (JavaScript)

```js
// lib/api.js: one place for base URL, credentials, error mapping
export class ApiError extends Error {
  constructor(status, body) {
    super(body?.message ?? `Request failed (${status})`);
    this.status = status;
    this.code = body?.code;
    this.fieldErrors = body?.errors ?? {};   // Laravel 422 shape: { field: [messages] }
  }
}

export async function api(path, { method = 'GET', body, signal } = {}) {
  const res = await fetch(`${import.meta.env.VITE_API_URL}${path}`, {
    method,
    signal,
    credentials: 'include',                   // Sanctum cookie auth
    headers: {
      Accept: 'application/json',
      ...(body && { 'Content-Type': 'application/json' }),
      'X-XSRF-TOKEN': readCookie('XSRF-TOKEN'),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (res.status === 204) return null;
  const data = await res.json().catch(() => null);
  if (!res.ok) throw new ApiError(res.status, data);
  return data;
}

function readCookie(name) {
  const match = document.cookie.match(new RegExp(`(?:^|; )${name}=([^;]*)`));
  return match ? decodeURIComponent(match[1]) : '';
}
```

Map `error.fieldErrors` onto form fields, show `error.message` for everything else, and redirect to login on 401.

## Testing an endpoint (minimum set)

Cover the happy path (status plus JSON structure or values), validation (422 with the correct error keys), unauthenticated (401), forbidden or another user's resource (403 or 404), not found (404), and pagination or filter behaviour. Use `assertJsonStructure` or `assertJsonPath` against the documented contract. A failing contract test is a breaking change caught early.
