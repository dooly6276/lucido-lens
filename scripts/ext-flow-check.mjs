// Drives the real extension flows in headless Google Chrome over a CDP pipe:
// toolbar action (opens the side panel, grants activeTab), selected text, and
// area capture with a simulated mouse drag, then waits for the side panel result.
// Needs: npm run build, Gemini Nano downloaded in .nano-chrome-profile (scripts/nano-chrome.mjs --download),
// and a static server for e2e/fixture on port 4179 (python3 -m http.server 4179 -d e2e/fixture).
import { spawn } from 'node:child_process';
import { resolve } from 'node:path';
import { writeFileSync, mkdirSync, readFileSync, cpSync, mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';

const exe = process.env.CHROME_PATH || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const proc = spawn(exe, [
  '--headless=new', '--remote-debugging-pipe', '--enable-unsafe-extension-debugging',
  `--user-data-dir=${resolve('.nano-chrome-profile')}`, '--no-first-run', '--no-default-browser-check', '--window-size=1280,900',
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
const evalIn = async (sessionId, expr) => {
  const r = await send('Runtime.evaluate', { expression: expr, awaitPromise: true, returnByValue: true }, sessionId);
  if (r.exceptionDetails) throw new Error(JSON.stringify(r.exceptionDetails).slice(0, 400));
  return r.result.value;
};
const attach = async (targetId) => (await send('Target.attachToTarget', { targetId, flatten: true })).sessionId;

// activeTab is granted by a real user gesture (menu, shortcut, toolbar). CDP cannot make one
// that counts, so the test copy adds <all_urls> (captureVisibleTab needs it when activeTab is absent).
const extDir = mkdtempSync(resolve(process.env.TMPDIR || tmpdir(), 'lucido-ext-'));
cpSync(resolve('dist'), extDir, { recursive: true });
const mf = JSON.parse(readFileSync(`${extDir}/manifest.json`, 'utf8'));
mf.host_permissions = ['<all_urls>'];
writeFileSync(`${extDir}/manifest.json`, JSON.stringify(mf));
process.env.EXT_DIR = extDir;

try {
  const { id: extId } = await send('Extensions.loadUnpacked', { path: resolve(process.env.EXT_DIR || 'dist') });
  await sleep(2500);
  const { targetInfos } = await send('Target.getTargets');
  const sws = targetInfos.filter((t) => t.type === 'service_worker' && t.url.includes(extId));
  if (!sws.length) throw new Error('service worker not found');
  let swS;
  for (const sw of sws.reverse()) {
    const s2 = await attach(sw.targetId);
    if (await evalIn(s2, 'typeof globalThis.__lucidoTest').catch(() => '') === 'object') { swS = s2; break; }
  }
  if (!swS) {
    const s2 = await attach(sws[0].targetId);
    const info = await evalIn(s2, `({ href: location.href, keys: Object.keys(globalThis).filter(k => k.startsWith('__')).join(','), cm: typeof chrome.contextMenus })`).catch((e) => e.message);
    throw new Error(`no service worker with test hook: ${JSON.stringify(info)} ${sws[0].url}`);
  }
  const { targetId: pageT } = await send('Target.createTarget', { url: 'http://localhost:4179/index.html' });
  const pageS = await attach(pageT);
  await sleep(1500);
  // Side panel page as a tab (headless has no side panel UI); it listens to the same storage.
  const { targetId: panelT } = await send('Target.createTarget', { url: `chrome-extension://${extId}/panel.html`, background: true });
  const panelS = await attach(panelT);
  for (let i = 0; i < 40 && !(await evalIn(panelS, '!!window.__lucido?.ready').catch(() => false)); i++) await sleep(500);
  await evalIn(panelS, `chrome.storage.local.set({ lucidoLensSettings: { target: 'en', policy: 'device-only', cloudAlwaysAllowed: false, uiLanguage: 'en' } }).then(() => location.reload())`).catch(() => {});
  await sleep(1500);
  for (let i = 0; i < 40 && !(await evalIn(panelS, '!!window.__lucido?.ready').catch(() => false)); i++) await sleep(500);
  await send('Target.activateTarget', { targetId: pageT });
  // Toolbar click grants activeTab for the page, like a user click.
  const all = (await send('Target.getTargets', { filter: [{}] })).targetInfos;
  const tabT = all.find((t) => t.type === 'tab' && t.url.startsWith('http://localhost:4179'));
  try { await send('Extensions.triggerAction', { id: extId, targetId: tabT?.targetId ?? pageT }); } catch (e) { console.log('triggerAction:', e.message); }
  // Without the "tabs" permission, URL filters do not match; the fixture is the active tab.
  await sleep(500);
  const tabs = await evalIn(swS, `chrome.tabs.query({}).then((ts) => ts.map((t) => ({ id: t.id, active: t.active, title: t.title, url: t.url })))`);
  console.log('tabs', JSON.stringify(tabs));
  // activeTab exposes the title of the granted tab only.
  const tabId = (tabs.find((t) => t.title === 'Mietvertrag Beispiel') ?? tabs.find((t) => t.active))?.id;
  console.log('tabId', tabId, 'tab target', !!tabT);

  const waitResult = async (label) => {
    let st;
    for (let i = 0; i < 180; i++) {
      await sleep(1000);
      st = await evalIn(panelS, `({ o: window.__lucido.lastOutcome, err: window.__lucido.lastError, out: document.getElementById('out')?.innerText.slice(0, 300) })`);
      if (st.o || st.err || /went wrong|Not processed/.test(st.out || '')) break;
    }
    console.log(label, JSON.stringify({ source: st.o?.source, model: st.o?.model, ms: st.o?.ms, translation: st.o?.result?.translation, plain: st.o?.result?.plain?.slice(0, 160), err: st.err, out: st.o ? undefined : st.out }));
    await send('Emulation.setDeviceMetricsOverride', { width: 400, height: 900, deviceScaleFactor: 2, mobile: false }, panelS);
    const shot = await send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: true }, panelS);
    mkdirSync('test-results/shots', { recursive: true });
    writeFileSync(`test-results/shots/flow-${label}.png`, Buffer.from(shot.data, 'base64'));
    await evalIn(panelS, 'window.__lucido.lastOutcome = undefined; window.__lucido.lastError = undefined; true');
    return st;
  };

  // 1) Selected text, as the context menu does.
  await evalIn(pageS, `(() => { const r = document.createRange(); r.selectNodeContents(document.getElementById('clause')); getSelection().removeAllRanges(); getSelection().addRange(r); return true; })()`);
  await evalIn(swS, `globalThis.__lucidoTest.handleSelection(${tabId}, 'fallback', 'Mietvertrag Beispiel').then(() => true)`);
  const textRes = await waitResult('text');

  // 2) Area capture: start the overlay, then drag over the sign with real mouse events.
  const areaP = evalIn(swS, `chrome.tabs.get(${tabId}).then((t) => globalThis.__lucidoTest.handleArea(${tabId}, t.windowId, 'Mietvertrag Beispiel')).then(() => 'done')`);
  await sleep(1200);
  const box = await evalIn(pageS, `(() => { const b = document.getElementById('sign').getBoundingClientRect(); return { x: b.left, y: b.top, w: b.width, h: b.height, overlay: !!document.getElementById('__lucido_lens_overlay__') }; })()`);
  console.log('sign box', JSON.stringify(box));
  const m = (type, x, y) => send('Input.dispatchMouseEvent', { type, x, y, button: 'left', buttons: type === 'mouseReleased' ? 0 : 1, clickCount: 1 }, pageS);
  await m('mousePressed', box.x - 4, box.y - 4);
  for (let k = 1; k <= 5; k++) await m('mouseMoved', box.x - 4 + (box.w + 8) * k / 5, box.y - 4 + (box.h + 8) * k / 5);
  await m('mouseReleased', box.x + box.w + 4, box.y + box.h + 4);
  console.log('area handler', await areaP);
  const imgRes = await waitResult('area');
  const ok = textRes.o?.source === 'on_device' && imgRes.o?.source === 'on_device';
  console.log(ok ? 'FLOW OK' : 'FLOW NOT OK');
  if (!ok) process.exitCode = 1;
} catch (e) {
  console.error('FAILED', e.message);
  process.exitCode = 1;
} finally {
  proc.kill();
}
