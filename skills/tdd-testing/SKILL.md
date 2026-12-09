---
name: tdd-testing
description: Test-driven development and testing strategy for Laravel (Pest/PHPUnit) and JavaScript (Vitest, Testing Library, Vue Test Utils, Playwright). Use when writing tests first, reproducing a bug with a failing test, adding coverage to untested code, choosing what and how to test (unit, feature, integration, E2E), mocking and faking boundaries, fixing flaky or slow tests, or setting up a test runner. Covers red-green-refactor, test design, framework fakes, deterministic tests and CI integration.
---

# TDD & Testing

## Step 0: Inspect the existing test setup

```bash
ls tests/ tests/Pest.php phpunit.xml 2>/dev/null; grep -E '"(pestphp/pest|phpunit/phpunit|brianium/paratest)"' composer.json
grep -E '"(vitest|jest|@testing-library/[a-z-]+|@vue/test-utils|@nuxt/test-utils|@playwright/test|cypress|msw)"' package.json
ls vitest.config.* jest.config.* playwright.config.* 2>/dev/null
php artisan test 2>&1 | tail -5; npm test -- --run 2>&1 | tail -5     # baseline: is the suite green now?
```

- Use the **existing** framework and conventions: file locations, naming, helpers, factories and custom assertions. Read two or three existing tests before writing new ones.
- Record the baseline. If tests already fail, tell the user before you change anything.

## When to use TDD

| Use test-first | Test after, or verify differently |
|---|---|
| Business rules, calculations, state machines | Exploratory spikes (then delete them or rewrite them with tests) |
| **Bug fixes** (reproduce first, always) | Pure visual or layout styling (check it visually) |
| API endpoints and validation | Framework scaffolding and config wiring |
| Authorization rules | Third-party SDK glue (use a thin adapter plus a contract test) |
| Parsers, formatters, data transformations | Prototypes the user explicitly wants quick |

## Red → Green → Refactor

1. **Red**: write one small test for the next behaviour. Run it and confirm it fails **for the right reason**: an assertion failure, not a typo or a missing import.
2. **Green**: write the simplest production code that passes. Hard-coding is acceptable until the next test forces generalization.
3. **Refactor**: remove duplication and improve names while all tests stay green. Refactor the tests too.
4. Repeat. Commit at green points.

## Bug-fix workflow

1. Reproduce the bug manually, or from the report, and identify the smallest failing scenario.
2. Write a test that reproduces it. Watch it fail, and check that the failure matches the reported symptom.
3. Fix the root cause, not the symptom. The test goes green.
4. Look for the same bug pattern elsewhere (Grep). Add tests where it applies.
5. Run the full suite.

## What makes a good test

- **Test behaviour through public interfaces**: inputs, outputs and observable side effects. Do not assert private methods or internal calls. Implementation-coupled tests break on every refactor.
- **One reason to fail**: one behaviour per test. Several assertions are fine when they describe one outcome.
- **Arrange, Act, Assert**, with visible structure. Keep setup short by using factories, builders and helpers.
- **Descriptive names**: `it('rejects orders above available stock')`, not `test_order_2`.
- **Deterministic**: no real network, no reliance on the current time or random values without control, and no order dependence between tests.
- **Fast**: unit tests run in milliseconds, and the suite should run in minutes. Slow suites get skipped.

## Test pyramid for this stack

| Layer | Laravel | JavaScript | Share |
|---|---|---|---|
| Unit | Actions, services, value objects, enums (Pest unit, no DB if possible) | Pure functions, composables and hooks (Vitest) | Many |
| Feature or integration | HTTP tests with DB (`RefreshDatabase`), jobs, commands | Components with Testing Library or VTU, API routes | Most value |
| E2E | Laravel Dusk or Pest 4 browser tests (if used) | Playwright against a real build | Few critical flows |

## Mock only at boundaries

Fake what you do not own or cannot run deterministically: HTTP APIs, mail, queues, payment gateways, the clock and randomness. **Do not mock** your own models, the database (use a real test DB) or the code under test.

### Laravel fakes

```php
Http::preventStrayRequests();                       // in TestCase::setUp(): fail on any un-faked HTTP call
Http::fake(['api.stripe.com/*' => Http::response(['id' => 'ch_1'], 200)]);
Mail::fake();          Mail::assertQueued(OrderShipped::class, fn ($m) => $m->hasTo($user->email));
Queue::fake();         Queue::assertPushed(ProcessPodcast::class);
Event::fake([OrderPlaced::class]);   // fake only listed events, so model events still fire
Notification::fake();  Notification::assertSentTo($user, InvoicePaid::class);
Storage::fake('s3');   Storage::disk('s3')->assertExists($path);
$this->freezeTime();   $this->travel(5)->days();
```

```php
// Unit test of an action with a faked boundary (Pest)
it('refunds the payment when cancelling a pending order', function () {
    $gateway = Mockery::mock(PaymentGateway::class);
    $gateway->expects('refund')->with('pay_123', 5000)->once();

    $order = Order::factory()->pending()->create(['payment_reference' => 'pay_123', 'total' => 5000]);

    (new CancelOrder($gateway))->handle($order, $order->user);

    expect($order->fresh()->status)->toBe(OrderStatus::Cancelled);
});
```

### JavaScript

```js
// Vitest: control time, stub globals and modules
vi.useFakeTimers(); vi.setSystemTime(new Date('2026-01-15T10:00:00Z'));
vi.stubGlobal('fetch', vi.fn().mockResolvedValue(new Response('{}')));
vi.mock('@/lib/analytics', () => ({ track: vi.fn() }));
afterEach(() => { vi.useRealTimers(); vi.unstubAllGlobals(); vi.restoreAllMocks(); });
```

```jsx
// Testing Library: query like a user (role, label, text), not by CSS class or test-id first
import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';

it('disables submit until the email is valid', async () => {
  const user = userEvent.setup();
  render(<SignupForm onSubmit={vi.fn()} />);
  const submit = screen.getByRole('button', { name: /sign up/i });

  expect(submit).toBeDisabled();
  await user.type(screen.getByLabelText(/email/i), 'a@b.co');
  expect(submit).toBeEnabled();
});
```

```js
// Playwright: resilient locators, web-first assertions (auto-wait), no sleeps
test('checkout happy path', async ({ page }) => {
  await page.goto('/products/1');
  await page.getByRole('button', { name: 'Add to cart' }).click();
  await page.getByRole('link', { name: 'Cart (1)' }).click();
  await page.getByRole('button', { name: 'Checkout' }).click();
  await expect(page.getByRole('heading', { name: 'Order confirmed' })).toBeVisible();
});
```

Use MSW for network-level API mocking in component tests **only if** it is already installed, or when many tests need the same API surface. `vi.stubGlobal('fetch')` is enough for a few cases.

## Data-driven tests

```php
it('calculates shipping', function (int $weightGrams, string $zone, int $expectedCents) {
    expect(ShippingCalculator::quote($weightGrams, $zone))->toBe($expectedCents);
})->with([
    'light domestic' => [500, 'domestic', 499],
    'heavy domestic' => [5000, 'domestic', 1299],
    'boundary 1kg'   => [1000, 'domestic', 499],
    'international'  => [500, 'intl', 1999],
]);
```

```js
it.each([
  ['', false], ['a@b.co', true], ['no-at-sign', false], ['a@b', false],
])('isValidEmail(%j) → %s', (input, expected) => {
  expect(isValidEmail(input)).toBe(expected);
});
```

Always cover **edge cases**: empty, null or undefined, zero, negative, boundaries (exactly at a limit, one over), very large inputs, unicode, duplicates, concurrency (two requests at once), unauthorized and other-tenant access.

## Flaky tests

Root causes are usually time (use frozen clocks), order dependence (shared state, missing DB reset), async races (await properly, use Playwright web-first assertions and never `waitForTimeout`), real network calls, or randomness in factories that hits unique constraints. **Fix or quarantine with a tracking issue.** Never just add retries.

## Coverage

Coverage is a signal for finding untested code, not a target. Prioritize covering critical paths: money, auth, data integrity and integrations. Use `php artisan test --coverage --min=80` or `vitest run --coverage` if the team has set thresholds. Do not write assertion-free tests to inflate numbers. For critical logic, mutation testing (`pest --mutate`, StrykerJS) shows whether tests actually catch bugs.

## Verification

```bash
php artisan test --filter=NameOfTest          # focused, during the loop
php artisan test                              # full suite before finishing
npx vitest run src/path                       # focused JS
npx vitest run && npx playwright test         # full JS
```
