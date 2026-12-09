---
name: performance-optimization
description: Measure-first performance engineering across Laravel/PHP, MySQL, Redis, React/Next.js, Vue/Nuxt, Nginx and PHP-FPM. Use when pages or APIs are slow, the database is overloaded, memory or CPU is high, bundles are large, Core Web Vitals (LCP, INP, CLS) are poor, queues back up, or when planning caching, load testing or capacity. Covers profiling tools, a systematic diagnose-fix-verify workflow, and prioritized checklists per layer.
---

# Performance Optimization

**Rule zero: measure, don't guess.** Optimize the bottleneck the data shows, one change at a time, and keep a change only if the numbers improve.

## Workflow

1. **Define the target**: which metric (p95 latency, TTFB, LCP, INP, queries per request, memory, throughput) and which goal, for example "p95 of `GET /api/orders` < 300 ms at 50 rps".
2. **Reproduce and baseline** with production-like data volumes. Ten rows hide every N+1 and missing index.
3. **Profile** to find where time goes (tools below). Usually one thing dominates.
4. **Hypothesize** a cause and the smallest fix.
5. **Change one thing**, then re-measure under the same conditions.
6. **Keep or revert.** Record the before and after numbers in the PR or commit message.
7. **Guard against regression** with query-count assertions, bundle budgets, load-test thresholds or monitoring alerts.

## Profiling tools

| Layer | Tools |
|---|---|
| Laravel (dev) | Laravel Debugbar or Telescope (queries, duplicates, timeline), `DB::listen`, `Model::preventLazyLoading()` |
| Laravel (prod) | Laravel Pulse (slow queries, routes, jobs), APM (Sentry, New Relic, Datadog), Nightwatch if used |
| PHP CPU and memory | Xdebug profiler or SPX (dev), Blackfire, `memory_get_peak_usage()` |
| MySQL | Slow query log, `EXPLAIN ANALYZE`, `sys` schema views, `performance_schema` |
| Redis | `SLOWLOG GET`, `INFO stats` (hit ratio), `redis-cli --latency`, `--bigkeys` |
| Frontend | Chrome DevTools Performance and Network panels, Lighthouse, the `web-vitals` library, React Profiler, Vue DevTools |
| Bundles | `next build` route sizes, `@next/bundle-analyzer`, `npx vite-bundle-visualizer`, `nuxi analyze` |
| Load | k6, `wrk`, `ab`. Load-test staging, never production without approval. |
| Server | `htop`, `vmstat 1`, `iostat`, PHP-FPM status page, `ss -s`, Nginx `$request_time` and `$upstream_response_time` in logs |

## Backend checklist (Laravel), in typical order of payoff

1. **N+1 queries**: eager load with `with()`, `load()`, `withCount()` and `withSum()`. Enable `Model::preventLazyLoading()` in dev and tests.
2. **Missing or wrong indexes**: run EXPLAIN on the slowest queries (see `mysql`).
3. **Over-fetching**: `select()` only the needed columns. Do not load relations to count them. Paginate everything, with `cursorPaginate()` for large or infinite lists.
4. **Work in the request that belongs in a queue**: emails, PDFs, image processing, third-party API calls, webhooks.
5. **Repeated expensive computation**: cache with `Cache::remember` or `Cache::flexible` and a clear invalidation path (see `redis`). Use `once()` for per-request memoization.
6. **Large data processing**: `chunkById()`, `lazyById()`, cursor streams and bulk `insert()` or `upsert()` instead of per-row `save()`.
7. **External calls**: set timeouts and retries (`Http::timeout(5)->retry(2, 200)`), and run independent calls concurrently with `Http::pool()` or `Concurrency::run()`.
8. **Framework bootstrap**: `php artisan optimize`, `composer install --optimize-autoloader --no-dev`, OPcache with `validate_timestamps=0`, and JIT only if CPU-bound and measured.
9. **Consider Octane** (Swoole, RoadRunner, FrankenPHP) only after the above, and only when bootstrap overhead is the measured bottleneck. It requires code to be stateless across requests.

Guard against regressions with a query-count assertion:

```php
it('lists orders without N+1 queries', function () {
    $user = User::factory()->has(Order::factory()->count(20)->hasItems(3))->create();
    DB::enableQueryLog();

    actingAs($user)->getJson('/api/orders')->assertOk();

    expect(count(DB::getQueryLog()))->toBeLessThanOrEqual(5);
});
```

## Database checklist

- Indexes match `WHERE`, `JOIN` and `ORDER BY`. Composite order is equality columns first, then range or sort.
- Avoid functions on indexed columns and leading-wildcard `LIKE`. Use keyset pagination instead of deep `OFFSET`.
- Keep transactions short with no external calls inside. Watch lock waits and deadlocks.
- Denormalize (counter caches, summary tables) only for measured hot reads, and keep the copies consistent.
- Size the buffer pool so the working set fits in memory. Keep the connection count in line with PHP-FPM workers.

## Frontend checklist (React/Next.js, Vue/Nuxt)

Targets (p75 of real users): **LCP < 2.5 s, INP < 200 ms, CLS < 0.1**.

- **LCP**: server-render the above-the-fold content, optimize the hero image (`next/image` or `<NuxtImg>` with correct `sizes`, priority or preload for the LCP image only, AVIF or WebP), and self-host fonts with `font-display: swap`. Cut TTFB by caching HTML (ISR, SWR or `routeRules`) or using a CDN.
- **INP**: ship less JavaScript (Server Components, push `'use client'` to the leaves, lazy islands). Break up long tasks, debounce input handlers, virtualize long lists, and move heavy computation to Web Workers. Avoid re-render storms (state colocation, stable props, React Compiler).
- **CLS**: set explicit width and height or `aspect-ratio` on media, reserve space for async content and ads, and do not insert content above existing content.
- **Bundle**: analyze it. Remove unused dependencies, replace heavy libraries (moment → `Intl` or date-fns, lodash → native), use `import()` for rarely used routes and widgets, and check that tree-shaking works (named ESM imports).
- **Network**: compress with gzip or brotli, cache hashed assets as `immutable` for a year, use HTTP/2, avoid request waterfalls (`Promise.all`, parallel route data), and prefetch likely navigations.
- **Data fetching**: deduplicate requests, cache server state (framework caching, TanStack Query or SWR), and trim payloads (`pick` in Nuxt, DTOs from the server).

## Infrastructure checklist

- PHP-FPM: `pm.max_children` sized from RAM divided by worker RSS. Check for `max children reached` warnings.
- Nginx: keepalive to upstreams, gzip, static file caching, `sendfile on`, and logging `$upstream_response_time` to separate app time from network time.
- Redis: separate the cache instance from the queue instance, set `maxmemory` and an eviction policy for the cache, and watch the hit ratio.
- Scale horizontally only after fixing per-request inefficiency. Ten servers running N+1 queries is still slow and ten times the cost.

## Load-testing example (k6)

```js
// load/orders.js — run: k6 run load/orders.js (against staging)
import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  stages: [{ duration: '1m', target: 50 }, { duration: '3m', target: 50 }, { duration: '30s', target: 0 }],
  thresholds: { http_req_duration: ['p(95)<300'], http_req_failed: ['rate<0.01'] },
};

export default function () {
  const res = http.get(`${__ENV.BASE_URL}/api/orders`, { headers: { Authorization: `Bearer ${__ENV.TOKEN}` } });
  check(res, { 'status 200': (r) => r.status === 200 });
  sleep(1);
}
```

## Anti-patterns

- Caching to hide an N+1 or a missing index. Fix the query first.
- Premature micro-optimization (string concatenation style, loop micro-tweaks) without a profile.
- Adding Octane, a CDN or bigger servers before measuring.
- `useMemo` and `useCallback` everywhere without the React Profiler showing a problem.
- Optimizing in development with tiny data and declaring victory.

## Reporting

Report the metric, the before and after numbers, the conditions (data size, concurrency, environment), what changed, and any trade-offs, such as cache staleness or added complexity.
