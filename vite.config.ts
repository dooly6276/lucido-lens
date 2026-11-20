import { defineConfig } from 'vite';

// Builds the side panel page. The same page also runs as a plain web app
// (no chrome.* APIs) for the web demo and for Playwright tests.
export default defineConfig({
  base: './',
  publicDir: 'public',
  build: {
    outDir: process.env.OUT_DIR || 'dist',
    emptyOutDir: true,
    target: 'chrome138',
    rollupOptions: { input: { panel: 'panel.html' } },
  },
});
