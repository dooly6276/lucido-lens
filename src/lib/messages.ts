/** A request handed from the service worker to the side panel through chrome.storage.session. */
export type PendingRequest =
  | { id: string; kind: 'text'; text: string; pageTitle?: string }
  | { id: string; kind: 'image'; dataUrl: string; pageTitle?: string }
  | { id: string; kind: 'error'; error: 'capture'; detail?: string };

export const PENDING_KEY = 'lucidoPending';

export interface Rect {
  x: number;
  y: number;
  w: number;
  h: number;
}

/**
 * Crop rectangle in screenshot pixels for a CSS-pixel rect on a page with the given
 * devicePixelRatio, clamped to the screenshot size.
 */
export function cropBox(rect: Rect, dpr: number, imgW: number, imgH: number): Rect {
  const x = Math.max(0, Math.floor(rect.x * dpr));
  const y = Math.max(0, Math.floor(rect.y * dpr));
  const right = Math.min(imgW, Math.ceil((rect.x + rect.w) * dpr));
  const bottom = Math.min(imgH, Math.ceil((rect.y + rect.h) * dpr));
  return { x, y, w: Math.max(0, right - x), h: Math.max(0, bottom - y) };
}

/** Scale (w, h) down so the longest side is at most max. Never scales up. */
export function fitWithin(w: number, h: number, max: number): { w: number; h: number } {
  const s = Math.min(1, max / Math.max(w, h));
  return { w: Math.max(1, Math.round(w * s)), h: Math.max(1, Math.round(h * s)) };
}
