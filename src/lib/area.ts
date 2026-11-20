/**
 * Injected into the page. Draws a crosshair overlay, lets the user drag a box,
 * removes the overlay and resolves with the box in CSS pixels. Self-contained:
 * chrome.scripting serializes this function, so it cannot use outer variables.
 */
export function selectAreaOnPage(): Promise<{ rect: { x: number; y: number; w: number; h: number }; dpr: number } | null> {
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
