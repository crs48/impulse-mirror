// @ts-check
import { defineConfig } from 'astro/config';
import react from '@astrojs/react';
import tailwindcss from '@tailwindcss/vite';

// Project page → served under /attention-mirror/. Remove `base` if a custom
// domain is added later. (0010)
export default defineConfig({
  site: 'https://crs48.github.io',
  base: '/attention-mirror',
  integrations: [react()],
  vite: { plugins: [tailwindcss()] },
});
