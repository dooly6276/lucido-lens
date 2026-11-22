import { chromium } from '@playwright/test';
const full = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128"><rect width="128" height="128" fill="#1a5fd0"/><circle cx="58" cy="58" r="30" fill="none" stroke="#fff" stroke-width="12"/><path d="M80 80 L104 104" stroke="#fff" stroke-width="14" stroke-linecap="round"/><path d="M46 58h24" stroke="#fff" stroke-width="8" stroke-linecap="round"/></svg>`;
const mac = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128"><rect x="12" y="12" width="104" height="104" rx="23" fill="#1a5fd0"/><g transform="translate(12.8 12.8) scale(0.8)"><circle cx="58" cy="58" r="30" fill="none" stroke="#fff" stroke-width="12"/><path d="M80 80 L104 104" stroke="#fff" stroke-width="14" stroke-linecap="round"/><path d="M46 58h24" stroke="#fff" stroke-width="8" stroke-linecap="round"/></g></svg>`;
const b = await chromium.launch(); const p = await b.newPage();
const out = process.argv[2];
async function shot(svg, size, name, transparent){ await p.setViewportSize({width:size,height:size}); await p.setContent(`<html><body style="margin:0;background:transparent">${svg.replace('<svg ', `<svg width="${size}" height="${size}" `)}</body></html>`); await p.screenshot({path:`${out}/${name}`, omitBackground: transparent}); }
await shot(full, 1024, 'ios-1024.png', false);
for (const s of [16,32,64,128,256,512,1024]) await shot(mac, s, `mac-${s}.png`, true);
await b.close();
