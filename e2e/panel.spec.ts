import { test, expect, type Page } from '@playwright/test';

const AI_HOST = /firebasevertexai\.googleapis\.com|generativelanguage\.googleapis\.com/;
const SHOTS = process.env.SHOTS_DIR || 'test-results/shots';

/** Fake Chrome Prompt API. `mode` controls availability; prompt() returns a fixed JSON answer. */
function fakeNano(page: Page, availability: string, opts: { fail?: boolean } = {}) {
  return page.addInitScript(
    ({ availability, fail }) => {
      const calls: unknown[] = [];
      (window as any).__nanoCalls = calls;
      (window as any).LanguageModel = {
        availability: async () => availability,
        create: async (o: unknown) => ({
          prompt: async (msgs: unknown) => {
            calls.push({ o, msgs });
            if (fail) throw new Error('fake on-device failure');
            return JSON.stringify({
              detectedLanguage: 'German',
              translation: 'The notice period is three months.',
              plain: 'You must tell them three months before you want to end the contract.',
              terms: [{ term: 'Kündigungsfrist', meaning: 'notice period' }],
            });
          },
          destroy() {},
        }),
      };
    },
    { availability, fail: !!opts.fail },
  );
}

async function open(page: Page, settings?: Record<string, unknown>) {
  if (settings) {
    await page.addInitScript((s) => localStorage.setItem('lucidoLensSettings', JSON.stringify(s)), settings);
  }
  await page.goto('/panel.html');
  await page.waitForFunction(() => (window as any).__lucido?.ready === true);
}

function countAiRequests(page: Page) {
  const box = { n: 0 };
  page.on('request', (r) => { if (AI_HOST.test(r.url())) box.n++; });
  return box;
}

const SAMPLE = 'Die Kündigungsfrist beträgt drei Monate zum Monatsende.';

test('no Prompt API: ask policy shows consent and cancel sends nothing', async ({ page }) => {
  const ai = countAiRequests(page);
  await page.addInitScript(() => { delete (window as any).LanguageModel; });
  await open(page, { target: 'en', policy: 'ask', uiLanguage: 'en' });
  await expect(page.locator('#device-status')).toHaveText('On-device AI not supported in this browser');
  await page.fill('#text', SAMPLE);
  await page.click('#go');
  await expect(page.getByRole('alertdialog')).toContainText('Use the cloud for this request?');
  await expect(page.getByRole('alertdialog')).toContainText(`(${SAMPLE.length} characters)`);
  await page.screenshot({ path: `${SHOTS}/consent-en.png`, fullPage: true });
  await page.click('#cloud-cancel');
  await expect(page.locator('#out')).toContainText('Nothing was sent');
  expect(ai.n).toBe(0);
});

test('on-device ready: runs on Gemini Nano through Firebase AI Logic, no network AI call', async ({ page }) => {
  const ai = countAiRequests(page);
  await fakeNano(page, 'available');
  await open(page, { target: 'en', policy: 'ask', uiLanguage: 'en' });
  await expect(page.locator('#device-status')).toHaveText('On-device AI ready');
  await page.fill('#text', SAMPLE);
  await page.click('#go');
  await expect(page.locator('#source-label')).toHaveText('Processed on this device');
  await expect(page.locator('.translation')).toHaveText('The notice period is three months.');
  await expect(page.locator('.terms dt')).toHaveText('Kündigungsfrist');
  const calls = await page.evaluate(() => (window as any).__nanoCalls.length);
  expect(calls).toBe(1);
  expect(ai.n).toBe(0);
  await page.screenshot({ path: `${SHOTS}/result-device-en.png`, fullPage: true });
});

test('device-only with no on-device model: blocked, never calls the cloud', async ({ page }) => {
  const ai = countAiRequests(page);
  await page.addInitScript(() => { delete (window as any).LanguageModel; });
  await open(page, { target: 'en', policy: 'device-only', uiLanguage: 'en' });
  await page.fill('#text', SAMPLE);
  await page.click('#go');
  await expect(page.locator('#out')).toContainText('Not processed');
  expect(ai.n).toBe(0);
});

test('device-only with downloadable model offers the download', async ({ page }) => {
  await fakeNano(page, 'downloadable');
  await open(page, { target: 'en', policy: 'device-only', uiLanguage: 'en' });
  await expect(page.locator('#device-status')).toHaveText('On-device AI not downloaded');
  await expect(page.locator('#download')).toBeVisible();
  await page.fill('#text', SAMPLE);
  await page.click('#go');
  await expect(page.locator('#dl-msg')).toBeVisible();
});

test('on-device failure in ask mode asks before using the cloud', async ({ page }) => {
  const ai = countAiRequests(page);
  await fakeNano(page, 'available', { fail: true });
  await open(page, { target: 'en', policy: 'ask', uiLanguage: 'en' });
  await page.fill('#text', SAMPLE);
  await page.click('#go');
  await expect(page.getByRole('alertdialog')).toContainText('On-device AI could not complete this request.');
  expect(ai.n).toBe(0);
});

test('settings: Korean UI and privacy modes render', async ({ page }) => {
  await open(page, { target: 'ko', policy: 'ask', uiLanguage: 'ko' });
  await page.click('#open-settings');
  await expect(page.locator('legend')).toHaveText('개인정보 보호 모드');
  await page.screenshot({ path: `${SHOTS}/settings-ko.png`, fullPage: true });
  await page.click('#close-settings');
  await page.fill('#text', SAMPLE);
  await page.click('#go');
  await expect(page.getByRole('alertdialog')).toContainText('이 요청에 클라우드를 사용하시겠습니까?');
  await page.screenshot({ path: `${SHOTS}/consent-ko.png`, fullPage: true });
});

// Real cloud call through Firebase AI Logic + App Check debug token. Needs .env.local and network.
test('cloud once: real Gemini call through Firebase AI Logic', async ({ page }) => {
  test.skip(!!process.env.SKIP_CLOUD, 'SKIP_CLOUD set');
  await open(page, { target: 'ko', policy: 'ask', uiLanguage: 'ko' });
  await page.fill('#text', SAMPLE);
  await page.click('#go');
  await page.click('#cloud-once');
  await expect(page.locator('#source-label')).toHaveText('클라우드에서 처리됨', { timeout: 45_000 });
  const o = await page.evaluate(() => (window as any).__lucido.lastOutcome);
  expect(o.source).toBe('in_cloud');
  expect(o.result.translation.length).toBeGreaterThan(5);
  await page.screenshot({ path: `${SHOTS}/result-cloud-ko.png`, fullPage: true });
  console.log('CLOUD RESULT', JSON.stringify(o));
});

test('image input goes through the same router (cloud, real call)', async ({ page }) => {
  test.skip(!!process.env.SKIP_CLOUD, 'SKIP_CLOUD set');
  await open(page, { target: 'en', policy: 'ask', uiLanguage: 'en', cloudAlwaysAllowed: true });
  // Render a small sign as PNG in the page and feed it to the file input.
  const png = await page.evaluate(async () => {
    const c = document.createElement('canvas'); c.width = 520; c.height = 160;
    const g = c.getContext('2d')!; g.fillStyle = '#fff'; g.fillRect(0, 0, 520, 160);
    g.fillStyle = '#000'; g.font = 'bold 40px sans-serif'; g.fillText('Ausgang gesperrt', 30, 70);
    g.font = '28px sans-serif'; g.fillText('Bitte Treppe B benutzen', 30, 120);
    return c.toDataURL('image/png').split(',')[1];
  });
  await page.setInputFiles('#file', { name: 'sign.png', mimeType: 'image/png', buffer: Buffer.from(png, 'base64') });
  await expect(page.locator('#source-label')).toHaveText('Processed in the cloud', { timeout: 45_000 });
  const o = await page.evaluate(() => (window as any).__lucido.lastOutcome);
  console.log('IMAGE RESULT', JSON.stringify(o));
  expect((o.result.translation + o.result.plain).toLowerCase()).toMatch(/exit|stair/);
  await page.screenshot({ path: `${SHOTS}/result-image-en.png`, fullPage: true });
});

test('Korean target: Nano (English) + on-device Translator chain stays on the device', async ({ page }) => {
  const ai = countAiRequests(page);
  await page.addInitScript(() => {
    const calls: unknown[] = [];
    (window as any).__nanoCalls = calls;
    (window as any).LanguageModel = {
      // Nano supports English output but not Korean, as in current Chrome builds.
      availability: async (o: any) => (o?.expectedOutputs?.[0]?.languages?.includes('ko') ? 'unavailable' : 'available'),
      create: async (o: unknown) => ({
        prompt: async (msgs: unknown) => {
          calls.push({ o, msgs });
          return JSON.stringify({ detectedLanguage: 'German', translation: 'The notice period is three months.', plain: 'End it three months ahead.', terms: [{ term: 'Kündigungsfrist', meaning: 'notice period' }] });
        },
        destroy() {},
      }),
    };
    (window as any).Translator = {
      availability: async () => 'available',
      create: async () => ({ translate: async (s: string) => `[ko] ${s}`, destroy() {} }),
    };
  });
  await open(page, { target: 'ko', policy: 'ask', uiLanguage: 'ko' });
  await expect(page.locator('#device-status')).toHaveText('온디바이스 AI 사용 가능');
  await page.fill('#text', SAMPLE);
  await page.click('#go');
  await expect(page.locator('#source-label')).toHaveText('이 기기에서 처리됨');
  await expect(page.locator('.translation')).toHaveText('[ko] The notice period is three months.');
  await expect(page.locator('.source .meta span').first()).toHaveText('Gemini Nano + Chrome Translator');
  expect(ai.n).toBe(0);
  await page.screenshot({ path: `${SHOTS}/result-chain-ko.png`, fullPage: true });
});

import { selectAreaOnPage } from '../src/lib/area';
test('area selection overlay returns the dragged rectangle and removes itself', async ({ page }) => {
  await page.setContent('<html><body style="margin:0;height:2000px;background:#eee"><h1>Seite</h1></body></html>');
  const result = page.evaluate(selectAreaOnPage);
  await page.waitForSelector('#__lucido_lens_overlay__');
  await page.mouse.move(40, 50);
  await page.mouse.down();
  await page.mouse.move(200, 120, { steps: 5 });
  await page.mouse.up();
  const r = await result;
  expect(r).toEqual({ rect: { x: 40, y: 50, w: 160, h: 70 }, dpr: 1 });
  expect(await page.$('#__lucido_lens_overlay__')).toBeNull();
});

test('area selection: Escape cancels', async ({ page }) => {
  await page.setContent('<html><body><p>x</p></body></html>');
  const result = page.evaluate(selectAreaOnPage);
  await page.waitForSelector('#__lucido_lens_overlay__');
  await page.keyboard.press('Escape');
  expect(await result).toBeNull();
});
