import type { PrivacyPolicy } from './router';

export interface Settings {
  target: string;
  policy: PrivacyPolicy;
  cloudAlwaysAllowed: boolean;
  uiLanguage: string; // 'auto' | 'en' | 'ko'
}

export const DEFAULT_SETTINGS: Settings = {
  target: 'auto',
  policy: 'ask',
  cloudAlwaysAllowed: false,
  uiLanguage: 'auto',
};

const KEY = 'lucidoLensSettings';
const hasChromeStorage = () => typeof chrome !== 'undefined' && !!chrome.storage?.local;

export async function loadSettings(): Promise<Settings> {
  try {
    if (hasChromeStorage()) {
      const got = await chrome.storage.local.get(KEY);
      return { ...DEFAULT_SETTINGS, ...(got[KEY] as Partial<Settings> | undefined) };
    }
    const raw = localStorage.getItem(KEY);
    return { ...DEFAULT_SETTINGS, ...(raw ? (JSON.parse(raw) as Partial<Settings>) : {}) };
  } catch {
    return { ...DEFAULT_SETTINGS };
  }
}

export async function saveSettings(s: Settings): Promise<void> {
  try {
    if (hasChromeStorage()) await chrome.storage.local.set({ [KEY]: s });
    else localStorage.setItem(KEY, JSON.stringify(s));
  } catch {
    /* settings are a convenience; ignore storage failures */
  }
}
