// @ts-check
import { defineConfig } from 'astro/config';
import react from '@astrojs/react';
import tailwindcss from '@tailwindcss/vite';

// The custom domain (0069). `base` is gone with it: pages live at the root
// now, and `public/CNAME` tells GitHub Pages which domain to answer for. The
// app links here from the paywall and Settings (`Legal.swift`), so this value
// and that file are the two places the domain lives.
export default defineConfig({
  site: 'https://impulsemirror.com',
  integrations: [react()],
  vite: {
    plugins: [tailwindcss()],
    build: { license: { fileName: 'licenses/browser-dependencies.md' } },
  },
});
