// Launches Google Chrome headless (new headless, no window) with its own profile,
// connects over CDP and probes / downloads Gemini Nano. Usage: node scripts/nano-chrome.mjs [--download]
import { chromium } from '@playwright/test';
import { spawn } from 'node:child_process';
const exe = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const port = 9333;
const proc = spawn(exe, [
  '--headless=new', `--remote-debugging-port=${port}`, `--user-data-dir=${process.cwd()}/.nano-chrome-profile`,
  '--no-first-run', '--no-default-browser-check',
  '--enable-features=OptimizationGuideOnDeviceModel:BypassPerfRequirement/true,PromptAPIForGeminiNano,PromptAPIForGeminiNanoMultimodalInput',
  'about:blank',
], { stdio: 'ignore' });
console.log('chrome pid', proc.pid);
for (let i = 0; i < 40; i++) { try { await fetch(`http://127.0.0.1:${port}/json/version`); break; } catch { await new Promise((r) => setTimeout(r, 500)); } }
const browser = await chromium.connectOverCDP(`http://127.0.0.1:${port}`);
const ctx = browser.contexts()[0];
const page = await ctx.newPage();
await page.goto('http://localhost:4178/panel.html');
const avail = () => page.evaluate(async () => {
  const LM = window.LanguageModel; if (!LM) return { api: false };
  const o = (l, img) => ({ expectedInputs: img ? [{ type: 'text', languages: ['en'] }, { type: 'image' }] : [{ type: 'text', languages: ['en', l] }], expectedOutputs: [{ type: 'text', languages: [l] }] });
  const T = window.Translator;
  return { en: await LM.availability(o('en')), ko: await LM.availability(o('ko')), ja: await LM.availability(o('ja')), img: await LM.availability(o('en', true)),
    tr_ko: T ? await T.availability({ sourceLanguage: 'en', targetLanguage: 'ko' }) : 'no-api' };
});
console.log(JSON.stringify(await avail()));
if (process.argv.includes('--download')) {
  await page.evaluate(() => {
    const b = document.createElement('button'); b.id = '__dl'; b.textContent = 'dl'; document.body.prepend(b);
    window.__dl = { progress: 0, done: false, err: null };
    b.onclick = () => window.LanguageModel.create({
      expectedInputs: [{ type: 'text', languages: ['en'] }], expectedOutputs: [{ type: 'text', languages: ['en'] }],
      monitor(m) { m.addEventListener('downloadprogress', (e) => { window.__dl.progress = e.loaded; }); },
    }).then(async (s) => {
      window.__dl.answer = await s.prompt('Say hello in five words.');
      const tr = await window.Translator?.create({ sourceLanguage: 'en', targetLanguage: 'ko' });
      window.__dl.tr = tr ? await tr.translate('The notice period is three months.') : 'no translator';
      window.__dl.done = true;
    })
      .catch((e) => { window.__dl.err = String(e); });
  });
  await page.click('#__dl');
  const t0 = Date.now();
  while (Date.now() - t0 < 45 * 60 * 1000) {
    const s = await page.evaluate(() => window.__dl);
    console.log(new Date().toISOString(), JSON.stringify(s));
    if (s.done || s.err) break;
    await new Promise((r) => setTimeout(r, 30000));
  }
  console.log(JSON.stringify(await avail()));
}
await browser.close().catch(() => {});
proc.kill();
