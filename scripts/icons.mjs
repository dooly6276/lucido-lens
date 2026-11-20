// Renders public/icons/icon*.png from an inline SVG with headless Chromium.
import { chromium } from '@playwright/test';
const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
  <rect x="4" y="4" width="120" height="120" rx="28" fill="#1a5fd0"/>
  <circle cx="58" cy="58" r="30" fill="none" stroke="#fff" stroke-width="12"/>
  <path d="M80 80 L104 104" stroke="#fff" stroke-width="14" stroke-linecap="round"/>
  <path d="M46 58h24" stroke="#fff" stroke-width="8" stroke-linecap="round"/>
</svg>`;
const browser = await chromium.launch();
const page = await browser.newPage();
for (const size of [16, 32, 48, 128]) {
  await page.setViewportSize({ width: size, height: size });
  await page.setContent(`<html><body style="margin:0;background:transparent">${svg.replace('<svg ', `<svg width="${size}" height="${size}" `)}</body></html>`);
  await page.screenshot({ path: `public/icons/icon${size}.png`, omitBackground: true });
}
await browser.close();
console.log('icons written');
