---
name: redis
description: Redis (or Valkey) for caching, sessions, queues, rate limiting, distributed locks, counters, pub/sub and streams in Laravel and Node.js apps. Use when adding or fixing caching and invalidation, choosing key naming or TTLs, preventing cache stampedes, configuring Laravel cache, session or queue drivers or Horizon, implementing locks or rate limits, or configuring, securing and tuning a Redis server (memory, eviction, persistence).
---

# Redis

## Step 0: Inspect

```bash
# Laravel
grep -E '^(CACHE_STORE|CACHE_DRIVER|SESSION_DRIVER|QUEUE_CONNECTION|REDIS_)' .env.example
grep -E '"(predis/predis|laravel/horizon)"' composer.json; php -m | grep -i redis   # phpredis extension?
sed -n '/redis/,/^    \]/p' config/database.php

# Node
grep -E '"(redis|ioredis|bullmq)"' package.json

# Server (if you have access)
redis-cli INFO server | grep redis_version
redis-cli CONFIG GET maxmemory*
redis-cli INFO memory | grep -E 'used_memory_human|maxmemory_human'
```

Use the client the project already has: **phpredis** (C extension, faster) or **predis** in PHP, `redis` (node-redis) or `ioredis` in Node.

## Decide whether Redis is the right tool

Redis is the right tool for ephemeral, fast-changing data: cache, sessions, queues, locks, rate limits, counters, leaderboards and short-lived tokens. It is **not** your source of truth. Anything you cannot afford to lose belongs in MySQL. Treat cache misses and a Redis outage as conditions to survive, not fatal errors, where feasible.

## Key design

- Use namespaced, predictable keys: `{app}:{entity}:{id}:{facet}`, for example `shop:product:42:summary`. Laravel adds its prefix automatically through `REDIS_PREFIX` and the cache prefix.
- **Every cache key has a TTL.** Keys without one accumulate forever.
- Keep values small. Avoid big keys (hashes or lists with millions of members, or values over about 1 MB), because they block the single-threaded server on read, delete and expiry.
- Version keys when the cached shape changes (`product:v2:42`) instead of flushing everything.
- **Never** use `KEYS *` in production, because it blocks the server. Use `SCAN` with `MATCH` and `COUNT`. Delete large keys with `UNLINK`, which works asynchronously.

## Caching patterns (Laravel)

```php
// Cache-aside with explicit TTL
$summary = Cache::remember("product:{$id}:summary", now()->addMinutes(10), fn () =>
    Product::with('category:id,name')->findOrFail($id)->only(['id', 'name', 'price', 'category'])
);

// Stale-while-revalidate (Laravel 11.23+): fresh for 5 min, served stale up to 15 min while refreshing in the background
$stats = Cache::flexible('dashboard:stats', [300, 900], fn () => $statsService->compute());

// Invalidate on write: keep invalidation next to the mutation
DB::afterCommit(fn () => Cache::forget("product:{$product->id}:summary"));

// Stampede protection for expensive recomputation
$report = Cache::get($key) ?? Cache::lock("lock:{$key}", 30)->block(10, fn () =>
    Cache::remember($key, now()->addHour(), fn () => $reports->build())
);
```

- Cache **computed results or DTOs** (arrays or scalars), not live Eloquent models with loaded relations. Models are bulky and drift from the database.
- Tags (`Cache::tags(['products'])->...`) work with the Redis store and help group invalidation, but they cost extra memory and round trips. Use them deliberately.
- Choose the TTL by how stale data may be, not by how slow the query is. Add small jitter to TTLs on hot keys to avoid synchronized expiry.
- Cache invalidation goes where data changes: the action or service, model events or listeners. Write a test that the cache is busted.

## Locks, rate limits and counters

```php
// Distributed lock: one worker processes a resource at a time
$lock = Cache::lock("invoice:{$invoice->id}:generate", 120);
if ($lock->get()) {
    try { $generator->generate($invoice); }
    finally { $lock->release(); }
}

// Named rate limiter (AppServiceProvider::boot), used as middleware 'throttle:login'
RateLimiter::for('login', fn (Request $request) => [
    Limit::perMinute(5)->by(Str::lower($request->input('email')).'|'.$request->ip()),
    Limit::perMinute(20)->by($request->ip()),
]);

// Atomic counter with expiry (pipeline = one round trip)
Redis::pipeline(function ($pipe) use ($key) {
    $pipe->incr($key);
    $pipe->expire($key, 3600);
});
```

Locks need a TTL longer than the work, plus owner-checked release, which Laravel handles. For correctness-critical mutual exclusion, such as money, combine them with database constraints or row locks. Redis locks alone are best-effort.

## Queues and Horizon

- `QUEUE_CONNECTION=redis`. In `config/queue.php`, `retry_after` must be **greater** than the longest job `timeout`, otherwise jobs run twice.
- In production use **Horizon** (if installed) for supervision, balancing, metrics and failed-job insight. Protect the Horizon dashboard with the `viewHorizon` gate.
- Separate queues by priority (`high`, `default`, `low`) and give slow work its own queue so it cannot starve fast jobs.
- Node: use **BullMQ** if a queue is needed and nothing exists yet. It handles retries, backoff and concurrency.

## Node.js example

```js
// lib/cache.js (node-redis v4+)
import { createClient } from 'redis';

export const redis = createClient({ url: process.env.REDIS_URL });
redis.on('error', (err) => console.error('Redis error', err));
await redis.connect();

/** Cache-aside helper; caching failures degrade to a direct load. */
export async function remember(key, ttlSeconds, loader) {
  try {
    const hit = await redis.get(key);
    if (hit !== null) return JSON.parse(hit);
  } catch (err) {
    console.warn('cache read failed', { key, err: err.message });
  }
  const value = await loader();
  redis.set(key, JSON.stringify(value), { EX: ttlSeconds }).catch(() => {});
  return value;
}
```

## Server configuration (inspect before changing)

```conf
maxmemory 2gb
maxmemory-policy allkeys-lru     # cache-only instance
# maxmemory-policy noeviction    # queue or session instance: never silently drop jobs
appendonly yes                   # AOF for queues and sessions; cache-only may disable persistence
appendfsync everysec
```

- **Separate cache from queues and sessions** with different instances, or at least different logical databases with appropriate policies. An LRU policy that evicts queued jobs causes silent data loss.
- Watch `used_memory`, `evicted_keys`, `keyspace_hits` against `keyspace_misses` (hit ratio), `connected_clients` and `SLOWLOG GET 10`.

## Security

- Never expose Redis publicly. `bind` it to private interfaces, keep `protected-mode yes`, and firewall it.
- Require authentication with **ACL users** (Redis 6+) granting least privilege, or at minimum `requirepass` with a long random secret. Use TLS across untrusted networks.
- Disable or rename dangerous commands for app users (`FLUSHALL`, `FLUSHDB`, `CONFIG`, `KEYS`, `DEBUG`) through ACL rules.
- Do not store secrets or PII in plain values without need. Sessions and cache may hold sensitive data, so protect them like the database.
- Licensing: Redis 7.4+ changed its license (Redis 8 added AGPL as an option), and **Valkey** is a BSD-licensed, protocol-compatible fork. Both work with the clients above. Follow the team's choice.

## Testing

- Laravel: use the `array` cache driver in tests (the default in `phpunit.xml`) for speed. Add a few integration tests against real Redis in CI for lock, rate-limit and Lua-dependent behaviour.
- Test cache invalidation by reading, mutating, then reading again and expecting fresh data.
- Use `Queue::fake()` for dispatch assertions. Test job `handle()` logic directly.
