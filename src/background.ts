/// <reference types="chrome" />
import { PENDING_KEY, cropBox, fitWithin, type PendingRequest, type Rect } from './lib/messages';

/**
 * Service worker. It never calls an AI model. It only collects what the user
 * picked (selected text, an image on the page, or a screen region) and hands it
 * to the side panel, where the privacy router decides where it may run.
 */

const MENU_TEXT = 'lucido-text';
const MENU_IMAGE = 'lucido-image';
const MENU_AREA = 'lucido-area';
const MAX_IMAGE_PX = 1024;

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({ id: MENU_TEXT, title: chrome.i18n.getMessage('menuText'), contexts: ['selection'] });
    chrome.contextMenus.create({ id: MENU_IMAGE, title: chrome.i18n.getMessage('menuImage'), contexts: ['image'] });
    chrome.contextMenus.create({ id: MENU_AREA, title: chrome.i18n.getMessage('menuArea'), contexts: ['page', 'frame'] });
  });
  chrome.sidePanel.setPanelBehavior({ openPanelOnActionClick: true }).catch(() => {});
});

const newId = () => `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;

async function hand(req: PendingRequest) {
  await chrome.storage.session.set({ [PENDING_KEY]: req });
}

chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (!tab?.id || tab.windowId === undefined) return;
  // sidePanel.open must run synchronously inside the user gesture.
  chrome.sidePanel.open({ windowId: tab.windowId }).catch(() => {});
  const tabId = tab.id;
  const windowId = tab.windowId;
  const pageTitle = tab.title;
  if (info.menuItemId === MENU_TEXT) void handleSelection(tabId, info.selectionText ?? '', pageTitle);
  else if (info.menuItemId === MENU_IMAGE) void handleImage(tabId, windowId, info.srcUrl ?? '', pageTitle);
  else if (info.menuItemId === MENU_AREA) void handleArea(tabId, windowId, pageTitle);
});

chrome.commands.onCommand.addListener((command, tab) => {
  if (command !== 'explain-area' || !tab?.id || tab.windowId === undefined) return;
  chrome.sidePanel.open({ windowId: tab.windowId }).catch(() => {});
  void handleArea(tab.id, tab.windowId, tab.title);
});

/** The side panel can also ask for an area selection on the active tab. */
chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (msg?.type === 'select-area') {
    chrome.tabs.query({ active: true, lastFocusedWindow: true }).then(([tab]) => {
      if (tab?.id && tab.windowId !== undefined) void handleArea(tab.id, tab.windowId, tab.title);
      sendResponse({ ok: !!tab });
    });
    return true;
  }
  return false;
});

async function handleSelection(tabId: number, fallback: string, pageTitle?: string) {
  let text = fallback;
  try {
    // info.selectionText loses line breaks; read the live selection when we can.
    const [res] = await chrome.scripting.executeScript({
      target: { tabId },
      func: () => String(getSelection() ?? ''),
    });
    if (typeof res?.result === 'string' && res.result.trim()) text = res.result;
  } catch {
    /* restricted page: keep the context menu text */
  }
  await hand({ id: newId(), kind: 'text', text, pageTitle });
}

async function handleImage(tabId: number, windowId: number, srcUrl: string, pageTitle?: string) {
  try {
    const [res] = await chrome.scripting.executeScript({
      target: { tabId },
      args: [srcUrl],
      func: async (src: string) => {
        const img = Array.from(document.images).find((i) => i.currentSrc === src || i.src === src);
        if (!img) return null;
        img.scrollIntoView({ block: 'center', inline: 'center' });
        await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
        const b = img.getBoundingClientRect();
        return { rect: { x: b.left, y: b.top, w: b.width, h: b.height }, dpr: devicePixelRatio };
      },
    });
    const found = res?.result as { rect: Rect; dpr: number } | null;
    if (!found) throw new Error('image not found');
    await captureAndHand(windowId, found.rect, found.dpr, pageTitle);
  } catch {
    await hand({ id: newId(), kind: 'error', error: 'capture' });
  }
}

async function handleArea(tabId: number, windowId: number, pageTitle?: string) {
  try {
    const [res] = await chrome.scripting.executeScript({ target: { tabId }, func: selectAreaOnPage });
    const picked = res?.result as { rect: Rect; dpr: number } | null;
    if (!picked) return; // user pressed Escape
    await captureAndHand(windowId, picked.rect, picked.dpr, pageTitle);
  } catch {
    await hand({ id: newId(), kind: 'error', error: 'capture' });
  }
}

async function captureAndHand(windowId: number, rect: Rect, dpr: number, pageTitle?: string) {
  const shot = await chrome.tabs.captureVisibleTab(windowId, { format: 'png' });
  const blob = await (await fetch(shot)).blob();
  const full = await createImageBitmap(blob);
  const box = cropBox(rect, dpr, full.width, full.height);
  if (box.w < 4 || box.h < 4) throw new Error('empty area');
  const size = fitWithin(box.w, box.h, MAX_IMAGE_PX);
  const canvas = new OffscreenCanvas(size.w, size.h);
  const ctx = canvas.getContext('2d')!;
  ctx.fillStyle = '#fff';
  ctx.fillRect(0, 0, size.w, size.h);
  ctx.drawImage(full, box.x, box.y, box.w, box.h, 0, 0, size.w, size.h);
  full.close();
  const out = await canvas.convertToBlob({ type: 'image/jpeg', quality: 0.9 });
  const dataUrl = `data:image/jpeg;base64,${toBase64(new Uint8Array(await out.arrayBuffer()))}`;
  await hand({ id: newId(), kind: 'image', dataUrl, pageTitle });
}

function toBase64(bytes: Uint8Array): string {
  let s = '';
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(s);
}

/**
 * Injected into the page. Draws a crosshair overlay, lets the user drag a box,
 * removes the overlay and resolves with the box in CSS pixels. Self-contained:
 * chrome.scripting serializes this function, so it cannot use outer variables.
 */
function selectAreaOnPage(): Promise<{ rect: { x: number; y: number; w: number; h: number }; dpr: number } | null> {
  return new Promise((resolve) => {
    const prev = document.getElementById('__lucido_lens_overlay__');
    if (prev) prev.remove();
    const host = document.createElement('div');
    host.id = '__lucido_lens_overlay__';
    host.style.cssText = 'position:fixed;inset:0;z-index:2147483647;cursor:crosshair;';
    const shadow = host.attachShadow({ mode: 'closed' });
    shadow.innerHTML = `
      <style>
        .dim{position:fixed;inset:0;background:rgba(0,0,0,.28)}
        .box{position:fixed;border:2px solid #1a73e8;background:rgba(255,255,255,.08);box-shadow:0 0 0 9999px rgba(0,0,0,.28);display:none}
        .tip{position:fixed;left:50%;top:16px;transform:translateX(-50%);background:#202124;color:#fff;font:500 14px/1.4 system-ui,sans-serif;padding:10px 14px;border-radius:8px}
      </style>
      <div class="dim"></div><div class="box"></div>
      <div class="tip">${navigator.language.startsWith('ko') ? '번역할 영역을 드래그해 주세요. Esc 키를 누르면 취소됩니다.' : 'Drag to select the area to translate. Press Esc to cancel.'}</div>`;
    const dim = shadow.querySelector('.dim') as HTMLElement;
    const box = shadow.querySelector('.box') as HTMLElement;
    const tip = shadow.querySelector('.tip') as HTMLElement;
    let sx = 0, sy = 0, dragging = false;
    const cleanup = (value: { rect: { x: number; y: number; w: number; h: number }; dpr: number } | null) => {
      window.removeEventListener('keydown', onKey, true);
      host.remove();
      // Wait for the overlay to disappear from the next frame before the screenshot.
      requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(() => resolve(value), 30)));
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') { e.preventDefault(); cleanup(null); }
    };
    host.addEventListener('mousedown', (e) => {
      e.preventDefault();
      dragging = true; sx = e.clientX; sy = e.clientY;
      dim.style.display = 'none'; tip.style.display = 'none'; box.style.display = 'block';
      Object.assign(box.style, { left: `${sx}px`, top: `${sy}px`, width: '0px', height: '0px' });
    });
    host.addEventListener('mousemove', (e) => {
      if (!dragging) return;
      const x = Math.min(sx, e.clientX), y = Math.min(sy, e.clientY);
      Object.assign(box.style, { left: `${x}px`, top: `${y}px`, width: `${Math.abs(e.clientX - sx)}px`, height: `${Math.abs(e.clientY - sy)}px` });
    });
    host.addEventListener('mouseup', (e) => {
      if (!dragging) return;
      dragging = false;
      const x = Math.min(sx, e.clientX), y = Math.min(sy, e.clientY);
      const w = Math.abs(e.clientX - sx), h = Math.abs(e.clientY - sy);
      if (w < 8 || h < 8) { cleanup(null); return; }
      cleanup({ rect: { x, y, w, h }, dpr: devicePixelRatio });
    });
    window.addEventListener('keydown', onKey, true);
    document.documentElement.appendChild(host);
  });
}
