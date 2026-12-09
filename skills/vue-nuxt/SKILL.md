---
name: vue-nuxt
description: Vue 3 (Composition API, script setup) and Nuxt 3/4 engineering in JavaScript. Use when building or modifying Vue single-file components, props, emits and v-model, composables, Pinia stores, Vue Router, or Nuxt pages, layouts, middleware, plugins, useFetch/useAsyncData, server routes (Nitro/h3), runtimeConfig, route rules, SSR or hydration issues. Also for Vue with Vite or Laravel Inertia. Covers version detection, component and state architecture, SSR-safe data fetching, security, performance, and Vitest, Vue Test Utils and Playwright testing.
---

# Vue 3 & Nuxt

Follow https://vuejs.org and https://nuxt.com/docs for the **installed** versions. A full worked feature is in [references/nuxt-feature.md](references/nuxt-feature.md).

## Step 0: Inspect

```bash
grep -E '"(vue|nuxt|pinia|@pinia/nuxt|vue-router|@inertiajs/vue3|@vueuse/core|@nuxt/(ui|image|test-utils|eslint)|zod|valibot)"' package.json
ls nuxt.config.* app.config.* vite.config.* 2>/dev/null
ls app/ pages/ server/ composables/ stores/ 2>/dev/null   # Nuxt 4 puts the srcDir at app/, Nuxt 3 at the root
grep -rln "defineComponent\|export default {" --include=*.vue . 2>/dev/null | grep -v node_modules | head  # Options API in use?
```

**Version-aware facts**
- **Vue 3.5+**: reactive props destructure (`const { size = 'md' } = defineProps(...)` stays reactive), `useTemplateRef()`, `useId()`, and `defineModel()` (stable since 3.4). Older 3.x lacks these.
- **Nuxt 4**: app code lives in `app/` (pages, components, composables, layouts, middleware, plugins, `app.vue`), while `server/`, `shared/` and `public/` stay at the root. Data from `useFetch`/`useAsyncData` is a `shallowRef`, and the default is `undefined` instead of `null`. Nuxt 3 projects keep everything at the root, so follow whichever layout is present.
- If components use the **Options API**, keep that style in those files unless asked to migrate. New files may use `<script setup>` if the codebase already mixes styles.

## Component conventions

```vue
<!-- components/QuantityInput.vue -->
<script setup>
const props = defineProps({
  min: { type: Number, default: 1 },
  max: { type: Number, default: 99 },
  label: { type: String, required: true },
});
const quantity = defineModel({ type: Number, default: 1 });   // parent: v-model="qty"
const emit = defineEmits(['limit-reached']);
const inputId = useId();                                       // SSR-safe unique id (Vue 3.5+)

function step(delta) {
  const next = Math.min(props.max, Math.max(props.min, quantity.value + delta));
  if (next === quantity.value) emit('limit-reached', delta > 0 ? 'max' : 'min');
  quantity.value = next;
}
</script>

<template>
  <div class="flex items-center gap-2">
    <label :for="inputId" class="text-sm font-medium">{{ label }}</label>
    <button type="button" aria-label="Decrease" class="size-8 rounded border" @click="step(-1)">−</button>
    <input :id="inputId" v-model.number="quantity" type="number" :min="min" :max="max" class="w-16 rounded border px-2 text-center" />
    <button type="button" aria-label="Increase" class="size-8 rounded border" @click="step(1)">+</button>
  </div>
</template>
```

- Use `<script setup>` with the Composition API, and declare props, emits and models with runtime definitions (validation in dev) plus JSDoc where useful.
- Use PascalCase component names with multi-word names (`UserCard`, not `Card`). Name one component per file the same as the component.
- Props down, events up. Never mutate props. Use `defineModel` for two-way binding.
- Use `computed` for derived state, and `watch` or `watchEffect` only for side effects such as syncing to storage or reacting to external changes. Clean up with `onWatcherCleanup` (3.5+) or the `onCleanup` argument.
- Always give `v-for` a stable `:key`. Never put `v-if` and `v-for` on the same element; filter in a `computed` instead.
- Use `shallowRef` or `shallowReactive` for large immutable data (lists from an API, chart data).

## Composables (reusable stateful logic)

```js
// composables/useDebouncedSearch.js
import { ref, watch, onScopeDispose } from 'vue';

/**
 * @param {(term: string, signal: AbortSignal) => Promise<any[]>} searchFn
 * @param {{ delay?: number, minLength?: number }} [options]
 */
export function useDebouncedSearch(searchFn, { delay = 300, minLength = 2 } = {}) {
  const term = ref('');
  const results = ref([]);
  const pending = ref(false);
  const error = ref(null);
  let timer;
  let controller;

  watch(term, (value) => {
    clearTimeout(timer);
    controller?.abort();
    if (value.trim().length < minLength) {
      results.value = [];
      return;
    }
    timer = setTimeout(async () => {
      controller = new AbortController();
      pending.value = true;
      error.value = null;
      try {
        results.value = await searchFn(value.trim(), controller.signal);
      } catch (e) {
        if (e.name !== 'AbortError') error.value = e;
      } finally {
        pending.value = false;
      }
    }, delay);
  });

  onScopeDispose(() => {
    clearTimeout(timer);
    controller?.abort();
  });

  return { term, results, pending, error };
}
```

Name composables `useX`. They return refs (not unwrapped values) and clean up after themselves. Use `@vueuse/core` if it is already installed, rather than re-implementing its utilities.

## State management

- Order of preference: local state → a composable shared across a few components → **Pinia** for real app-wide client state such as the cart, auth user or UI preferences.
- **Pinia setup stores**: `defineStore('cart', () => { const items = ref([]); const total = computed(...); function add() {}; return { items, total, add } })`. Use `storeToRefs(store)` when destructuring state.
- In Nuxt, server data belongs in `useFetch` or `useAsyncData`, not Pinia. Use `useState('key', () => init)` for small SSR-safe shared state.
- **Never** create module-level `ref()` singletons in Nuxt, because they leak state between users during SSR.

## Nuxt data fetching (SSR-safe)

```js
// In pages/components: fetch on the server, hydrate on the client, no double fetch
const route = useRoute();
const { data: product, status, error, refresh } = await useFetch(() => `/api/products/${route.params.id}`, {
  pick: ['id', 'name', 'price', 'stock'],    // trim the hydration payload
});

// In event handlers (client interactions): use $fetch, not useFetch
async function addToCart() {
  await $fetch('/api/cart', { method: 'POST', body: { productId: product.value.id, quantity: 1 } });
}
```

- `useFetch` and `useAsyncData` run during setup, not in handlers or `onMounted`. Use `$fetch` for user-triggered mutations.
- Use `lazy: true` (or `useLazyFetch`) for non-critical data, so navigation is not blocked. Handle `status === 'pending'`.
- Use `server: false` only for user-specific or browser-only data that must not be SSR-rendered.
- Pass cookies on SSR calls to external APIs with `useRequestHeaders(['cookie'])` when needed, for example with a Laravel Sanctum backend.

## Nuxt server routes (Nitro)

```js
// server/api/products/[id].get.js
import { z } from 'zod';

const Params = z.object({ id: z.coerce.number().int().positive() });

export default defineEventHandler(async (event) => {
  const { id } = await getValidatedRouterParams(event, Params.parse);   // 400 on failure
  const product = await useDb().product.findUnique({ where: { id } });   // server/utils/db.js (auto-imported)
  if (!product) throw createError({ statusCode: 404, statusMessage: 'Product not found' });
  return { id: product.id, name: product.name, price: product.price, stock: product.stock };
});
```

- Use file-method suffixes (`.get.js`, `.post.js`) for routing by HTTP method.
- Validate everything with `readValidatedBody`, `getValidatedQuery` and `getValidatedRouterParams`.
- Authenticate and authorize in each handler, or in server middleware plus an explicit check in sensitive handlers.
- Secrets live in `runtimeConfig` (server-only), overridden by `NUXT_*` env vars. Only `runtimeConfig.public` reaches the client.

## Security checklist

- Use `v-html` only with sanitized content (DOMPurify). Never pass user input to dynamic component names or `:href="javascript:..."`; validate URL schemes.
- Keep secrets out of `runtimeConfig.public`, `app.config` and client code.
- Validate input in server routes. Do not trust client-side validation alone.
- For cookie-based auth to a separate API, configure CSRF (Laravel Sanctum's `/sanctum/csrf-cookie` flow) and strict CORS.
- Add security headers through `routeRules` headers or the `nuxt-security` module if it is already used. Do not weaken an existing CSP.

## Performance checklist

- Lazy-load heavy components with the `Lazy` prefix (`<LazyChart v-if="show" />`) or `defineAsyncComponent`. Nuxt 3.16+ also supports delayed hydration (`hydrate-on-visible`).
- Use `routeRules` for prerendering, `swr` or `isr` on cacheable pages: `routeRules: { '/blog/**': { swr: 3600 } }`.
- Trim payloads with `pick` or `transform`. Avoid serializing large objects into the SSR payload.
- Use `<NuxtImg>` if `@nuxt/image` is installed, `v-memo` for large lists that rarely change, `v-once` for static content, and virtual scrolling for very long lists.
- Avoid deep watchers on large objects.

## Testing

- **Components**: Vitest + `@vue/test-utils` (or `@testing-library/vue`). Mount, interact and assert on rendered output and emitted events.
- **Nuxt-aware tests**: `@nuxt/test-utils` with `mountSuspended` and `mockNuxtImport` when components rely on auto-imports or `useFetch`.
- **E2E**: Playwright against `nuxt build && node .output/server/index.mjs`.

```js
// components/QuantityInput.test.js
import { mount } from '@vue/test-utils';
import { describe, it, expect } from 'vitest';
import QuantityInput from './QuantityInput.vue';

describe('QuantityInput', () => {
  it('clamps at max and emits limit-reached', async () => {
    const wrapper = mount(QuantityInput, {
      props: { label: 'Qty', max: 2, modelValue: 2, 'onUpdate:modelValue': (v) => wrapper.setProps({ modelValue: v }) },
    });
    await wrapper.get('[aria-label="Increase"]').trigger('click');

    expect(wrapper.props('modelValue')).toBe(2);
    expect(wrapper.emitted('limit-reached')?.[0]).toEqual(['max']);
  });
});
```

## Inertia (Laravel + Vue)

Pages live in `resources/js/Pages`, and props come from Laravel controllers, which validate and authorize (see `laravel`). Use `useForm` from `@inertiajs/vue3` (`form.post(url)`, `form.errors`, `form.processing`). Keep shared props minimal.

## Verification

```bash
npm run lint && npx vitest run && npm run build
npx nuxi typecheck   # only if the project opted into type-checking
```
