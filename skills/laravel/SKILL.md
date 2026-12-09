---
name: laravel
description: Production Laravel and modern PHP (8.2+) engineering. Use when building or changing anything in a Laravel app, including routes, controllers, Form Requests, Eloquent models and relationships, migrations, policies, API resources, events, jobs and queues, notifications, Artisan commands, Blade, Livewire or Inertia, service providers and config, and Pest or PHPUnit tests. Covers version detection, thin-controller and action architecture, validation, authorization, transactions, N+1 prevention, caching, queues, security and verification commands.
---

# Laravel & PHP

Follow the official docs for the **installed** version (https://laravel.com/docs/{version}). For full end-to-end code (route, request, action, resource, policy, event, job and tests), see [references/feature-walkthrough.md](references/feature-walkthrough.md).

## Step 0: Inspect the project first

```bash
grep -A2 '"name": "laravel/framework"' composer.lock | grep version   # Laravel version
php -v; grep '"php"' composer.json                                   # PHP constraint
ls bootstrap/app.php app/Http/Kernel.php 2>/dev/null   # 11+ uses bootstrap/app.php; Kernel.php = legacy layout
ls tests/Pest.php pint.json phpstan.neon* 2>/dev/null  # Pest vs PHPUnit, style and static analysis
ls routes/ app/                                        # api.php present? Actions/, Services/, Repositories/?
grep -E '"(livewire/livewire|inertiajs/inertia-laravel|laravel/(sanctum|horizon|octane|pulse|telescope|reverb|cashier|scout))"' composer.json
php artisan about                                      # env, drivers, cache status
```

Then copy existing conventions. If the app uses `app/Services`, do not introduce `app/Actions` alongside it. If it uses repositories, follow them. If it does not, do not add them.

**Version-aware facts**
- Laravel 11+: slim skeleton. Middleware, exceptions and routing are configured in `bootstrap/app.php`. There is no `Http/Kernel.php`, and `routes/api.php` only exists after `php artisan install:api`. The base `Controller` has no `AuthorizesRequests` trait, so use `Gate::authorize()` or add the trait.
- Model casts are defined in a `casts(): array` method (11+). The `$casts` property still works.
- `Cache::flexible()` (stale-while-revalidate) exists from 11.23. Check before using it.
- Older apps (≤10) keep `app/Http/Kernel.php` and `app/Console/Kernel.php`. Follow that layout and do not "modernize" it unasked.

## Architecture

```
Route → Middleware → Controller (thin) → FormRequest (validate + authorize)
      → Action/Service (business logic, transactions) → Model (Eloquent)
      → Resource (response shape)          Side effects → Event → Listener / Job
```

- **Controllers**: translate HTTP into a call and the result back into HTTP. Use at most 5–10 lines per method, with no business rules and no query building beyond simple scoped reads.
- **Form Requests**: hold all validation and request-level authorization. Pass only `$request->validated()` (or `safe()`) onward, never `$request->all()`.
- **Actions** (single-purpose `handle()` method) or **Services** (cohesive group of operations): hold business logic, are reusable from controllers, jobs and commands, and are unit-testable. Inject dependencies through the constructor.
- **Models**: hold relationships, casts, scopes, accessors and small domain helpers. They must not call HTTP, send mail or hold multi-model workflows.
- **No repository layer by default.** Eloquent already is the data-mapping abstraction. Add an interface only at true boundaries, such as an external API or a payment gateway, and bind it in a service provider.
- **Enums** (backed) replace magic strings for statuses and types. Cast them on the model.
- **DTOs** (`final readonly class`) are worthwhile when passing more than about 4 related values or crossing a layer boundary. They are not required for every call.
- **Events/Jobs**: anything slow or external (mail, webhooks, third-party APIs, image processing) goes in a queued job or listener.

## Core conventions

```php
<?php

declare(strict_types=1);   // only if the codebase already uses it; be consistent

namespace App\Actions\Orders;

final class CancelOrder
{
    public function __construct(private readonly PaymentGateway $payments) {}

    public function handle(Order $order, User $actor): Order
    {
        if (! $order->status->isCancellable()) {
            throw new OrderNotCancellable($order);   // domain exception rendered in bootstrap/app.php
        }

        return DB::transaction(function () use ($order, $actor) {
            $order->update(['status' => OrderStatus::Cancelled, 'cancelled_by' => $actor->id]);
            $this->payments->refund($order->payment_reference, $order->total);

            return $order;
        });
    }
}
```

- Type every parameter, return and property. Use constructor promotion, `readonly`, `match`, enums, first-class callables and named arguments where they help readability.
- Make a class `final` unless it is designed for extension. Do not make Eloquent models final, because packages and tests may extend them.
- Store money as **integer minor units** (cents) or use `decimal` columns with `decimal:2` casts. Never use floats.
- Configuration is read via `config()`, and **never `env()` outside `config/*.php`**, because it returns null once config is cached.
- Use framework helpers before packages: `Http`, `Str`, `Arr`, `Collection`, `Number`, `Context`, `Process`, `Concurrency`, `Pipeline`, `RateLimiter` and `Lock`.

## Step-by-step: adding a feature

1. **Inspect** related routes (`php artisan route:list --path=orders`), models, existing tests and a similar feature to copy.
2. **Write the feature test first** in `tests/Feature/...` covering the happy path, validation failure, an unauthorized user and the main edge case.
3. **Migration**: `php artisan make:migration create_orders_table`. Add foreign keys, indexes on lookup and filter columns, and a correct `down()`.
4. **Model, factory and enum**: `php artisan make:model Order -f`. Add `$fillable`, `casts()`, relationships and the backed enum.
5. **Policy**: `php artisan make:policy OrderPolicy --model=Order` (auto-discovered).
6. **Form Request**: `php artisan make:request StoreOrderRequest` with rules and `authorize()`.
7. **Action**: holds the business logic, with `DB::transaction` where several writes must succeed together.
8. **Controller and route**: keep the controller thin and return a Resource for APIs, or a view, redirect or Inertia response for web.
9. **Side effects**: an event, a queued listener or job, and `ShouldQueue` plus `afterCommit` where data must be committed first.
10. **Verify**: `php artisan test --filter=Order`, then the whole suite, then `vendor/bin/pint --dirty` and phpstan if present.

## Eloquent essentials

```php
// AppServiceProvider::boot(): catch N+1, mass-assignment and typo bugs outside production
Model::shouldBeStrict(! $this->app->isProduction());

// Eager load and select only what is needed
$orders = Order::query()
    ->select(['id', 'user_id', 'status', 'total', 'created_at'])
    ->with(['user:id,name', 'items.product:id,name'])
    ->withCount('items')
    ->whereBelongsTo($request->user())
    ->latest()
    ->cursorPaginate(25);

// Large data sets: never ->get() everything
Order::where('status', OrderStatus::Pending)->chunkById(500, fn ($orders) => /* ... */);
foreach (Order::lazyById(1000) as $order) { /* constant memory */ }

// Atomic updates and existence checks
$product->decrement('stock', $qty);        // not read-modify-write in PHP
Order::where(...)->exists();               // not ->count() > 0 or ->get()->isNotEmpty()

// Concurrency: lock rows you read-then-write inside a transaction
DB::transaction(fn () => Product::whereKey($id)->lockForUpdate()->first(), attempts: 3);
```

Scopes: prefer the `#[Scope]` attribute or `scopeX` methods, matching the codebase. Use `$fillable` (an allow-list), never `$guarded = []` on models that receive user input.

## Migrations

- Never edit a migration that has run in any shared environment. Add a new one instead.
- Use `foreignId('user_id')->constrained()->cascadeOnDelete()` (choose the delete behaviour deliberately) and add an index for every column used in `WHERE`, `JOIN` or `ORDER BY`.
- On big tables, follow expand → backfill (queued, chunked) → contract. See the `mysql` skill for online DDL.
- Make `down()` reverse `up()`. If a migration is irreversible, say so explicitly.

## Queues and jobs

```php
final class SendOrderConfirmation implements ShouldQueue
{
    use Queueable;

    public int $tries = 3;
    public int $timeout = 30;                     // keep below the queue connection's retry_after
    public function backoff(): array { return [10, 60, 300]; }

    public function __construct(public readonly Order $order) {}   // SerializesModels: stores the ID only

    public function handle(Mailer $mailer): void { /* idempotent: safe to run twice */ }

    public function failed(\Throwable $e): void { /* alert or compensate */ }
}

SendOrderConfirmation::dispatch($order)->afterCommit();
```

Jobs must be **idempotent**, because they can run more than once. Use `ShouldBeUnique` or `WithoutOverlapping` middleware where duplicates hurt. Use Horizon for Redis queues in production if it is installed. Run `php artisan queue:restart` on deploy.

## Security checklist

- Authorize **every** action that touches a resource, using policies through `Gate::authorize`, `can` middleware or FormRequest `authorize()`. Scope queries to the owner or tenant to prevent IDOR.
- Validate everything. Use `Rule::exists(...)->where(...)` to prevent referencing other tenants' records.
- Blade `{{ }}` escapes output. Use `{!! !!}` only for trusted or sanitized HTML.
- Raw SQL only with bindings: `DB::select('... where id = ?', [$id])`, `whereRaw('x = ?', [$v])`. Never interpolate. Whitelist column names used for sorting.
- Use the `throttle` middleware with named limiters (`RateLimiter::for(...)` in a provider) on login, password reset, OTP and public APIs.
- Use `encrypted` casts for sensitive columns, `Hash::make` for passwords (the framework default), and signed URLs for one-off links.
- File uploads: validate `mimes`/`mimetypes` plus `max`, store on a non-public disk with generated names, and serve through a controller with authorization.
- Production: `APP_DEBUG=false`, a unique `APP_KEY`, `.env` never committed, `SESSION_SECURE_COOKIE=true`, HTTPS. Run `composer audit` in CI.
- Sanctum: SPA cookie auth for first-party frontends (configure `SANCTUM_STATEFUL_DOMAINS` and CORS precisely), and tokens with abilities for third parties.

## Performance checklist

- Eager loading, `select` columns, `withCount` or `withSum` instead of loading relations to count them.
- Indexes match the queries. Check them with `EXPLAIN` (see `mysql`).
- Cache expensive reads with `Cache::remember` or `Cache::flexible`, with explicit TTLs and clear invalidation (see `redis`).
- Queue anything slow. Keep responses fast.
- Deploy with `composer install --no-dev --optimize-autoloader` and `php artisan optimize` (config, route, view and event cache). Enable OPcache with `validate_timestamps=0` in production and reload PHP-FPM on deploy.
- Measure before optimizing: Telescope or Debugbar locally, Pulse or APM in production.

## Testing

- Use Pest if `tests/Pest.php` exists, otherwise PHPUnit. Feature tests cover HTTP behaviour and unit tests cover actions and pure logic.
- Use `RefreshDatabase` (check that `tests/Pest.php` enables it for Feature tests), factories with states, and `actingAs`.
- Fake the boundaries: `Http::fake()`, `Mail::fake()`, `Queue::fake()`, `Event::fake([...])`, `Notification::fake()`, `Storage::fake()` and `$this->freezeTime()`. Add `Http::preventStrayRequests()` in `TestCase` setup.
- If production runs on MySQL, run CI on MySQL as well, because SQLite differs on JSON, collation, FK and locking behaviour.
- Use `php artisan test --parallel` (needs `brianium/paratest`) for big suites.

## Verification commands

```bash
php artisan test                       # or vendor/bin/pest --filter=...
vendor/bin/pint --dirty                # format changed files only (--test in CI)
vendor/bin/phpstan analyse             # if Larastan/PHPStan configured
php artisan route:list --except-vendor
composer audit
```

## Anti-patterns to avoid

Fat controllers, `$request->all()` into `create()`, `env()` in application code, queries in Blade loops, `Model::all()` on large tables, catching `\Exception` only to swallow it, business logic in model observers that hides side effects, generic `BaseRepository` wrappers around Eloquent, and facades or helpers in domain logic you need to unit-test without the framework (inject the dependency instead).
