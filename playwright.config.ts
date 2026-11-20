import { defineConfig } from '@playwright/test';

// Headless only (default headless shell). The side panel page runs as a plain web page here;
// a fake window.LanguageModel stands in for Gemini Nano, which headless Chromium does not ship.
export default defineConfig({
  testDir: 'e2e',
  timeout: 60_000,
  workers: 1,
  reporter: [['list']],
  use: { baseURL: 'http://localhost:4178', viewport: { width: 400, height: 860 } },
  webServer: {
    command: 'npm run build && npm run preview:web',
    url: 'http://localhost:4178/panel.html',
    reuseExistingServer: false,
    timeout: 120_000,
  },
});
