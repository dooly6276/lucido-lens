import './panel.css';
import { t, setUiLanguage, uiLanguage, browserUiLanguage, UI_LANGUAGES, type StringKey } from '../lib/i18n';
import { loadSettings, saveSettings, type Settings } from '../lib/settings';
import { decideRoute, type DeviceStatus, type ConsentReason } from '../lib/router';
import {
  TARGET_LANGUAGES, planDevice, downloadDeviceModel, explain,
  type ExplainInput, type ExplainOutcome, type RunMode,
} from '../lib/explain';
import { isConfigured, loadRuntimeConfig, type RuntimeConfig } from '../lib/firebase';
import { PENDING_KEY, fitWithin, type PendingRequest } from '../lib/messages';

const isExtension = typeof chrome !== 'undefined' && !!chrome.runtime?.id;
const app = document.getElementById('app')!;

let settings: Settings;
let cfg: RuntimeConfig;
let deviceText: DeviceStatus = 'no-api';
let deviceChain = false;
let view: 'main' | 'settings' = 'main';
let lastInput: ExplainInput | null = null;
let downloadProgress: number | null = null;
let busy = false;
/** Whether the current request runs as Nano (English) + on-device Translator. */
let requestChain = false;

/** Expose state for automated tests and the demo video. */
const debug = ((window as unknown as { __lucido: Record<string, unknown> }).__lucido = {} as Record<string, unknown>);

const esc = (s: string) =>
  s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);

function targetLang(): string {
  if (settings.target !== 'auto') return settings.target;
  const b = browserUiLanguage();
  return TARGET_LANGUAGES.some((l) => l.code === b) ? b : 'en';
}

/* ---------- rendering ---------- */

function deviceLabel(): { text: string; tone: 'ok' | 'warn' | 'muted' } {
  switch (deviceText) {
    case 'available': return { text: t('deviceReady'), tone: 'ok' };
    case 'downloadable': return { text: t('deviceDownloadable'), tone: 'warn' };
    case 'downloading': return { text: t('deviceDownloading'), tone: 'warn' };
    case 'unavailable': return { text: targetLang() === 'en' ? t('deviceUnavailable') : t('deviceUnsupportedLang'), tone: 'muted' };
    default: return { text: t('deviceNoApi'), tone: 'muted' };
  }
}

const gearIcon = `<svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true"><path fill="currentColor" d="M19.4 13a7.6 7.6 0 0 0 0-2l2-1.6-2-3.4-2.4 1a7 7 0 0 0-1.7-1L15 3.5h-4l-.4 2.5a7 7 0 0 0-1.7 1l-2.4-1-2 3.4L6.6 11a7.6 7.6 0 0 0 0 2l-2 1.6 2 3.4 2.4-1c.5.4 1.1.7 1.7 1l.3 2.5h4l.4-2.5c.6-.3 1.2-.6 1.7-1l2.4 1 2-3.4-2.1-1.6ZM13 15.5a3.5 3.5 0 1 1 0-7 3.5 3.5 0 0 1 0 7Z" transform="translate(-1 0)"/></svg>`;

const svg = (body: string, size = 20) =>
  `<svg viewBox="0 0 24 24" width="${size}" height="${size}" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${body}</svg>`;
const deviceIcon = (size?: number) => svg('<rect x="4" y="5" width="16" height="11" rx="1.5"/><path d="M2 19h20"/>', size);
const cloudIcon = (size?: number) => svg('<path d="M7 18h10.5a3.5 3.5 0 0 0 .4-7A6 6 0 0 0 6.3 9.6 4.2 4.2 0 0 0 7 18Z"/>', size);
const downloadIcon = (size?: number) => svg('<path d="M12 4v11m0 0-4-4m4 4 4-4M5 19h14"/>', size);

function render() {
  document.documentElement.lang = uiLanguage();
  app.innerHTML = `
    <header class="top">
      <h1><img src="/icons/icon32.png" alt="" width="22" height="22" />${esc(t('appName'))}</h1>
      ${view === 'main'
        ? `<button class="icon" id="open-settings" aria-label="${esc(t('settings'))}" title="${esc(t('settings'))}">${gearIcon}</button>`
        : `<button class="text" id="close-settings">${esc(t('back'))}</button>`}
    </header>
    ${view === 'main' ? mainView() : settingsView()}
  `;
  bind();
}

function statusBar(): string {
  const d = deviceLabel();
  const canDl = deviceText === 'downloadable' || deviceText === 'downloading';
  return `
    <section class="status" data-device="${deviceText}">
      <div class="status-row">
        <span class="status-text tone-${d.tone}">${canDl ? downloadIcon(18) : deviceIcon(18)}<span id="device-status">${esc(d.text)}</span></span>
        ${canDl && downloadProgress === null ? `<button class="small" id="download">${esc(t('download'))}</button>` : ''}
      </div>
      ${deviceChain && deviceText === 'available' ? `<p class="hint">${esc(t('chainHint'))}</p>` : ''}
      ${downloadProgress !== null ? `<progress max="1" value="${downloadProgress}"></progress>` : ''}
      ${canDl ? `<p class="hint">${esc(t('downloadHint'))}</p>` : ''}
    </section>`;
}

function mainView(): string {
  return `
    ${statusBar()}
    <section class="input">
      <textarea id="text" rows="4" placeholder="${esc(t('inputPlaceholder'))}" aria-label="${esc(t('inputPlaceholder'))}"></textarea>
      <div class="actions">
        <button class="primary" id="go">${esc(t('explain'))}</button>
        <label class="secondary file">${esc(t('chooseImage'))}<input type="file" id="file" accept="image/png,image/jpeg" hidden /></label>
      </div>
    </section>
    <section id="out" aria-live="polite">
      <div class="empty">
        <h2>${esc(t('emptyTitle'))}</h2>
        <p>${esc(t('emptyBody'))}</p>
      </div>
    </section>`;
}

function settingsView(): string {
  const opt = (v: string, label: string, sel: string) => `<option value="${v}"${v === sel ? ' selected' : ''}>${esc(label)}</option>`;
  const policy = (v: Settings['policy'], title: StringKey, desc: StringKey) => `
    <label class="choice">
      <input type="radio" name="policy" value="${v}"${settings.policy === v ? ' checked' : ''} />
      <span><strong>${esc(t(title))}</strong><small>${esc(t(desc))}</small></span>
    </label>`;
  return `
    <section class="settings">
      <label class="field"><span>${esc(t('setLanguage'))}</span>
        <select id="target">
          ${opt('auto', `${t('uiAuto')}`, settings.target)}
          ${TARGET_LANGUAGES.map((l) => opt(l.code, l.name, settings.target)).join('')}
        </select>
      </label>
      <fieldset class="field">
        <legend>${esc(t('setPrivacy'))}</legend>
        ${policy('device-only', 'privDevice', 'privDeviceDesc')}
        ${policy('ask', 'privAsk', 'privAskDesc')}
        ${policy('auto', 'privAuto', 'privAutoDesc')}
        ${settings.policy === 'ask' && settings.cloudAlwaysAllowed
          ? `<div class="note-row"><span>${esc(t('alwaysAllowedNote'))}</span><button class="small" id="reset-consent">${esc(t('resetConsent'))}</button></div>`
          : ''}
      </fieldset>
      <label class="field"><span>${esc(t('setUiLanguage'))}</span>
        <select id="ui-lang">
          ${opt('auto', t('uiAuto'), settings.uiLanguage)}
          ${UI_LANGUAGES.map((l) => opt(l.code, l.name, settings.uiLanguage)).join('')}
        </select>
      </label>
      <p class="about">${esc(t('about'))}</p>
      <p class="about">${esc(t('modelLine', { m: cfg.cloudModel }))}</p>
    </section>`;
}

function out(html: string) {
  const el = document.getElementById('out');
  if (el) el.innerHTML = html;
}

function originalBlock(input: ExplainInput): string {
  if (input.kind === 'image') {
    return `<details class="orig"><summary>${esc(t('imageInput'))}</summary><img alt="" src="data:${input.mimeType};base64,${input.base64}" /></details>`;
  }
  return `<details class="orig"><summary>${esc(t('original'))}</summary><p>${esc(input.text)}</p></details>`;
}

function renderWorking(mode: RunMode) {
  const label = mode === 'device' ? t('workingDevice') : mode === 'cloud' ? t('workingCloud') : t('working');
  out(`<div class="working" role="status"><span class="spinner" aria-hidden="true"></span>${esc(label)}</div>
    <div class="skeleton" aria-hidden="true"><span></span><span></span><span></span><span class="short"></span></div>`);
}

function renderResult(input: ExplainInput, o: ExplainOutcome, note?: string) {
  const onDevice = o.source === 'on_device';
  const secs = (o.ms / 1000).toFixed(1);
  debug.lastOutcome = o;
  out(`
    <article class="result" data-source="${o.source}">
      <div class="source ${onDevice ? 'is-device' : 'is-cloud'}">
        <span class="source-icon">${onDevice ? deviceIcon(22) : cloudIcon(22)}</span>
        <div>
          <strong id="source-label">${esc(onDevice ? t('sourceDevice') : t('sourceCloud'))}</strong>
          <small>${esc(onDevice ? t('sourceDeviceNote') : t('sourceCloudNote'))}</small>
          <span class="meta"><span>${esc(o.model)}</span><span>${esc(t('timing', { s: secs }))}</span></span>
        </div>
      </div>
      ${note ? `<p class="note">${esc(note)}</p>` : ''}
      ${o.result.translation ? `<section class="block"><h2>${esc(t('translation'))}</h2><p class="translation" lang="${targetLang()}">${esc(o.result.translation)}</p></section>` : ''}
      <section class="block"><h2>${esc(t('plain'))}</h2><p class="plain" lang="${targetLang()}">${esc(o.result.plain)}</p></section>
      ${o.result.terms.length
        ? `<section class="block"><h2>${esc(t('terms'))}</h2><dl class="terms" lang="${targetLang()}">${o.result.terms.map((x) => `<div><dt>${esc(x.term)}</dt><dd>${esc(x.meaning)}</dd></div>`).join('')}</dl></section>`
        : ''}
      ${originalBlock(input)}
      <div class="actions"><button class="secondary" id="copy">${esc(t('copy'))}</button></div>
    </article>`);
  document.getElementById('copy')?.addEventListener('click', async (e) => {
    const r = o.result;
    const txt = [r.translation, r.plain, ...r.terms.map((x) => `${x.term}: ${x.meaning}`)].filter(Boolean).join('\n\n');
    try { await navigator.clipboard.writeText(txt); (e.target as HTMLButtonElement).textContent = t('copied'); } catch { /* ignore */ }
  });
}

function consentReasonText(r: ConsentReason): string {
  return r === 'no-api' ? t('consentNoApi') : r === 'not-downloaded' ? t('consentNotDownloaded') : r === 'device-failed' ? t('consentDeviceFailed') : t('consentUnavailable');
}

function renderConsent(input: ExplainInput, reason: ConsentReason, canDownload: boolean) {
  const what = input.kind === 'text' ? t('consentWhatText', { n: input.text.length.toLocaleString() }) : t('consentWhatImage');
  out(`
    <div class="card consent" role="alertdialog" aria-labelledby="consent-title">
      <h2 id="consent-title">${cloudIcon(22)}<span>${esc(t('consentTitle'))}</span></h2>
      <p>${esc(consentReasonText(reason))}</p>
      <p>${esc(what)}</p>
      <div class="actions stack">
        <button class="primary" id="cloud-once">${esc(t('useCloudOnce'))}</button>
        <button class="secondary" id="cloud-always">${esc(t('alwaysAllow'))}</button>
        ${canDownload ? `<button class="secondary" id="dl-instead">${esc(t('downloadInstead'))}</button>` : ''}
        <button class="text" id="cloud-cancel">${esc(t('cancel'))}</button>
      </div>
      ${originalBlock(input)}
    </div>`);
  document.getElementById('cloud-once')!.onclick = () => void run(input, 'cloud');
  document.getElementById('cloud-always')!.onclick = async () => {
    settings.cloudAlwaysAllowed = true;
    await saveSettings(settings);
    void run(input, 'cloud');
  };
  document.getElementById('dl-instead')?.addEventListener('click', () => void startDownload());
  document.getElementById('cloud-cancel')!.onclick = () => out(`<p class="muted">${esc(t('canceled'))}</p>`);
}

function renderMessage(title: string, body: string, retry = false, download = false) {
  out(`
    <div class="card">
      <h2>${esc(title)}</h2><p>${esc(body)}</p>
      <div class="actions">
        ${retry ? `<button class="secondary" id="retry">${esc(t('errorRetry'))}</button>` : ''}
        ${download ? `<button class="primary" id="dl-msg">${esc(t('downloadInstead'))}</button>` : ''}
      </div>
    </div>`);
  document.getElementById('retry')?.addEventListener('click', () => lastInput && void handle(lastInput));
  document.getElementById('dl-msg')?.addEventListener('click', () => void startDownload());
}

function errorText(e: unknown): string {
  const msg = String((e as Error)?.message ?? e);
  if (/app.?check|appCheck|401|403/i.test(msg)) return t('errorAppCheck');
  if (/429|quota|RESOURCE_EXHAUSTED|overloaded|503/i.test(msg)) return t('errorQuota');
  if (/not configured/i.test(msg)) return t('errorConfig');
  return msg.slice(0, 300);
}

/* ---------- flow ---------- */

async function refreshDevice(withImage = false) {
  const plan = await planDevice(targetLang(), withImage);
  deviceText = plan.status;
  deviceChain = plan.chain;
  debug.device = deviceText;
  debug.chain = deviceChain;
  const el = document.getElementById('device-status');
  if (el && view === 'main') {
    const status = document.querySelector('.status');
    if (status) status.outerHTML = statusBar();
    bindStatus();
  }
}

async function startDownload() {
  downloadProgress = 0;
  render();
  try {
    await downloadDeviceModel(targetLang(), deviceChain, (f) => {
      downloadProgress = f;
      const p = document.querySelector('progress');
      if (p) p.value = f;
    });
  } catch { /* status refresh below shows the real state */ }
  downloadProgress = null;
  await refreshDevice();
  render();
  if (lastInput && deviceText === 'available') void handle(lastInput);
}

/** Entry point for every request: route it through the privacy policy. */
async function handle(input: ExplainInput) {
  lastInput = input;
  if (!isConfigured) return renderMessage(t('errorTitle'), t('errorConfig'));
  const plan = await planDevice(targetLang(), input.kind === 'image');
  const device = plan.status;
  requestChain = plan.chain;
  const route = decideRoute({ policy: settings.policy, device, cloudAlwaysAllowed: settings.cloudAlwaysAllowed });
  debug.lastRoute = route;
  switch (route.kind) {
    case 'device': return run(input, 'device');
    // The SDK's PREFER_ON_DEVICE would see the target language as unsupported and use the cloud.
    // When the on-device chain can serve it, keep it on the device.
    case 'hybrid-auto': return run(input, plan.chain && device === 'available' ? 'device' : 'hybrid-auto');
    case 'cloud': return run(input, 'cloud');
    case 'ask-consent': return renderConsent(input, route.reason, route.canDownload);
    case 'needs-download': return renderMessage(t('blockedTitle'), t('needsDownloadBody'), false, true);
    case 'blocked': return renderMessage(t('blockedTitle'), t('blockedBody'));
  }
}

async function run(input: ExplainInput, mode: RunMode) {
  if (busy) return;
  busy = true;
  renderWorking(mode);
  let note: string | undefined;
  if (input.kind === 'text' && input.text.length > cfg.maxInputChars) {
    input = { ...input, text: input.text.slice(0, cfg.maxInputChars) };
    note = t('errorTooLong', { n: cfg.maxInputChars.toLocaleString() });
  }
  try {
    const o = await explain(input, targetLang(), mode, cfg, mode === 'device' && requestChain);
    renderResult(input, o, note);
  } catch (e) {
    debug.lastError = String((e as Error)?.message ?? e);
    if (mode === 'device') {
      // On-device failed at runtime. Never fall back silently: route again.
      const route = decideRoute({ policy: settings.policy, device: deviceText, cloudAlwaysAllowed: settings.cloudAlwaysAllowed, deviceFailed: true });
      busy = false;
      if (route.kind === 'cloud') return run(input, 'cloud');
      if (route.kind === 'ask-consent') return renderConsent(input, route.reason, false);
      return renderMessage(t('errorTitle'), errorText(e), true);
    }
    renderMessage(t('errorTitle'), errorText(e), true);
  } finally {
    busy = false;
  }
}

async function fromPending(req: PendingRequest) {
  if (view !== 'main') { view = 'main'; render(); }
  if (req.kind === 'error') { debug.lastError = req.detail; return renderMessage(t('errorTitle'), t('errorCapture')); }
  if (req.kind === 'text') {
    const ta = document.getElementById('text') as HTMLTextAreaElement | null;
    if (ta) ta.value = req.text;
    document.querySelector('.input')?.classList.toggle('filled', !!req.text.trim());
    if (!req.text.trim()) return renderMessage(t('errorTitle'), t('errorNoText'));
    return handle({ kind: 'text', text: req.text.trim(), pageTitle: req.pageTitle });
  }
  const ta = document.getElementById('text') as HTMLTextAreaElement | null;
  if (ta) ta.value = '';
  const base64 = req.dataUrl.split(',')[1] ?? '';
  return handle({ kind: 'image', base64, mimeType: 'image/jpeg', pageTitle: req.pageTitle });
}

async function fileToJpegBase64(file: File, max: number): Promise<string> {
  const bmp = await createImageBitmap(file);
  const size = fitWithin(bmp.width, bmp.height, max);
  const c = document.createElement('canvas');
  c.width = size.w; c.height = size.h;
  const ctx = c.getContext('2d')!;
  ctx.fillStyle = '#fff'; ctx.fillRect(0, 0, size.w, size.h);
  ctx.drawImage(bmp, 0, 0, size.w, size.h);
  return c.toDataURL('image/jpeg', 0.9).split(',')[1];
}

/* ---------- events ---------- */

function bindStatus() {
  document.getElementById('download')?.addEventListener('click', () => void startDownload());
}

function bind() {
  document.getElementById('open-settings')?.addEventListener('click', () => { view = 'settings'; render(); });
  document.getElementById('close-settings')?.addEventListener('click', () => { view = 'main'; render(); void refreshDevice(); });
  bindStatus();
  document.getElementById('go')?.addEventListener('click', () => {
    const text = (document.getElementById('text') as HTMLTextAreaElement).value.trim();
    if (!text) return renderMessage(t('errorTitle'), t('errorNoText'));
    void handle({ kind: 'text', text });
  });
  document.getElementById('text')?.addEventListener('keydown', (e) => {
    if ((e as KeyboardEvent).key === 'Enter' && ((e as KeyboardEvent).metaKey || (e as KeyboardEvent).ctrlKey)) document.getElementById('go')?.click();
  });
  document.getElementById('file')?.addEventListener('change', async (e) => {
    const f = (e.target as HTMLInputElement).files?.[0];
    if (!f) return;
    (document.getElementById('text') as HTMLTextAreaElement).value = '';
    const base64 = await fileToJpegBase64(f, cfg.maxImagePx);
    void handle({ kind: 'image', base64, mimeType: 'image/jpeg' });
  });
  document.getElementById('target')?.addEventListener('change', async (e) => {
    settings.target = (e.target as HTMLSelectElement).value;
    await saveSettings(settings);
  });
  document.getElementById('ui-lang')?.addEventListener('change', async (e) => {
    settings.uiLanguage = (e.target as HTMLSelectElement).value;
    setUiLanguage(settings.uiLanguage);
    await saveSettings(settings);
    render();
  });
  document.querySelectorAll<HTMLInputElement>('input[name=policy]').forEach((r) =>
    r.addEventListener('change', async () => {
      settings.policy = r.value as Settings['policy'];
      await saveSettings(settings);
      render();
    }),
  );
  document.getElementById('reset-consent')?.addEventListener('click', async () => {
    settings.cloudAlwaysAllowed = false;
    await saveSettings(settings);
    render();
  });
}

async function init() {
  settings = await loadSettings();
  setUiLanguage(settings.uiLanguage);
  cfg = await loadRuntimeConfig().catch(() => ({ cloudModel: 'gemini-3.5-flash-lite', maxInputChars: 6000, maxImagePx: 1024 }));
  debug.cfg = cfg;
  render();
  await refreshDevice();
  debug.ready = true;

  if (isExtension && chrome.storage?.session) {
    const consume = async (req?: PendingRequest) => {
      if (!req) return;
      await chrome.storage.session.remove(PENDING_KEY);
      void fromPending(req);
    };
    const got = await chrome.storage.session.get(PENDING_KEY);
    void consume(got[PENDING_KEY] as PendingRequest | undefined);
    chrome.storage.session.onChanged.addListener((changes) => {
      const c = changes[PENDING_KEY];
      if (c?.newValue) void consume(c.newValue as PendingRequest);
    });
  }
  // Web demo: allow ?text=... for quick links and tests.
  const q = new URLSearchParams(location.search).get('text');
  if (!isExtension && q) {
    (document.getElementById('text') as HTMLTextAreaElement).value = q;
  }
}

void init();
