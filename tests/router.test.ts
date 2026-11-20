import { describe, it, expect } from 'vitest';
import { decideRoute, type DeviceStatus } from '../src/lib/router';
import { parseResult, buildPrompt, onDeviceCreateOptions } from '../src/lib/explain';
import { cropBox, fitWithin } from '../src/lib/messages';

const statuses: DeviceStatus[] = ['available', 'downloadable', 'downloading', 'unavailable', 'no-api'];

describe('decideRoute', () => {
  it('runs on device whenever the device is ready (device-only and ask)', () => {
    for (const policy of ['device-only', 'ask'] as const) {
      expect(decideRoute({ policy, device: 'available', cloudAlwaysAllowed: false })).toEqual({ kind: 'device' });
    }
  });

  it('device-only never routes to the cloud', () => {
    for (const device of statuses) {
      for (const deviceFailed of [false, true]) {
        const r = decideRoute({ policy: 'device-only', device, cloudAlwaysAllowed: true, deviceFailed });
        expect(['device', 'blocked', 'needs-download']).toContain(r.kind);
      }
    }
  });

  it('device-only offers download when the model is downloadable', () => {
    expect(decideRoute({ policy: 'device-only', device: 'downloadable', cloudAlwaysAllowed: false }).kind).toBe('needs-download');
    expect(decideRoute({ policy: 'device-only', device: 'no-api', cloudAlwaysAllowed: false })).toEqual({ kind: 'blocked', reason: 'no-api' });
  });

  it('ask asks before the cloud and explains why', () => {
    expect(decideRoute({ policy: 'ask', device: 'unavailable', cloudAlwaysAllowed: false })).toEqual({
      kind: 'ask-consent', reason: 'unavailable', canDownload: false,
    });
    expect(decideRoute({ policy: 'ask', device: 'downloadable', cloudAlwaysAllowed: false })).toEqual({
      kind: 'ask-consent', reason: 'not-downloaded', canDownload: true,
    });
    expect(decideRoute({ policy: 'ask', device: 'available', cloudAlwaysAllowed: false, deviceFailed: true })).toEqual({
      kind: 'ask-consent', reason: 'device-failed', canDownload: false,
    });
  });

  it('ask with "always allow" goes to the cloud only when the device cannot serve', () => {
    expect(decideRoute({ policy: 'ask', device: 'no-api', cloudAlwaysAllowed: true }).kind).toBe('cloud');
    expect(decideRoute({ policy: 'ask', device: 'available', cloudAlwaysAllowed: true }).kind).toBe('device');
  });

  it('auto lets the SDK choose, unless the device already failed', () => {
    expect(decideRoute({ policy: 'auto', device: 'available', cloudAlwaysAllowed: false }).kind).toBe('hybrid-auto');
    expect(decideRoute({ policy: 'auto', device: 'available', cloudAlwaysAllowed: false, deviceFailed: true }).kind).toBe('cloud');
  });
});

describe('parseResult', () => {
  it('parses plain JSON and fenced JSON', () => {
    const j = { detectedLanguage: 'German', translation: 'Hello', plain: 'A greeting.', terms: [{ term: 'Hallo', meaning: 'hello' }] };
    expect(parseResult(JSON.stringify(j))).toEqual(j);
    expect(parseResult('```json\n' + JSON.stringify(j) + '\n```')).toEqual(j);
  });
  it('tolerates missing fields and caps terms at 5', () => {
    const r = parseResult(JSON.stringify({ plain: 'x', terms: Array.from({ length: 9 }, (_, i) => ({ term: `t${i}`, meaning: 'm' })) }));
    expect(r.translation).toBe('');
    expect(r.terms).toHaveLength(5);
  });
  it('throws on non-JSON so the caller can show an error', () => {
    expect(() => parseResult('sorry')).toThrow();
  });
});

describe('prompt and on-device options', () => {
  it('names the target language and includes the text', () => {
    const p = buildPrompt({ kind: 'text', text: 'Kündigungsfrist' }, 'ko');
    expect(p).toContain('Korean');
    expect(p).toContain('Kündigungsfrist');
  });
  it('declares image input only for image requests', () => {
    expect(onDeviceCreateOptions('ko', false).expectedInputs).toHaveLength(1);
    expect(onDeviceCreateOptions('ko', true).expectedInputs).toHaveLength(2);
    expect(onDeviceCreateOptions('en', false).expectedInputs[0].languages).toEqual(['en']);
    expect(onDeviceCreateOptions('ko', false).expectedOutputs[0].languages).toEqual(['ko']);
  });
});

describe('image geometry', () => {
  it('maps CSS pixels to screenshot pixels and clamps', () => {
    expect(cropBox({ x: 10, y: 20, w: 100, h: 50 }, 2, 1000, 1000)).toEqual({ x: 20, y: 40, w: 200, h: 100 });
    expect(cropBox({ x: 900, y: 900, w: 300, h: 300 }, 1, 1000, 1000)).toEqual({ x: 900, y: 900, w: 100, h: 100 });
  });
  it('fits within a max side without upscaling', () => {
    expect(fitWithin(2048, 1024, 1024)).toEqual({ w: 1024, h: 512 });
    expect(fitWithin(300, 200, 1024)).toEqual({ w: 300, h: 200 });
  });
});

import { looksCopied } from '../src/lib/explain';
describe('looksCopied', () => {
  it('detects a copied original', () => {
    expect(looksCopied('Die Kündigungsfrist  beträgt drei Monate.', 'Die Kündigungsfrist beträgt drei Monate.')).toBe(true);
    expect(looksCopied('解約予告期間は3か月です。', 'Die Kündigungsfrist beträgt drei Monate.')).toBe(false);
    expect(looksCopied('', 'x')).toBe(false);
  });
});
