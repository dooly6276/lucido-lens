import { initializeApp, type FirebaseApp } from 'firebase/app';
import { initializeAppCheck, CustomProvider, ReCaptchaV3Provider, type AppCheck } from 'firebase/app-check';
import { getAI, GoogleAIBackend, type AI } from 'firebase/ai';
import { getRemoteConfig, fetchAndActivate, getValue, type RemoteConfig } from 'firebase/remote-config';

/**
 * Firebase setup.
 *
 * Config values come from .env.local at build time (see .env.example).
 * Firebase web config values are not secrets, but keeping them out of the
 * source lets anyone build against their own Firebase project.
 */
const env = import.meta.env;

export const firebaseConfig = {
  apiKey: env.VITE_FIREBASE_API_KEY as string,
  authDomain: env.VITE_FIREBASE_AUTH_DOMAIN as string,
  projectId: env.VITE_FIREBASE_PROJECT_ID as string,
  storageBucket: env.VITE_FIREBASE_STORAGE_BUCKET as string,
  messagingSenderId: env.VITE_FIREBASE_MESSAGING_SENDER_ID as string,
  appId: env.VITE_FIREBASE_APP_ID as string,
};

export const isConfigured = Boolean(firebaseConfig.apiKey && firebaseConfig.appId);

/** Defaults used until (or if never) Remote Config answers. */
export const remoteDefaults = {
  cloud_model: 'gemini-3.5-flash-lite',
  max_input_chars: 6000,
  max_image_px: 1024,
};

export interface FirebaseHandles {
  app: FirebaseApp;
  appCheck: AppCheck;
  ai: AI;
  rc: RemoteConfig | null;
}

let handles: FirebaseHandles | null = null;

const isExtension = typeof chrome !== 'undefined' && !!chrome.runtime?.id;

export function getFirebase(): FirebaseHandles {
  if (handles) return handles;
  if (!isConfigured) throw new Error('Firebase is not configured. Copy .env.example to .env.local and rebuild.');

  const app = initializeApp(firebaseConfig);

  // App Check is required by the hackathon and protects the Gemini API from abuse.
  // Development and judging builds use a registered debug token. The SDK reads it
  // from this global before initializeAppCheck runs.
  const debugToken = env.VITE_APPCHECK_DEBUG_TOKEN as string | undefined;
  if (debugToken) {
    (self as unknown as { FIREBASE_APPCHECK_DEBUG_TOKEN?: string }).FIREBASE_APPCHECK_DEBUG_TOKEN = debugToken;
  }
  const siteKey = env.VITE_RECAPTCHA_SITE_KEY as string | undefined;
  // Extension pages cannot load the reCAPTCHA script (MV3 forbids remote code),
  // so the extension uses a CustomProvider. With a debug token set, the SDK never
  // calls getToken. Without one, it reports a clear error instead of failing silently.
  const provider =
    !isExtension && siteKey
      ? new ReCaptchaV3Provider(siteKey)
      : new CustomProvider({
          getToken: () =>
            Promise.reject(new Error('No App Check attestation available. Build with VITE_APPCHECK_DEBUG_TOKEN.')),
        });
  const appCheck = initializeAppCheck(app, { provider, isTokenAutoRefreshEnabled: true });

  const ai = getAI(app, { backend: new GoogleAIBackend() });

  let rc: RemoteConfig | null = null;
  try {
    rc = getRemoteConfig(app);
    rc.settings.minimumFetchIntervalMillis = 6 * 60 * 60 * 1000;
    rc.defaultConfig = remoteDefaults;
  } catch {
    rc = null;
  }

  handles = { app, appCheck, ai, rc };
  return handles;
}

export interface RuntimeConfig {
  cloudModel: string;
  maxInputChars: number;
  maxImagePx: number;
}

/** Remote Config lets us change the cloud model and limits without shipping a new extension. */
export async function loadRuntimeConfig(): Promise<RuntimeConfig> {
  const fallback: RuntimeConfig = {
    cloudModel: remoteDefaults.cloud_model,
    maxInputChars: remoteDefaults.max_input_chars,
    maxImagePx: remoteDefaults.max_image_px,
  };
  try {
    const { rc } = getFirebase();
    if (!rc) return fallback;
    await Promise.race([fetchAndActivate(rc), new Promise((r) => setTimeout(r, 2500))]);
    return {
      cloudModel: getValue(rc, 'cloud_model').asString() || fallback.cloudModel,
      maxInputChars: getValue(rc, 'max_input_chars').asNumber() || fallback.maxInputChars,
      maxImagePx: getValue(rc, 'max_image_px').asNumber() || fallback.maxImagePx,
    };
  } catch {
    return fallback;
  }
}
