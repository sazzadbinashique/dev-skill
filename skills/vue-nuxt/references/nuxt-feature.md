# Nuxt feature: todo list with server routes (JavaScript, Nuxt 4 layout)

For Nuxt 3, drop the `app/` prefix from paths. Swap `useDb()` and `requireUser()` for the project's real data and auth utilities. For example, with `nuxt-auth-utils` use `requireUserSession(event)`. With a Laravel API backend, the server routes become thin proxies or the composable calls Laravel directly.

## Layout

```
server/utils/auth.js             requireUser(event): throws 401
server/api/todos/index.get.js    list the current user's todos
server/api/todos/index.post.js   create a todo
server/api/todos/[id].patch.js   toggle or rename (ownership enforced)
app/composables/useTodos.js      client-facing API + state
app/pages/todos.vue              page
tests/todos.api.test.js          server route tests (@nuxt/test-utils e2e)
```

## Server utilities and routes

```js
// server/utils/auth.js  (auto-imported in server/)
export async function requireUser(event) {
  const session = await getUserSession(event);   // from the project's auth layer
  if (!session?.user) throw createError({ statusCode: 401, statusMessage: 'Unauthorized' });
  return session.user;
}
```

```js
// server/api/todos/index.get.js
export default defineEventHandler(async (event) => {
  const user = await requireUser(event);
  return useDb().todo.findMany({
    where: { userId: user.id },
    orderBy: { createdAt: 'desc' },
    select: { id: true, title: true, done: true },
    take: 200,                                   // never unbounded
  });
});
```

```js
// server/api/todos/index.post.js
import { z } from 'zod';

const Body = z.object({ title: z.string().trim().min(1).max(200) });

export default defineEventHandler(async (event) => {
  const user = await requireUser(event);
  const { title } = await readValidatedBody(event, Body.parse);

  setResponseStatus(event, 201);
  return useDb().todo.create({
    data: { title, userId: user.id },            // ownership from the session, never the body
    select: { id: true, title: true, done: true },
  });
});
```

```js
// server/api/todos/[id].patch.js
import { z } from 'zod';

const Params = z.object({ id: z.coerce.number().int().positive() });
const Body = z.object({ title: z.string().trim().min(1).max(200).optional(), done: z.boolean().optional() })
  .refine((b) => Object.keys(b).length > 0, 'Nothing to update');

export default defineEventHandler(async (event) => {
  const user = await requireUser(event);
  const { id } = await getValidatedRouterParams(event, Params.parse);
  const data = await readValidatedBody(event, Body.parse);

  // Scoped update prevents IDOR: another user's id simply matches 0 rows.
  const { count } = await useDb().todo.updateMany({ where: { id, userId: user.id }, data });
  if (count === 0) throw createError({ statusCode: 404, statusMessage: 'Todo not found' });

  return useDb().todo.findUnique({ where: { id }, select: { id: true, title: true, done: true } });
});
```

## Composable

```js
// app/composables/useTodos.js
export function useTodos() {
  const { data: todos, status, error, refresh } = useFetch('/api/todos', {
    key: 'todos',
    default: () => [],
  });

  async function add(title) {
    const todo = await $fetch('/api/todos', { method: 'POST', body: { title } });
    todos.value = [todo, ...todos.value];        // data is a shallowRef: replace, don't mutate
  }

  async function toggle(todo) {
    const previous = todos.value;
    todos.value = todos.value.map((t) => (t.id === todo.id ? { ...t, done: !t.done } : t)); // optimistic
    try {
      await $fetch(`/api/todos/${todo.id}`, { method: 'PATCH', body: { done: !todo.done } });
    } catch (e) {
      todos.value = previous;                    // roll back
      throw e;
    }
  }

  return { todos, status, error, refresh, add, toggle };
}
```

## Page

```vue
<!-- app/pages/todos.vue -->
<script setup>
definePageMeta({ middleware: 'auth' });
useSeoMeta({ title: 'My todos' });

const { todos, status, error, add, toggle } = useTodos();
const title = ref('');
const formError = ref('');

async function submit() {
  formError.value = '';
  try {
    await add(title.value);
    title.value = '';
  } catch (e) {
    formError.value = e?.data?.message ?? 'Could not add the todo.';
  }
}
</script>

<template>
  <main class="mx-auto max-w-xl space-y-6 p-6">
    <h1 class="text-2xl font-semibold">My todos</h1>

    <form class="flex gap-2" @submit.prevent="submit">
      <label for="title" class="sr-only">New todo</label>
      <input id="title" v-model="title" required maxlength="200" placeholder="What needs doing?"
             class="flex-1 rounded-md border border-gray-300 px-3 py-2" />
      <button class="rounded-md bg-blue-600 px-4 py-2 text-white hover:bg-blue-700">Add</button>
    </form>
    <p v-if="formError" role="alert" class="text-sm text-red-600">{{ formError }}</p>

    <p v-if="status === 'pending'" class="text-gray-500">Loading…</p>
    <p v-else-if="error" role="alert" class="text-red-600">Failed to load todos.</p>
    <ul v-else class="divide-y divide-gray-200">
      <li v-for="todo in todos" :key="todo.id" class="flex items-center gap-3 py-2">
        <input :id="`todo-${todo.id}`" type="checkbox" :checked="todo.done" @change="toggle(todo)" />
        <label :for="`todo-${todo.id}`" :class="{ 'text-gray-400 line-through': todo.done }">{{ todo.title }}</label>
      </li>
    </ul>
  </main>
</template>
```

## API test (@nuxt/test-utils)

```js
// tests/todos.api.test.js
import { describe, it, expect } from 'vitest';
import { setup, $fetch } from '@nuxt/test-utils/e2e';

describe('todos API', async () => {
  await setup({ server: true });

  it('rejects unauthenticated requests', async () => {
    const error = await $fetch('/api/todos').catch((e) => e);
    expect(error.statusCode ?? error.response?.status).toBe(401);
  });
});
```

Also unit-test validation schemas and pure helpers directly with Vitest. Cover the full flow (sign in, add, toggle) with Playwright.
