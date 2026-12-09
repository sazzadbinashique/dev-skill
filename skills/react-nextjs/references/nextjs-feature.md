# Next.js App Router feature: posts list and create form (JavaScript)

This targets Next.js 15/16 with React 19. Adapt the auth, db and validator imports to what the project already uses.

## File layout

```
app/posts/page.js              Server Component: reads data, composes UI
app/posts/loading.js           Streaming fallback
app/posts/error.js             Error boundary (must be a Client Component)
features/posts/queries.js      server-only data access with auth checks
features/posts/actions.js      Server Actions (mutations)
features/posts/PostForm.jsx    Client Component (interactive leaf)
features/posts/PostForm.test.jsx
e2e/posts.spec.js              Playwright
```

## Data access layer (server-only)

```js
// features/posts/queries.js
import 'server-only';
import { cache } from 'react';
import { db } from '@/lib/db';
import { getSession } from '@/lib/auth';

/** Deduplicated per request; returns only the fields the UI needs (a DTO, not raw rows). */
export const listPosts = cache(async ({ cursor, limit = 20 } = {}) => {
  const session = await getSession();
  if (!session) return { posts: [], nextCursor: null };

  const rows = await db.post.findMany({
    where: { authorId: session.user.id },
    orderBy: { id: 'desc' },
    take: limit + 1,
    ...(cursor && { cursor: { id: cursor }, skip: 1 }),
    select: { id: true, title: true, createdAt: true },
  });

  const hasMore = rows.length > limit;
  const posts = hasMore ? rows.slice(0, limit) : rows;
  return { posts, nextCursor: hasMore ? posts.at(-1).id : null };
});
```

If the backend is a Laravel API instead of a database, `queries.js` calls it with `fetch` and forwards the session cookie or token. The page code stays the same.

## Page (Server Component)

```jsx
// app/posts/page.js
import { Suspense } from 'react';
import { listPosts } from '@/features/posts/queries';
import { createPost } from '@/features/posts/actions';
import { PostForm } from '@/features/posts/PostForm';

export const metadata = { title: 'Posts' };

export default async function PostsPage({ searchParams }) {
  const { cursor } = await searchParams;              // async in Next 15+

  return (
    <main className="mx-auto max-w-2xl space-y-8 p-6">
      <h1 className="text-2xl font-semibold">Posts</h1>
      <PostForm action={createPost} />
      <Suspense fallback={<p className="text-gray-500">Loading posts…</p>}>
        <PostList cursor={cursor ? Number(cursor) : undefined} />
      </Suspense>
    </main>
  );
}

async function PostList({ cursor }) {
  const { posts, nextCursor } = await listPosts({ cursor });
  if (posts.length === 0) return <p className="text-gray-500">No posts yet.</p>;

  return (
    <>
      <ul className="divide-y divide-gray-200">
        {posts.map((post) => (
          <li key={post.id} className="py-3">
            <p className="font-medium">{post.title}</p>
            <time className="text-sm text-gray-500" dateTime={post.createdAt.toISOString()}>
              {post.createdAt.toLocaleDateString()}
            </time>
          </li>
        ))}
      </ul>
      {nextCursor && <a href={`?cursor=${nextCursor}`} className="text-blue-600 hover:underline">Older posts</a>}
    </>
  );
}
```

## Server Action

```js
// features/posts/actions.js
'use server';

import { z } from 'zod';
import { revalidatePath } from 'next/cache';
import { getSession } from '@/lib/auth';
import { db } from '@/lib/db';

const CreatePost = z.object({
  title: z.string().trim().min(3, 'Title must be at least 3 characters').max(120),
});

export async function createPost(_prevState, formData) {
  const session = await getSession();
  if (!session) return { message: 'Please sign in.' };

  const parsed = CreatePost.safeParse({ title: formData.get('title') });
  if (!parsed.success) {
    return { errors: parsed.error.flatten().fieldErrors, values: { title: formData.get('title') } };
  }

  try {
    await db.post.create({ data: { title: parsed.data.title, authorId: session.user.id } });
  } catch (error) {
    console.error('createPost failed', { userId: session.user.id, error });   // no PII or secrets
    return { message: 'Could not save the post. Please try again.' };
  }

  revalidatePath('/posts');
  return { ok: true };
}
```

## Client form (interactive leaf)

```jsx
// features/posts/PostForm.jsx
'use client';

import { useActionState, useEffect, useRef } from 'react';

const initialState = { ok: false, errors: {}, message: '' };

export function PostForm({ action }) {
  const [state, formAction, isPending] = useActionState(action, initialState);
  const formRef = useRef(null);

  useEffect(() => {
    if (state.ok) formRef.current?.reset();          // sync with the DOM: a valid effect
  }, [state]);

  const titleError = state.errors?.title?.[0];

  return (
    <form ref={formRef} action={formAction} className="space-y-3" noValidate>
      <div>
        <label htmlFor="title" className="block text-sm font-medium">Title</label>
        <input
          id="title"
          name="title"
          defaultValue={state.values?.title ?? ''}
          aria-invalid={Boolean(titleError)}
          aria-describedby={titleError ? 'title-error' : undefined}
          className="mt-1 w-full rounded-md border border-gray-300 px-3 py-2 focus-visible:outline-2 focus-visible:outline-blue-600 aria-[invalid=true]:border-red-500"
        />
        {titleError && <p id="title-error" className="mt-1 text-sm text-red-600">{titleError}</p>}
      </div>
      {state.message && <p role="alert" className="text-sm text-red-600">{state.message}</p>}
      <button
        type="submit"
        disabled={isPending}
        className="rounded-md bg-blue-600 px-4 py-2 text-white hover:bg-blue-700 disabled:opacity-50"
      >
        {isPending ? 'Creating…' : 'Create post'}
      </button>
    </form>
  );
}
```

## Error boundary

```jsx
// app/posts/error.js
'use client';

export default function Error({ error, reset }) {
  return (
    <div role="alert" className="p-6">
      <p>Something went wrong loading posts.</p>
      <button onClick={reset} className="mt-2 underline">Try again</button>
    </div>
  );
}
```

## E2E test (Playwright)

```js
// e2e/posts.spec.js
import { test, expect } from '@playwright/test';

test('user creates a post', async ({ page }) => {
  await page.goto('/posts');                 // assumes an authenticated storageState fixture
  await page.getByLabel('Title').fill('Hello from Playwright');
  await page.getByRole('button', { name: 'Create post' }).click();
  await expect(page.getByText('Hello from Playwright')).toBeVisible();
});

test('shows validation error for short titles', async ({ page }) => {
  await page.goto('/posts');
  await page.getByLabel('Title').fill('Hi');
  await page.getByRole('button', { name: 'Create post' }).click();
  await expect(page.getByText('at least 3 characters')).toBeVisible();
});
```

## What this demonstrates

- Server-first rendering, with only the form shipped as client JavaScript.
- An action that authenticates, validates, takes ownership from the session, handles errors and revalidates.
- Cursor pagination, streaming with Suspense, and per-request deduplication with `cache()`.
- Accessible form errors (`aria-invalid`, `aria-describedby`, `role="alert"`) that tests can query by label and role.
