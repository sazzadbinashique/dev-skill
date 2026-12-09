---
name: tailwind-css
description: Tailwind CSS (v3 and v4) styling and design-system work. Use when writing or refactoring Tailwind classes, building UI components with variants, configuring the theme or design tokens (tailwind.config.js or the v4 @theme CSS), dark mode, responsive layouts, custom utilities or variants, integrating Tailwind with Vite, Next.js, Nuxt or Laravel, or upgrading v3 to v4. Covers version detection, component extraction over @apply, safe dynamic classes, accessibility, and build performance.
---

# Tailwind CSS

Follow https://tailwindcss.com/docs for the **installed** major version. v3 and v4 configure differently.

## Step 0: Inspect

```bash
grep -E '"(tailwindcss|@tailwindcss/(vite|postcss|forms|typography)|prettier-plugin-tailwindcss|tailwind-merge|clsx|class-variance-authority)"' package.json
ls tailwind.config.* postcss.config.* 2>/dev/null
grep -rn '@import "tailwindcss"\|@tailwind base\|@theme\|@config' --include=*.css . 2>/dev/null | grep -v node_modules
```

| Signal | Version and setup |
|---|---|
| `@tailwind base; @tailwind components; @tailwind utilities;` and `tailwind.config.js` | **v3**: JS config with a `content` array |
| `@import "tailwindcss";` and `@theme { ... }` | **v4**: CSS-first config with automatic content detection |
| `@tailwindcss/vite` | v4 Vite plugin (Laravel, Vue, React and Nuxt on Vite) |
| `@tailwindcss/postcss` | v4 via PostCSS (Next.js) |
| `@config "./tailwind.config.js"` in CSS | v4 still loading a legacy JS config |

Edit tokens where they already live. Do not add a `tailwind.config.js` to a v4 CSS-first project, and do not move a v3 config into CSS unasked.

## Theme and design tokens

```css
/* v4: resources/css/app.css, app/globals.css, or assets/css/main.css */
@import "tailwindcss";

@source "../../vendor/some-package/**/*.blade.php";   /* only for paths auto-detection misses */

@theme {
  --font-sans: "Inter", ui-sans-serif, system-ui, sans-serif;
  --color-brand-50: oklch(0.97 0.02 250);
  --color-brand-500: oklch(0.60 0.18 250);
  --color-brand-600: oklch(0.52 0.18 250);
  --radius-card: 0.75rem;
}

/* Class-based dark mode (v4); the default follows prefers-color-scheme */
@custom-variant dark (&:where(.dark, .dark *));

/* Custom utility (v4 replacement for @layer utilities) */
@utility scrollbar-hidden {
  scrollbar-width: none;
  &::-webkit-scrollbar { display: none; }
}
```

```js
// v3: tailwind.config.js, extend, don't replace, the default theme
export default {
  content: ['./resources/**/*.{blade.php,js,vue,jsx}', './app/**/*.{js,jsx}', './components/**/*.{js,jsx,vue}'],
  darkMode: 'class',
  theme: {
    extend: {
      colors: { brand: { 50: '#eff6ff', 500: '#3b82f6', 600: '#2563eb' } },
    },
  },
};
```

- Use semantic token names (`brand`, `surface`, `danger`), not one-off hex values in markup. If you see `bg-[#3b82f6]` repeated, promote it to a token.
- Keep spacing and sizing on the scale. Use arbitrary values (`w-[37px]`) only for genuine one-offs.

## Component extraction (DRY without @apply soup)

The unit of reuse is a **framework component** (React, Vue, Blade or Livewire), not a CSS class. Use `@apply` sparingly, for third-party markup you cannot add classes to or for base element styles.

```jsx
// components/ui/Button.jsx (React). Variants as full, literal class strings so Tailwind can detect them.
const base =
  'inline-flex items-center justify-center gap-2 rounded-md font-medium transition-colors ' +
  'focus-visible:outline-2 focus-visible:outline-offset-2 disabled:pointer-events-none disabled:opacity-50';

const variants = {
  primary: 'bg-brand-600 text-white hover:bg-brand-500 focus-visible:outline-brand-600',
  secondary: 'bg-white text-gray-900 ring-1 ring-inset ring-gray-300 hover:bg-gray-50',
  danger: 'bg-red-600 text-white hover:bg-red-500 focus-visible:outline-red-600',
};

const sizes = { sm: 'h-8 px-3 text-sm', md: 'h-10 px-4 text-sm', lg: 'h-12 px-6 text-base' };

export function Button({ variant = 'primary', size = 'md', className = '', ...props }) {
  return <button className={`${base} ${variants[variant]} ${sizes[size]} ${className}`} {...props} />;
}
```

```vue
<!-- components/ui/AppButton.vue (Vue): same variant maps -->
<script setup>
const { variant = 'primary', size = 'md' } = defineProps({ variant: String, size: String });
const variants = { primary: 'bg-brand-600 text-white hover:bg-brand-500', secondary: 'bg-white text-gray-900 ring-1 ring-gray-300 hover:bg-gray-50' };
const sizes = { sm: 'h-8 px-3 text-sm', md: 'h-10 px-4 text-sm' };
</script>

<template>
  <button :class="['inline-flex items-center justify-center rounded-md font-medium focus-visible:outline-2 disabled:opacity-50', variants[variant], sizes[size]]">
    <slot />
  </button>
</template>
```

- Use `clsx` + `tailwind-merge` (or `cva`) **if the project already has them**. For a few variants, plain objects like these are enough.
- Without `tailwind-merge`, consumer `className` overrides can conflict (`px-4` and `px-2`). Document that, or add the package once overrides become common.

## Rules that prevent bugs

- **Never build class names dynamically**: `bg-${color}-500` is not detected, so it ships no CSS. Map to complete strings: `{ red: 'bg-red-500', green: 'bg-green-500' }[color]`.
- Avoid large `safelist`s (v3) or `@source inline()` lists (v4). They usually signal the problem above.
- Design mobile-first: unprefixed classes are mobile, then `sm:`, `md:`, `lg:` and so on override upward.
- Install `prettier-plugin-tailwindcss` for class ordering **only if** Prettier is in use and the team agrees. Do not hand-sort.
- In v4, some defaults changed from v3: border color defaults to `currentColor`, `ring` width defaults to 1px, and shadow, blur and radius scales were renamed (`shadow-sm` → `shadow-xs`, `rounded` → `rounded-sm`). Check before you copy v3 snippets into v4.

## Accessibility

- Every interactive element gets visible focus: `focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600`. Never use `outline-none` without a replacement.
- Check color contrast: body text needs at least 4.5:1, so `text-gray-500` on white is borderline for small text. Check `dark:` pairs too.
- Use `sr-only` for icon-only button labels and `motion-reduce:transition-none` or `motion-safe:` for animations.
- Touch targets need at least about 44×44 px (`min-h-11 min-w-11`) on mobile.
- Style states from ARIA or data attributes where possible (`aria-expanded:rotate-180`, `data-[state=open]:block`, `aria-[invalid=true]:border-red-500`) so visuals follow semantics.

## Upgrading v3 → v4 (only when asked)

1. Commit or branch first. Check browser support: v4 targets Safari 16.4+, Chrome 111+ and Firefox 128+.
2. Run `npx @tailwindcss/upgrade` and review **every** change in the diff.
3. Switch the build plugin to `@tailwindcss/vite` or `@tailwindcss/postcss`, and remove `autoprefixer` and `postcss-import` if they are now redundant.
4. Visually check key pages: borders, rings, shadows and radius are the usual regressions.

## Performance

- Tailwind generates only the classes it detects, so the CSS stays small. Large CSS output means safelists or overly broad `content` or `@source` globs.
- Self-host fonts (`next/font`, `@fontsource`, or local files with `font-display: swap`).
- Avoid heavy runtime class computation in hot render paths. Keep variant maps as module-level constants.

## Verification

Run the dev build and visually check the change at mobile (~375 px), tablet and desktop widths, in light and dark mode if supported, and with keyboard focus. Then run `npm run build` to confirm production CSS compiles.
