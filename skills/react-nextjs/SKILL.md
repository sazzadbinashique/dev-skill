---
name: react-nextjs
description: React (18/19) and Next.js engineering in JavaScript. Use when building or modifying React components, hooks, forms, state or data fetching, or Next.js App Router or Pages Router code, including Server Components, Client Components, Server Actions, route handlers, layouts, loading and error boundaries, caching and revalidation, metadata, middleware or proxy, images, fonts and deployment. Also for React with Vite or with Laravel Inertia. Covers version-aware APIs, component architecture, security of Server Actions, performance, and Vitest, Testing Library and Playwright testing.
---

# React & Next.js

Follow https://react.dev and https://nextjs.org/docs for the **installed** versions. A full worked feature lives in [references/nextjs-feature.md](references/nextjs-feature.md).

## Step 0: Inspect

```bash
grep -E '"(next|react|react-dom|@inertiajs/react|@tanstack/react-query|swr|zustand|@reduxjs/toolkit|zod|react-hook-form)"' package.json
ls app pages src/app src/pages 2>/dev/null        # App Router (app/) vs Pages Router (pages/)
ls next.config.* middleware.* proxy.* jsconfig.json 2>/dev/null
grep -rn "reactCompiler" next.config.* 2>/dev/null # React Compiler enabled? then skip manual memoization
ls vitest.config.* jest.config.* playwright.config.* 2>/dev/null
```

**Version-aware facts (verify against the installed version)**
- **React 19**: `ref` is a regular prop (no `forwardRef` needed), plus `use()`, `useActionState`, `useOptimistic`, `useFormStatus` and `<form action={fn}>`. React 19.2 adds `<Activity>` and `useEffectEvent`. React 18 has none of these, so do not use them there.
- **Next.js 15+**: `params`, `searchParams`, `cookies()`, `headers()` and `draftMode()` are **async** and must be awaited. `fetch` is **not cached by default**.
- **Next.js 16**: Turbopack is the default bundler. `middleware.js` was renamed to **`proxy.js`** (the Node runtime). Cache Components (`'use cache'`, `cacheLife`, `cacheTag`) are opt-in through config. Check `next.config` before using `'use cache'`.
- Mixed routers: if `pages/` exists, keep features there unless the team is migrating.
- Keep `react`, `react-dom` and `next` **patched**. Critical vulnerabilities in React Server Components and Next.js were disclosed in 2025, including an RSC remote-code-execution flaw and a middleware auth bypass.

## Component architecture

- **Server Components by default** (App Router). They fetch data directly, keep secrets on the server and ship zero JavaScript.
- Add `'use client'` only on the **smallest interactive leaf**: things that use state, effects, event handlers or browser APIs. Pass Server Components as `children` into client wrappers instead of converting whole trees.
- Folder layout: `app/(group)/feature/page.js` composes; `components/` holds shared UI; `features/<name>/` (or colocated `_components`) holds feature UI, actions and queries; `lib/` holds server utilities (db, auth) and pure functions.
- Data access: put it in a server-only module (`import 'server-only'`) that checks auth and returns minimal DTOs. Never pass full DB rows to Client Components.
- Props: destructure and give defaults in the signature. Document non-obvious props with JSDoc.
- Composition beats configuration. Prefer `children` and slots to boolean-prop explosions.

## Hooks and state rules

- **You probably don't need an effect.** Compute derived values during render. Handle user events in handlers. Reset state with `key`. Use effects only to sync with external systems (subscriptions, DOM APIs, timers).
- State location, in order: local state → lift to the nearest common parent → context for low-frequency global values (theme, user) → a store (Zustand or Redux) only if it is already used or truly needed.
- **Server state is not client state.** Use Server Components or Server Actions, or TanStack Query or SWR in client-heavy apps. Do not copy server data into `useState` or global stores.
- Use stable `key`s from data IDs, never array indexes for dynamic lists.
- With the React Compiler enabled, avoid manual `useMemo`, `useCallback` and `memo`. Without it, memoize only measured hot paths or referentially sensitive props.
- Custom hooks (`useX`) extract reusable *stateful logic*, not markup.

## Server Actions and route handlers (security-critical)

Server Actions are **public HTTP endpoints**, even when they are only imported from a form. Every action must:

```js
'use server';

import { z } from 'zod';                        // or the project's existing validator
import { revalidatePath } from 'next/cache';
import { requireUser } from '@/lib/auth';       // server-only helper that throws or redirects
import { db } from '@/lib/db';

const schema = z.object({ title: z.string().trim().min(3).max(120) });

export async function createPost(prevState, formData) {
  const user = await requireUser();                                    // 1. authenticate
  const parsed = schema.safeParse({ title: formData.get('title') });  // 2. validate
  if (!parsed.success) {
    return { errors: parsed.error.flatten().fieldErrors };
  }
  if (!user.canCreatePosts) return { message: 'Not allowed' };         // 3. authorize

  await db.post.create({ data: { ...parsed.data, authorId: user.id } }); // ownership from session
  revalidatePath('/posts');                                            // 4. refresh caches
  return { ok: true };
}
```

- Never trust IDs, prices or roles from `formData`. Re-derive them on the server.
- Do auth checks **in the data layer and in actions**. Middleware or proxy is only an optimistic first gate.
- Route handlers (`app/api/**/route.js`) serve webhooks, third-party callers and non-form clients. Verify webhook signatures and validate bodies.

## Caching and data fetching (App Router)

- Fetch in parallel: `const [a, b] = await Promise.all([getA(), getB()])`. Avoid request waterfalls.
- Stream slow parts with `<Suspense fallback={...}>` or a route-level `loading.js`.
- Deduplicate per-request reads with React `cache()`.
- Invalidate after mutations with `revalidatePath` or `revalidateTag` (and `updateTag` for read-your-writes in Next 16). Choose caching per route deliberately and document it.
- Use `generateStaticParams` and static rendering for content that rarely changes.

## Security checklist

- Only `NEXT_PUBLIC_*` variables reach the browser. Guard server modules with `import 'server-only'`.
- Never use `dangerouslySetInnerHTML` with unsanitized input. Use DOMPurify, or render Markdown with a sanitizing renderer.
- Set security headers (CSP, `X-Content-Type-Options`, `Referrer-Policy`, `frame-ancestors`) in `next.config.js` `headers()` or the proxy. Do not weaken an existing CSP.
- Use cookie sessions with `httpOnly`, `secure` and `sameSite=lax|strict`. Avoid storing tokens in `localStorage`.
- Validate redirect targets (open redirect). Restrict `images.remotePatterns` to known hosts.

## Performance checklist

- Keep the client bundle small: push `'use client'` down, use `next/dynamic` for heavy client-only widgets, and avoid importing server or large libraries into client files.
- Use `next/image` with explicit `sizes` and `priority` only for the LCP image, and `next/font` for self-hosted fonts with no layout shift.
- Use `next/link` for prefetching. Avoid layout shift by reserving space for async content.
- Measure with `next build` output (route sizes), Lighthouse and the Web Vitals targets: LCP < 2.5 s, INP < 200 ms, CLS < 0.1.

## Testing

- **Unit and component**: Vitest + `@testing-library/react` + `@testing-library/user-event`. Query by role or label, as users do. Test behaviour, not implementation.
- Async Server Components are not supported by RTL. Test their data functions directly, and cover the page with Playwright.
- **E2E**: Playwright for critical flows (auth, checkout, forms) against a production build (`next build && next start`).
- Server Actions: unit-test the validation and authorization logic by extracting it into pure functions or testing the action with a mocked session and db.

```jsx
// features/posts/PostForm.test.jsx
import { render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { vi, it, expect } from 'vitest';
import { PostForm } from './PostForm';

it('shows field errors returned by the action', async () => {
  const action = vi.fn().mockResolvedValue({ errors: { title: ['Too short'] } });
  render(<PostForm action={action} />);

  await userEvent.type(screen.getByLabelText(/title/i), 'Hi');
  await userEvent.click(screen.getByRole('button', { name: /create/i }));

  expect(await screen.findByText('Too short')).toBeInTheDocument();
});
```

## Inertia (Laravel + React)

Pages live in `resources/js/Pages`. Data comes from controller props, so validate and authorize in Laravel (see `laravel`). Use `useForm` from `@inertiajs/react` for forms and errors. Share only minimal global props through `HandleInertiaRequests::share()`, and never share secrets or whole models.

## Verification

```bash
npm run lint && npx vitest run && npm run build
npx playwright test          # if configured
```
