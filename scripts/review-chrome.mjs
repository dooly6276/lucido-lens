// Opens a normal Google Chrome window for a hands-on review: the profile in .nano-chrome-profile
// (Gemini Nano already downloaded by scripts/nano-chrome.mjs) with dist/ loaded as an unpacked
// extension over a CDP pipe. Settings are reset to the defaults. Chrome closes when this script
// stops, so run it in the background and quit Chrome to end it.
// Usage: node scripts/review-chrome.mjs [url ...]
import { spawn } from 'node:child_process';
import { resolve } from 'node:path';

const exe = process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const proc = spawn(exe, [
  '--remote-debugging-pipe', '--enable-unsafe-extension-debugging',
  `--user-data-dir=${resolve('.nano-chrome-profile')}`, '--no-first-run', '--no-default-browser-check',
  '--enable-features=OptimizationGuideOnDeviceModel:BypassPerfRequirement/true,PromptAPIForGeminiNano,PromptAPIForGeminiNanoMultimodalInput',
  'about:blank',
], { stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] });
const out = proc.stdio[3], inp = proc.stdio[4];
let nextId = 1, buf = '';
const waiting = new Map();
inp.on('data', (d) => {
  buf += d.toString();
  let i;
  while ((i = buf.indexOf('\0')) >= 0) {
    const msg = JSON.parse(buf.slice(0, i)); buf = buf.slice(i + 1);
    if (msg.id && waiting.has(msg.id)) { const w = waiting.get(msg.id); waiting.delete(msg.id); msg.error ? w.rej(new Error(JSON.stringify(msg.error))) : w.res(msg.result); }
  }
});
const send = (method, params = {}, sessionId) => new Promise((res, rej) => {
  const id = nextId++; waiting.set(id, { res, rej });
  out.write(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }) + '\0');
});
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
proc.on('exit', () => { console.log('chrome closed'); process.exit(0); });

const { id: extId } = await send('Extensions.loadUnpacked', { path: resolve('dist') });
console.log('extension id', extId);
// Reset settings so the review starts from the defaults a new user gets.
const { targetId } = await send('Target.createTarget', { url: `chrome-extension://${extId}/panel.html` });
const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
await sleep(1500);
await send('Runtime.evaluate', { expression: 'chrome.storage.local.clear().then(() => true)', awaitPromise: true }, sessionId);
await send('Target.closeTarget', { targetId });
const urls = process.argv.slice(2);
for (const url of urls) await send('Target.createTarget', { url });
const { targetInfos } = await send('Target.getTargets');
for (const t of targetInfos) if (t.type === 'page' && t.url === 'about:blank') await send('Target.closeTarget', { targetId: t.targetId });
console.log('ready');
