// End-to-end check of the built extension in real Google Chrome (headless, no window):
// loads dist/ as an unpacked extension over a CDP pipe, opens the side panel page as a tab,
// and runs real requests through Firebase AI Logic. Uses the profile in .nano-chrome-profile
// (where scripts/nano-chrome.mjs downloaded Gemini Nano).
// Usage: node scripts/ext-nano-check.mjs [target-language ...]
import { spawn } from 'node:child_process';
import { resolve } from 'node:path';
import { writeFileSync, mkdirSync } from 'node:fs';

const exe = process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const proc = spawn(exe, [
  '--headless=new', '--remote-debugging-pipe', '--enable-unsafe-extension-debugging',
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

try {
  const { id: extId } = await send('Extensions.loadUnpacked', { path: resolve('dist') });
  console.log('extension id', extId);
  const { targetId } = await send('Target.createTarget', { url: `chrome-extension://${extId}/panel.html` });
  const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
  const ev = async (expr) => {
    const r = await send('Runtime.evaluate', { expression: expr, awaitPromise: true, returnByValue: true }, sessionId);
    if (r.exceptionDetails) throw new Error(JSON.stringify(r.exceptionDetails).slice(0, 500));
    return r.result.value;
  };
  for (let i = 0; i < 40 && !(await ev('!!window.__lucido?.ready').catch(() => false)); i++) await sleep(500);
  const targets = process.argv.slice(2).length ? process.argv.slice(2) : ['en', 'ko'];
  const text = 'Die Kündigungsfrist beträgt drei Monate zum Monatsende. Die Kaution wird innerhalb von sechs Monaten nach Auszug zurückgezahlt.';
  const results = [];
  for (const target of targets) {
    await ev(`(async () => {
      const k = 'lucidoLensSettings';
      await chrome.storage.local.set({ [k]: { target: ${JSON.stringify(target)}, policy: '${process.env.CLOUD ? 'ask' : 'device-only'}', cloudAlwaysAllowed: ${!!process.env.CLOUD}, uiLanguage: 'en' } });
      location.reload();
    })()`).catch(() => {});
    await sleep(1500);
    for (let i = 0; i < 40 && !(await ev('!!window.__lucido?.ready').catch(() => false)); i++) await sleep(500);
    const status = await ev(`({ device: window.__lucido.device, chain: window.__lucido.chain, label: document.getElementById('device-status')?.textContent })`);
    // Hand a request to the panel the same way the service worker does.
    // CLOUD=1 hides the Prompt API so the request must go to the cloud (consent remembered).
    if (process.env.CLOUD) await ev('delete window.LanguageModel; true');
    if (process.env.IMAGE) {
      // A sign rendered on a canvas, handed over like a captured screen region.
      await ev(`(async () => {
        const c = document.createElement('canvas'); c.width = 560; c.height = 170;
        const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, 560, 170);
        g.fillStyle = '#000'; g.font = 'bold 44px sans-serif'; g.fillText('Ausgang gesperrt', 30, 75);
        g.font = '30px sans-serif'; g.fillText('Bitte Treppe B benutzen', 30, 130);
        await chrome.storage.session.set({ lucidoPending: { id: String(Date.now()), kind: 'image', dataUrl: c.toDataURL('image/jpeg', 0.9), pageTitle: 'Bahnhof' } });
      })()`);
    } else {
      await ev(`chrome.storage.session.set({ lucidoPending: { id: String(Date.now()), kind: 'text', text: ${JSON.stringify(text)}, pageTitle: 'Mietvertrag' } })`);
    }
    let state;
    for (let i = 0; i < 240; i++) {
      await sleep(1000);
      state = await ev(`({ outcome: window.__lucido.lastOutcome, err: window.__lucido.lastError, route: window.__lucido.lastRoute, out: document.getElementById('out')?.innerText.slice(0, 400) })`);
      if (state.outcome || state.err || /Not processed|went wrong/.test(state.out || '')) break;
    }
    results.push({ target, status, ...state });
    console.log(JSON.stringify({ target, status, route: state.route, source: state.outcome?.source, model: state.outcome?.model, ms: state.outcome?.ms, result: state.outcome?.result, err: state.err, out: state.outcome ? undefined : state.out }, null, 1));
    // Screenshot of the panel at side-panel width.
    await send('Emulation.setDeviceMetricsOverride', { width: 400, height: 900, deviceScaleFactor: 2, mobile: false }, sessionId);
    const shot = await send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: true }, sessionId);
    mkdirSync('test-results/shots', { recursive: true });
    writeFileSync(`test-results/shots/ext-${process.env.CLOUD ? 'cloud' : 'nano'}-${process.env.IMAGE ? 'image-' : ''}${target}.png`, Buffer.from(shot.data, 'base64'));
    await ev(`window.__lucido.lastOutcome = undefined; window.__lucido.lastError = undefined;`);
  }
  writeFileSync('test-results/ext-nano-results.json', JSON.stringify(results, null, 1));
} catch (e) {
  console.error('FAILED', e.message);
  process.exitCode = 1;
} finally {
  proc.kill();
}
