import { getGenerativeModel, InferenceMode, Schema, type Part } from 'firebase/ai';
import { getFirebase, type RuntimeConfig } from './firebase';
import type { DeviceStatus } from './router';

/** Languages a user can ask Lucido Lens to explain in. */
export const TARGET_LANGUAGES: { code: string; name: string }[] = [
  { code: 'en', name: 'English' },
  { code: 'ko', name: '한국어' },
  { code: 'ja', name: '日本語' },
  { code: 'zh', name: '中文' },
  { code: 'es', name: 'Español' },
  { code: 'fr', name: 'Français' },
  { code: 'de', name: 'Deutsch' },
  { code: 'pt', name: 'Português' },
  { code: 'vi', name: 'Tiếng Việt' },
  { code: 'id', name: 'Bahasa Indonesia' },
  { code: 'hi', name: 'हिन्दी' },
];

const ENGLISH_NAMES: Record<string, string> = {
  en: 'English', ko: 'Korean', ja: 'Japanese', zh: 'Chinese (Simplified)', es: 'Spanish', fr: 'French',
  de: 'German', pt: 'Portuguese', vi: 'Vietnamese', id: 'Indonesian', hi: 'Hindi',
};

export function languageName(code: string): string {
  return ENGLISH_NAMES[code] ?? code;
}

export type ExplainInput =
  | { kind: 'text'; text: string; pageTitle?: string }
  | { kind: 'image'; base64: string; mimeType: 'image/jpeg' | 'image/png'; pageTitle?: string };

export interface ExplainResult {
  detectedLanguage: string;
  translation: string;
  plain: string;
  terms: { term: string; meaning: string }[];
}

export interface ExplainOutcome {
  result: ExplainResult;
  /** Where Firebase AI Logic actually ran it, from response.inferenceSource. */
  source: 'on_device' | 'in_cloud';
  model: string;
  ms: number;
}

/** Same JSON shape for both backends: Prompt API responseConstraint and Gemini responseSchema. */
export const RESULT_JSON_SCHEMA = {
  type: 'object',
  properties: {
    detectedLanguage: { type: 'string' },
    translation: { type: 'string' },
    plain: { type: 'string' },
    terms: {
      type: 'array',
      maxItems: 5,
      items: {
        type: 'object',
        properties: { term: { type: 'string' }, meaning: { type: 'string' } },
        required: ['term', 'meaning'],
      },
    },
  },
  required: ['detectedLanguage', 'translation', 'plain', 'terms'],
} as const;

const cloudSchema = Schema.object({
  properties: {
    detectedLanguage: Schema.string(),
    translation: Schema.string(),
    plain: Schema.string(),
    terms: Schema.array({
      items: Schema.object({ properties: { term: Schema.string(), meaning: Schema.string() } }),
    }),
  },
});

export function buildPrompt(input: ExplainInput, target: string): string {
  const lang = languageName(target);
  const what = input.kind === 'text' ? 'the text below' : 'the text visible in the attached image';
  return [
    `You help people understand ${what}, which they found on a web page${input.pageTitle ? ` titled "${input.pageTitle.slice(0, 120)}"` : ''}.`,
    `Answer only in ${lang}. Return JSON with these fields:`,
    `- detectedLanguage: the language of the original, as an English name.`,
    `- translation: the full original translated into ${lang}, written in ${lang}. Do not copy the original language.`,
    `- plain: 2 to 4 short sentences in plain ${lang} that explain what it means and what the reader may need to do, for someone without background knowledge.`,
    `- terms: up to 5 difficult words, names or abbreviations from the original, each with a one-line ${lang} meaning. Use an empty list if there are none.`,
    input.kind === 'image' ? 'If the image has no readable text, describe it briefly in "plain" and leave translation empty.' : '',
    input.kind === 'image'
      ? 'If the image is a comic, read the speech bubbles in its reading order (Japanese manga: panels and bubbles right to left, top to bottom, vertical columns right to left) and translate one line per bubble.'
      : 'When the original has one short line per speech bubble or block, translate each line as one line, in the same order.',
    ['ja', 'zh'].includes(target)
      ? 'Keep names of people and places as written in the original.'
      : `Write names of people and places by how they sound, in the letters of ${lang} (for example the Japanese name 健太郎 is 겐타로 in Korean and Kentaro in English). Never leave Chinese characters or kana in the translation.`,
    `Translate speech in the speaker's own tone: casual lines stay casual.`,
    `Do not add facts that are not in the original.`,
    input.kind === 'text' ? `\nOriginal:\n"""\n${input.text}\n"""` : '',
  ]
    .filter(Boolean)
    .join('\n');
}

/** Languages passed to Chrome so it can check the on-device model supports them. */
export function onDeviceCreateOptions(target: string, withImage: boolean) {
  const langs = Array.from(new Set(['en', target]));
  return {
    expectedInputs: withImage
      ? [{ type: 'text' as const, languages: langs }, { type: 'image' as const }]
      : [{ type: 'text' as const, languages: langs }],
    expectedOutputs: [{ type: 'text' as const, languages: [target] }],
  };
}

interface LanguageModelLike {
  availability(options?: unknown): Promise<string>;
  create(options?: unknown): Promise<unknown>;
}

/** Availability checks can stall in some builds; never let them block the UI. */
function withTimeout<T>(p: Promise<T>, ms: number, fallback: T): Promise<T> {
  return Promise.race([p, new Promise<T>((r) => setTimeout(() => r(fallback), ms))]);
}

function promptApi(): LanguageModelLike | undefined {
  return (globalThis as unknown as { LanguageModel?: LanguageModelLike }).LanguageModel;
}

/** Ask Chrome whether Gemini Nano can serve this exact request shape. */
export async function checkDevice(target: string, withImage: boolean): Promise<DeviceStatus> {
  const api = promptApi();
  if (!api) return 'no-api';
  try {
    const a = await withTimeout(api.availability(onDeviceCreateOptions(target, withImage)), 4000, 'unavailable');
    if (a === 'available' || a === 'downloadable' || a === 'downloading' || a === 'unavailable') return a;
    // Older Chrome builds used 'readily' / 'after-download' / 'no'.
    if (a === 'readily') return 'available';
    if (a === 'after-download') return 'downloadable';
    return 'unavailable';
  } catch {
    return 'unavailable';
  }
}

interface TranslatorLike {
  availability(o: { sourceLanguage: string; targetLanguage: string }): Promise<string>;
  create(o: { sourceLanguage: string; targetLanguage: string; monitor?: (m: EventTarget) => void }): Promise<{
    translate(text: string): Promise<string>;
    destroy?: () => void;
  }>;
}

function translatorApi(): TranslatorLike | undefined {
  return (globalThis as unknown as { Translator?: TranslatorLike }).Translator;
}

async function translatorStatus(target: string): Promise<DeviceStatus> {
  const api = translatorApi();
  if (!api) return 'no-api';
  try {
    const a = await withTimeout(api.availability({ sourceLanguage: 'en', targetLanguage: target }), 4000, 'unavailable');
    return a === 'available' || a === 'downloadable' || a === 'downloading' ? a : 'unavailable';
  } catch {
    return 'unavailable';
  }
}

/**
 * How the device can serve a request.
 * direct: Gemini Nano answers in the target language.
 * chain:  Gemini Nano answers in English and Chrome's on-device Translator API
 *         turns the answer into the target language. Both stay on the device.
 *         Used when Nano does not support the target language yet (for example Korean).
 */
export interface DevicePlan {
  status: DeviceStatus;
  chain: boolean;
}

const rank: Record<DeviceStatus, number> = { available: 0, downloading: 1, downloadable: 2, unavailable: 3, 'no-api': 4 };

export async function planDevice(target: string, withImage: boolean): Promise<DevicePlan> {
  const direct = await checkDevice(target, withImage);
  if (direct === 'available' || target === 'en' || direct === 'no-api') return { status: direct, chain: false };
  const [nanoEn, tr] = await Promise.all([checkDevice('en', withImage), translatorStatus(target)]);
  if (nanoEn === 'unavailable' || nanoEn === 'no-api' || tr === 'unavailable' || tr === 'no-api') {
    return { status: direct, chain: false };
  }
  // Both parts exist; the chain is as ready as its least ready part.
  const worst = rank[nanoEn] >= rank[tr] ? nanoEn : tr;
  if (rank[worst] < rank[direct]) return { status: worst, chain: true };
  return { status: direct, chain: false };
}

/** Starts (or joins) the on-device downloads. Must run from a user click. */
export async function downloadDeviceModel(target: string, chain: boolean, onProgress: (fraction: number) => void): Promise<void> {
  const api = promptApi();
  if (!api) throw new Error('Prompt API not available');
  const monitor = (m: EventTarget) =>
    m.addEventListener('downloadprogress', (e) => onProgress((e as unknown as { loaded: number }).loaded));
  // Start both downloads in the same click: Chrome requires user activation for create(),
  // and the activation can expire while the first download is awaited.
  const lm = api.create({ ...onDeviceCreateOptions(chain ? 'en' : target, false), monitor }) as Promise<{ destroy?: () => void }>;
  const tr = chain ? translatorApi()?.create({ sourceLanguage: 'en', targetLanguage: target, monitor }) : undefined;
  const [session, translator] = await Promise.all([lm, tr]);
  session.destroy?.();
  translator?.destroy?.();
}

async function translateResult(r: ExplainResult, target: string): Promise<ExplainResult> {
  const tr = await translatorApi()!.create({ sourceLanguage: 'en', targetLanguage: target });
  const tx = (s: string) => (s ? tr.translate(s) : Promise.resolve(''));
  const [translation, plain, meanings] = await Promise.all([
    tx(r.translation),
    tx(r.plain),
    Promise.all(r.terms.map((x) => tx(x.meaning))),
  ]);
  tr.destroy?.();
  return { ...r, translation, plain, terms: r.terms.map((x, i) => ({ term: x.term, meaning: meanings[i] })) };
}

export type RunMode = 'device' | 'cloud' | 'hybrid-auto';

export function parseResult(raw: string): ExplainResult {
  let text = raw.trim();
  const fence = text.match(/```(?:json)?\s*([\s\S]*?)```/);
  if (fence) text = fence[1].trim();
  const start = text.indexOf('{');
  const end = text.lastIndexOf('}');
  if (start >= 0 && end > start) text = text.slice(start, end + 1);
  const obj = JSON.parse(text) as Partial<ExplainResult>;
  return {
    detectedLanguage: String(obj.detectedLanguage ?? ''),
    translation: String(obj.translation ?? ''),
    plain: String(obj.plain ?? ''),
    terms: Array.isArray(obj.terms)
      ? obj.terms
          .filter((t) => t && typeof t.term === 'string')
          .slice(0, 5)
          .map((t) => ({ term: String(t.term), meaning: String(t.meaning ?? '') }))
      : [],
  };
}

export async function explain(
  input: ExplainInput,
  target: string,
  mode: RunMode,
  cfg: RuntimeConfig,
  chain = false,
): Promise<ExplainOutcome> {
  if (mode === 'device' && chain) {
    // Nano answers in English, then Chrome's on-device Translator converts it.
    const first = await explain(input, 'en', 'device', cfg, false);
    const t0 = performance.now();
    const result = await translateResult(first.result, target);
    return { ...first, result, model: 'Gemini Nano + Chrome Translator', ms: first.ms + Math.round(performance.now() - t0) };
  }
  const { ai } = getFirebase();
  const withImage = input.kind === 'image';
  // Guard: the SDK only builds its Chrome adapter when window.LanguageModel exists.
  // Without it, even ONLY_ON_DEVICE requests are sent to the cloud. Refuse instead.
  if (mode === 'device' && !promptApi()) throw new Error('On-device model is not available in this browser.');
  const inferenceMode =
    mode === 'device' ? InferenceMode.ONLY_ON_DEVICE : mode === 'cloud' ? InferenceMode.ONLY_IN_CLOUD : InferenceMode.PREFER_ON_DEVICE;

  const model = getGenerativeModel(ai, {
    mode: inferenceMode,
    onDeviceParams: {
      createOptions: onDeviceCreateOptions(target, withImage),
      promptOptions: { responseConstraint: RESULT_JSON_SCHEMA as unknown as object },
    },
    inCloudParams: {
      model: cfg.cloudModel,
      generationConfig: { responseMimeType: 'application/json', responseSchema: cloudSchema, temperature: 0.2 },
    },
  });

  const parts: Part[] = [{ type: 'text', text: buildPrompt(input, target) }];
  if (input.kind === 'image') parts.push({ type: 'inlineData', inlineData: { mimeType: input.mimeType, data: input.base64 } });

  const t0 = performance.now();
  const res = await model.generateContent(parts);
  const source = res.response.inferenceSource ?? (mode === 'device' ? 'on_device' : 'in_cloud');
  const result = parseResult(res.response.text());

  // Gemini Nano sometimes copies the original into "translation" when it is asked for
  // several things at once. Ask the same on-device model again with a translation-only prompt.
  if (source === 'on_device' && input.kind === 'text' && target !== 'en' && looksCopied(result.translation, input.text)) {
    const fix = getGenerativeModel(ai, {
      mode: InferenceMode.ONLY_ON_DEVICE,
      onDeviceParams: { createOptions: onDeviceCreateOptions(target, false) },
    });
    const again = await fix.generateContent(
      `Translate the following text into ${languageName(target)}. Reply with the translation only.\n\n${input.text}`,
    );
    const text = again.response.text().trim();
    if (text && !looksCopied(text, input.text)) result.translation = text;
  }
  return {
    result,
    source,
    model: source === 'on_device' ? 'Gemini Nano' : cfg.cloudModel,
    ms: Math.round(performance.now() - t0),
  };
}

/** True when a "translation" is just the original text again. */
export function looksCopied(translation: string, original: string): boolean {
  const norm = (x: string) => x.replace(/\s+/g, ' ').trim().toLowerCase();
  const a = norm(translation), b = norm(original);
  if (!a || !b) return false;
  return a === b || (a.length > 20 && (b.includes(a) || a.includes(b)));
}
