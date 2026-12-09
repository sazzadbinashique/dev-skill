---
name: refactoring
description: Safe, incremental refactoring of Laravel/PHP and JavaScript (React, Vue) code without changing behaviour. Use when code is hard to change or understand, when asked to clean up, restructure, decouple, extract or simplify code, when removing duplication, splitting fat controllers, models or components, migrating legacy patterns, or preparing code for a new feature. Covers characterization tests, code-smell diagnosis, small-step technique with a refactoring catalog, and legacy-code strategies.
---

# Refactoring

Refactoring changes structure **without changing behaviour**. Never mix it with feature work or bug fixes in the same step or commit.

## Preconditions (do not skip)

1. **Understand the code**: read it and its callers (Grep for usages, including string references in routes, config, Blade or templates and service container bindings) and its tests.
2. **Have a safety net**: if tests are missing, write **characterization tests** first. They pin down the current behaviour, quirks included. Fixing the quirks is a separate, deliberate change.
3. **Start green**: the suite passes before you begin. Run the relevant tests after **every** step.
4. **Agree on scope**: refactor what the task needs, which is usually the code you are about to change ("make the change easy, then make the easy change"). Do not refactor the whole codebase opportunistically. Mention other problems as follow-ups.

```php
// Characterization test: record what it does today, even if odd
it('keeps current discount behaviour for legacy coupons', function () {
    $result = app(PriceCalculator::class)->total(cartWith(items: 3, coupon: 'LEGACY10'));
    expect($result)->toBe(2691);   // observed value; documents present behaviour
});
```

## Diagnose: smells and the refactorings that fix them

| Smell | Refactoring |
|---|---|
| Fat controller (validation, logic, queries, side effects together) | Extract a **Form Request**, extract an **Action or Service**, move side effects to **Events or Jobs**, shape output with a **Resource** |
| Long method | **Extract Method** with intention-revealing names, and use guard clauses to flatten nesting |
| God class or model (dozens of unrelated methods) | **Extract Class** along responsibilities: query scopes, value objects, actions, traits only for truly shared behaviour |
| Repeated `switch`/`match` on type or status in several places | **Enum with methods**, or **Replace Conditional with Polymorphism** (a strategy map) |
| Magic strings and numbers | Backed **enums** and named constants |
| Long parameter lists or data clumps | **Introduce Parameter Object** (a readonly DTO or value object) |
| Primitive obsession (money as float, email as string everywhere) | **Value objects** (`Money`, `EmailAddress`) with validation in the constructor |
| Duplicate business rule in two or more places | **Extract** it to one function, class, scope or composable, used everywhere |
| Feature envy (a method mostly uses another object's data) | **Move Method** to that object |
| Hidden dependencies (`new` and static calls inside logic) | **Constructor injection**, and an interface at true boundaries only |
| React component doing fetching, state and rendering together | **Extract custom hook** for logic, split into container and presentational components, and move data fetching to the server where possible |
| Vue component with a sprawling `<script>` | **Extract composables** (`useX`), split child components, and turn derived values into `computed` |
| `useEffect` or `watch` syncing derived state | Compute during render or use `computed`, and remove the effect |
| Deep prop drilling | Composition (`children` or slots), then context or provide/inject, then a store as the last resort |
| Dead code or unused flags | **Delete** it (git remembers) after confirming there are no dynamic references |

## Technique: small, safe steps

1. Make **one** mechanical change, such as extracting a method, renaming, moving or inlining.
2. Run the tests. If they are green, continue. If they are red, **undo** and take a smaller step. Do not debug forward.
3. Commit at meaningful green points with a `refactor:` prefix, so reviewers know no behaviour changed.
4. Use the IDE or tooling for renames and moves where possible. Then Grep for string-based references the tooling misses: route names, `config()` keys, Blade components, dynamic `app()` resolution and queued job class names in serialized payloads.
5. **Watch public contracts**: renaming API JSON keys, route names, event or job class names (jobs already in the queue), DB columns or `localStorage` keys is a behaviour change. Handle it with expand/contract or aliases.

## Worked example: fat Laravel controller → layered

**Before**

```php
public function store(Request $request)
{
    $request->validate(['email' => 'required|email', 'plan' => 'required']);
    if (User::where('email', $request->email)->exists()) {
        return back()->withErrors(['email' => 'Taken']);
    }
    $user = User::create($request->all());                       // mass assignment risk
    $price = $request->plan == 'pro' ? 2900 : ($request->plan == 'team' ? 9900 : 0);
    Stripe::charges()->create(['amount' => $price, 'customer' => $user->stripe_id]);
    Mail::to($user)->send(new Welcome($user));                    // slow, in-request
    return redirect('/dashboard');
}
```

**Steps** (tests green after each one):
1. Write a feature test covering the current behaviour (success, duplicate email, validation).
2. Move the validation into `RegisterUserRequest`, using `unique:users,email` in place of the manual check (same observable behaviour), and pass `validated()` instead of `all()`.
3. Replace the plan strings with a `Plan` enum that has a `priceInCents()` method.
4. Extract a `RegisterUser` action that holds the creation and the charge in one place, with the gateway injected through an interface.
5. Replace the inline mail with a `UserRegistered` event and a queued listener.

**After**

```php
public function store(RegisterUserRequest $request, RegisterUser $registerUser): RedirectResponse
{
    $registerUser->handle($request->validated());

    return redirect()->route('dashboard');
}
```

Each step is a separate, reviewable commit. The behaviour stays identical apart from the deliberate security fix in step 2: dropping `all()` is a behaviour change, so call it out explicitly.

## Worked example: React component → hook + presentational

```jsx
// Before: one 150-line component mixing fetch logic, race conditions and markup.
// After: logic in a hook (with cancellation), markup in a presentational component.
function useUserSearch(term) {
  const [state, setState] = useState({ users: [], status: 'idle' });
  useEffect(() => {
    if (term.length < 2) {
      setState({ users: [], status: 'idle' });
      return;
    }
    const controller = new AbortController();
    setState((s) => ({ ...s, status: 'loading' }));
    fetch(`/api/users?q=${encodeURIComponent(term)}`, { signal: controller.signal })
      .then((r) => r.json())
      .then(({ data }) => setState({ users: data, status: 'done' }))
      .catch((e) => e.name !== 'AbortError' && setState({ users: [], status: 'error' }));
    return () => controller.abort();
  }, [term]);
  return state;
}

export function UserSearch() {
  const [term, setTerm] = useState('');
  const { users, status } = useUserSearch(useDeferredValue(term));
  return <UserSearchView term={term} onTermChange={setTerm} users={users} status={status} />;
}
```

The hook is unit-testable with `renderHook`, and the view is testable with plain props. If the project uses TanStack Query or SWR, the hook should wrap that instead.

## Legacy-code strategies

- **Strangler fig**: build the new implementation beside the old one, route traffic gradually (feature flag or route by route), then delete the old code.
- **Seams**: introduce a constructor parameter or interface where a hard dependency blocks testing, then test through it.
- **Sprout method or class**: write new behaviour in a new, tested unit, and call it from the legacy code instead of growing the legacy method.
- **Upgrade one framework major at a time**, following the official upgrade guide, with tests green at each version. Laravel Shift or Rector can automate parts, but only with the user's agreement.

## Done when

- Behaviour is unchanged: the same tests pass, and no test assertions were modified other than for deliberate, called-out changes.
- The code is measurably simpler: fewer responsibilities per unit, less duplication, clearer names, and one place per business rule.
- No speculative abstractions were introduced. Each new class or function has a current caller and a reason to exist.
