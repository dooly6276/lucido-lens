# Lucido Lens for Chrome

Translate and explain any text or any part of a web page in your own language, with on-device Gemini Nano first and cloud Gemini only when you allow it.

Built for the #BuildHybridAI 2026 hackathon with **Firebase AI Logic hybrid inference** (Chrome + Gemini Nano), **Firebase App Check** and **Firebase Remote Config**.

## Why

People read things they did not write and do not fully understand: a lease clause in German, a hospital portal in English, a tax notice, a scanned form on a government site, a screenshot of an error. Copying that into a chatbot sends private content to a server. Lucido Lens keeps it on the device by default and tells you plainly when a request would leave the device, and why.

## What it does

- **Right-click selected text** and choose *Translate and explain*. The side panel shows a translation, a short plain-language explanation, and the key terms.
- **Right-click an image**, or press **Alt+Shift+L** and drag over any part of the page (a chart, a scanned letter, text inside a picture). The region is cropped locally and explained the same way.
- **Paste text or choose an image file** in the side panel.
- Every answer shows **where it ran**: *Processed on this device* (Gemini Nano) or *Processed in the cloud* (Gemini through Firebase AI Logic), with the model name and time.
- **Privacy mode** in Settings:
  - *On-device only*: nothing ever leaves the device. If Nano is missing, the panel offers the download instead.
  - *Ask before using the cloud* (default): on-device first; a request that needs the cloud shows a consent card with the reason and exactly what would be sent (for example "55 characters"), with *Use cloud once*, *Always allow* and *Cancel*.
  - *Use the cloud when needed*: Firebase AI Logic `PREFER_ON_DEVICE` decides.
- **On-device chain for languages Nano does not output yet.** Chrome's Gemini Nano currently answers in a few languages (our probe: English yes, Korean no). For those targets Lucido Lens asks Nano in English and converts the answer with Chrome's on-device Translator API, so a Korean user still gets a private, on-device answer. The panel labels it *Gemini Nano + Chrome Translator*.
- UI in English and Korean. Explanations in 11 languages.

## Hybrid flow

```mermaid
flowchart TD
  A[Selection, image or screen region] --> B[Side panel]
  B --> C{Privacy mode}
  C -->|Use the cloud when needed| H[Firebase AI Logic PREFER_ON_DEVICE]
  C -->|On-device only / Ask| D{Gemini Nano availability for this language and input}
  D -->|available| E[ONLY_ON_DEVICE: Gemini Nano]
  D -->|target language unsupported, English + Translator available| F[Nano in English, then Chrome Translator, all on device]
  D -->|downloadable| G[Offer download]
  D -->|unavailable / no API / on-device error| I{Mode}
  I -->|On-device only| J[Blocked, nothing sent]
  I -->|Ask| K[Consent card: reason and what is sent]
  K -->|Use cloud once / Always allow| L[ONLY_IN_CLOUD: Gemini via Firebase AI Logic, App Check token attached]
  K -->|Cancel| J
  E --> R[Result with source label]
  F --> R
  H --> R
  L --> R
```

Text version: the service worker only collects the input. The side panel asks Chrome's Prompt API (`LanguageModel.availability`) whether Nano can serve this exact request (target language, image or not). The pure function `decideRoute` (`src/lib/router.ts`) turns *privacy mode + device status + remembered consent* into one of: device, SDK auto, cloud, ask, download, blocked. Only then is a Firebase AI Logic model created with the matching `InferenceMode`.

## How it uses Firebase

| Product | Use |
|---|---|
| Firebase AI Logic (Gemini Developer API backend) | `getGenerativeModel(ai, { mode, onDeviceParams, inCloudParams })` with `ONLY_ON_DEVICE`, `ONLY_IN_CLOUD` and `PREFER_ON_DEVICE`. One JSON schema is used for both sides: `responseConstraint` on device, `responseSchema` in the cloud. `response.inferenceSource` drives the source label. |
| Firebase App Check | Initialized before any AI call. Extension pages cannot load reCAPTCHA (MV3 forbids remote code), so the extension uses a `CustomProvider` plus a registered **debug token** for development and judging builds. The web build can use `ReCaptchaV3Provider` with `VITE_RECAPTCHA_SITE_KEY`. |
| Firebase Remote Config | `cloud_model`, `max_input_chars`, `max_image_px`, with in-app defaults, so the cloud model can change without a new extension release. |

## Install (judges)

Requirements: Google Chrome 138 or later on desktop. For on-device inference Chrome needs to support Gemini Nano on your hardware (see [Chrome's built-in AI requirements](https://developer.chrome.com/docs/ai/get-started)).

1. Download the release zip (`lucido-lens-chrome.zip`) or build it (below) and unzip it.
2. Open `chrome://extensions`, turn on **Developer mode**, click **Load unpacked**, and choose the `dist` folder.
3. Pin Lucido Lens and click its icon to open the side panel.
4. If the status line says *On-device AI not downloaded*, click **Download** once. Chrome downloads Gemini Nano in the background; after that it works offline.
5. Select text on any page, right-click, choose *Translate and explain*. Or press Alt+Shift+L and drag over an area.

The judging build includes an App Check debug token registered in the project, so cloud requests work without extra setup.

## Build

```bash
npm install
cp .env.example .env.local   # fill in your Firebase web app config and an App Check debug token
npm run build                # extension in dist/
npm run test                 # unit tests (router, parsing, geometry)
npx playwright install chromium-headless-shell
npm run e2e                  # headless browser tests of the panel
```

`.env.local` is ignored by git. Firebase web config values are not secrets, but keeping them in an env file lets anyone build against their own project. Your own project needs: a web app, Firebase AI Logic with the Gemini Developer API provider, and a debug token under App Check > Apps > Manage debug tokens.

## Project structure

```
src/background.ts      Service worker: context menus, Alt+Shift+L, area selection overlay, capture and crop
src/panel/panel.ts     Side panel UI and request flow
src/lib/router.ts      Privacy router (pure, unit tested)
src/lib/explain.ts     Prompt, JSON schema, Prompt API checks, on-device chain, Firebase AI Logic calls
src/lib/firebase.ts    Firebase app, App Check, AI Logic, Remote Config
src/lib/i18n.ts        English and Korean UI strings
public/manifest.json   MV3 manifest (contextMenus, sidePanel, storage, activeTab, scripting; no host permissions)
tests/                 Vitest unit tests
e2e/                   Playwright tests (headless)
```

Permissions are kept small: no `<all_urls>` host permission and no content script on every page. The page is touched only after the user picks a menu item or presses the shortcut (`activeTab`).

## Testing

- `npm run test`: router decisions for every privacy mode and device state (device-only never reaches the cloud), JSON parsing, crop math.
- `npm run e2e`: the panel runs as a web page in headless Chromium. A fake `window.LanguageModel` and `Translator` stand in for Gemini Nano (headless Chromium ships only an echo stub). The tests check that on-device paths make **zero** requests to the Gemini endpoint, that *Ask* shows consent and *Cancel* sends nothing, that the Korean chain stays on device, and they make **real** cloud calls (text and image) through Firebase AI Logic with App Check. Set `SKIP_CLOUD=1` to skip the network tests.
- Manual check with real Gemini Nano: see *Install*. On a machine with Nano, the status line shows *On-device AI ready* and results say *Processed on this device / Gemini Nano*.

## Built during the hackathon, and prior work

Everything in this repository was written from scratch during the hackathon submission period; the repository starts on 2026-11-20 and the git history shows all work. It does not include code from other projects.

The idea comes from our existing mobile app **Lucido** (scan and screen translation, built by the same team), whose rule is that photos and documents stay on the device. Lucido Lens is a new Chrome extension that brings that rule to the browser with Firebase AI Logic hybrid inference. No Lucido source code is reused.

Third-party code: the Firebase JS SDK (Apache-2.0). Build and test tools: Vite, esbuild, TypeScript, Vitest, Playwright (all MIT or Apache-2.0).

## Privacy

- Lucido Lens has no server and stores no content. Settings (privacy mode, language, remembered consent) are kept in `chrome.storage.local`.
- On-device requests never leave the browser.
- Cloud requests go to the Gemini Developer API through Firebase AI Logic only after the privacy mode or the user's consent allows it. Google's terms for the Gemini API apply to those requests.

## License

MIT. See [LICENSE](LICENSE).
