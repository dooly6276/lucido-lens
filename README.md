# Lucido Lens

Translate and explain text, images and parts of a web page in your own language, with an on-device model first and cloud Gemini only when you allow it.

Built for the #BuildHybridAI 2026 hackathon with **Firebase AI Logic hybrid inference**, **Firebase App Check** and **Firebase Remote Config**, on two platforms that share one privacy router:

| Platform | On-device model | Cloud model | Folder |
|---|---|---|---|
| Chrome extension | Gemini Nano (Chrome built-in AI) | Gemini through Firebase AI Logic (Web SDK) | `src/` |
| iPhone and Mac app | Apple Foundation Models (Apple Intelligence) | Gemini through Firebase AI Logic (Apple SDK) | `apple/` |

**Demo video (2 min 21 s):** https://youtu.be/9MjVhaGmOus

![Chrome extension: a German lease clause explained by Gemini Nano with the network switched off](docs/chrome.jpg)

![Mac app reading a manga page panel by panel on the device, and the iPhone app after the user allowed the cloud for a text too long for the on-device model](docs/apple.jpg)

## Why

People read things they did not write and do not fully understand: a lease clause in German, a hospital portal in English, a tax notice, a scanned form on a government site, a screenshot of an error. Copying that into a chatbot sends private content to a server. Lucido Lens keeps it on the device by default and tells you plainly when a request would leave the device, and why.

## Chrome extension

### What it does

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

### Hybrid flow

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

### How it uses Firebase

| Product | Use |
|---|---|
| Firebase AI Logic (Gemini Developer API backend) | `getGenerativeModel(ai, { mode, onDeviceParams, inCloudParams })` with `ONLY_ON_DEVICE`, `ONLY_IN_CLOUD` and `PREFER_ON_DEVICE`. One JSON schema is used for both sides: `responseConstraint` on device, `responseSchema` in the cloud. `response.inferenceSource` drives the source label. |
| Firebase App Check | Initialized before any AI call. Extension pages cannot load reCAPTCHA (MV3 forbids remote code), so the extension uses a `CustomProvider` plus a registered **debug token** for development and judging builds. The web build can use `ReCaptchaV3Provider` with `VITE_RECAPTCHA_SITE_KEY`. |
| Firebase Remote Config | `cloud_model`, `max_input_chars`, `max_image_px`, with in-app defaults, so the cloud model can change without a new extension release. |

### Install (judges)

Requirements: Google Chrome 138 or later on desktop. For on-device inference Chrome needs to support Gemini Nano on your hardware (see [Chrome's built-in AI requirements](https://developer.chrome.com/docs/ai/get-started)).

1. Download `lucido-lens-chrome.zip` from the [latest release](https://github.com/dooly6276/lucido-lens/releases/latest) or build it (below) and unzip it.
2. Open `chrome://extensions`, turn on **Developer mode**, click **Load unpacked**, and choose the unzipped folder (the one with `manifest.json`; if you built it yourself, the `dist` folder).
3. Pin Lucido Lens and click its icon to open the side panel.
4. If the status line says *On-device AI not downloaded*, click **Download** once. Chrome downloads Gemini Nano in the background; after that it works offline.
5. Select text on any page, right-click, choose *Translate and explain*. Or press Alt+Shift+L and drag over an area.

The judging build includes an App Check debug token registered in the project, so cloud requests work without extra setup.

### Build

```bash
npm install
cp .env.example .env.local   # fill in your Firebase web app config and an App Check debug token
npm run build                # extension in dist/
npm run test                 # unit tests (router, parsing, geometry)
npx playwright install chromium-headless-shell
npm run e2e                  # headless browser tests of the panel
```

`.env.local` is ignored by git. Firebase web config values are not secrets, but keeping them in an env file lets anyone build against their own project. Your own project needs: a web app, Firebase AI Logic with the Gemini Developer API provider, and a debug token under App Check > Apps > Manage debug tokens.

### Project structure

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

### Testing

- `npm run test`: router decisions for every privacy mode and device state (device-only never reaches the cloud), JSON parsing, crop math, copied-translation detection.
- `npm run e2e`: the panel runs as a web page in headless Chromium. A fake `window.LanguageModel` and `Translator` stand in for Gemini Nano (Playwright's Chromium only has an echo stub). The tests check that on-device paths make **zero** requests to the Gemini endpoint, that *Ask* shows consent and *Cancel* sends nothing, that the Korean chain stays on device, that the area overlay returns the dragged rectangle, and they make **real** cloud calls (text and image) through Firebase AI Logic with an App Check token. Set `SKIP_CLOUD=1` to skip the network tests.
- **Real Gemini Nano, real extension, no window.** These scripts run Google Chrome in new headless mode with its own profile and drive it over a CDP pipe:
  - `node scripts/nano-chrome.mjs --download` downloads Gemini Nano into `.nano-chrome-profile` and prints availability per language.
  - `node scripts/ext-nano-check.mjs en ko ja` loads `dist/` with `Extensions.loadUnpacked`, opens the panel page, and runs a German contract clause through Firebase AI Logic on device. `IMAGE=1` sends an image instead; `CLOUD=1` hides the Prompt API to exercise the consented cloud path inside the extension.
  - `node scripts/ext-flow-check.mjs` (with `python3 -m http.server 4179 -d e2e/fixture`) drives the service worker: reads a real page selection, shows the area overlay, drags over a sign with CDP mouse events, captures and crops the tab, and checks both answers come from Gemini Nano. CDP cannot produce the user gesture that grants `activeTab`, so this script loads a test copy with `<all_urls>`; the shipped manifest has no host permissions.

Results on a MacBook Pro (Apple M5 Pro), Google Chrome 158, 2026-11-20:

| Check | Result |
|---|---|
| Nano availability | English, Japanese, image input: available after download. Korean output: unavailable. Translator en to ko: available. |
| Text, English, on device | Gemini Nano, about 3.5 to 15 s |
| Text, Korean, on device | Gemini Nano + Chrome Translator, 3.5 s |
| Text, Japanese, on device | Gemini Nano; the first answer copied the German original into the translation field, so the app re-asks Nano with a translation-only prompt (about 25 s total) |
| Area capture of a sign, on device | Gemini Nano multimodal, 6.6 s ("Exit blocked. Please use staircase B.") |
| Text and image, cloud | gemini-3.5-flash-lite through Firebase AI Logic, 2 to 8 s |

## iPhone and Mac app

The same idea as a native app for iOS and macOS, built with the Firebase AI Logic Apple SDK and its hybrid model session: Apple's on-device Foundation Models first, Gemini in the cloud second.

### What it does

- **Paste text, choose a photo, or drop an image** (a letter, a sign, a form, a screenshot). The answer has the same parts as the extension: translation, plain-language explanation, key terms, and where it ran.
- **Images never leave the device.** Apple's on-device model takes text only, so the app reads the image with the Vision framework on the device first. If a request then needs the cloud, only the recognized text is sent, and the consent card says so.
- **Comics and vertical Japanese.** Vision returns each vertical column on its own. The app puts the columns of one speech bubble together, reads them right to left, orders bubbles in manga reading order (right to left, top to bottom) and drops furigana, so each bubble becomes one line. It also finds the panels from the page's gutters and reads panel by panel, and reads every speech bubble again cropped and enlarged at three sizes, keeping the reading Vision is surest of: on a full page Vision misses short bubbles ("うん！") and reads some bubbles as horizontal scraps. Watermarks and runs of "・・・" are cleaned up before translation.
- **Apple's model plus Apple Translation, all on device.** The ~3B on-device model explains well but translates Japanese poorly, so for on-device answers the translation comes from Apple's Translation framework, line by line, and the explanation from Apple's model through Firebase AI Logic (the Mac and iPhone counterpart of the extension's Nano plus Chrome Translator chain). Each bubble's original sits above its translation. If the language files are missing, the result offers to download them.
- **Mac Services menu.** Select text in any Mac app and choose *Services > Translate and explain with Lucido Lens*, the Mac counterpart of the extension's right-click menu.
- **The same three privacy modes** and the same consent card (reason, number of characters, *Use cloud once*, *Always allow*, *Cancel*).
- The consent card names the real reason the device could not answer: Apple Intelligence is off, the model is still downloading, the language is not supported, the text is longer than the model's context (for example *11,993 of 8,192 tokens*), or Apple's on-device safety rules declined it.
- UI in English and Korean. Explanations in the same 11 languages.

### Hybrid flow

`decideRoute` (`apple/LucidoLens/Router.swift`) is a Swift port of the extension's router with the same cases and tests. Its input comes from Apple's own checks for this exact request:

- `SystemLanguageModel.availability` (device not eligible, Apple Intelligence off, model not ready),
- `supportedLanguages` for the answer language,
- `tokenCount(for:)` of prompt + instructions + schema + expected answer against `contextSize`.

The route then picks the Firebase AI Logic provider:

| Route | Provider |
|---|---|
| device | `.systemModel(guardrails: .permissiveContentTransformations)` |
| cloud (after consent, or always allowed) | `.geminiModel(name: cloud_model)` |
| hybrid (mode *Use the cloud when needed*) | `.hybridModel(primary: .systemModel(...), secondary: .geminiModel(...))` |

If the device run fails or Apple's safety rules decline the text, the request is routed again as a device failure: *On-device only* blocks it, *Ask* shows the consent card with that reason, *Use the cloud when needed* goes to Gemini.

### How it uses Firebase

| Product | Use |
|---|---|
| Firebase AI Logic (Apple SDK, Gemini Developer API backend) | `ai.generativeModelSession(model:instructions:)` with the providers above. One `@Generable` Swift struct (`Explanation`) is the schema on both sides: guided generation on device, `responseSchema` in the cloud. `response.rawResponse.modelVersion` tells which side answered and drives the source label. `ResponseGenerationOptions.hybrid(gemini:foundationModels:)` sets temperature and output length for each side. |
| Firebase App Check | `AppCheckDebugProviderFactory` is set before `FirebaseApp.configure()`. The debug token comes from an untracked `Local.xcconfig` and is registered in the project. |
| Firebase Remote Config | Same keys as the extension (`cloud_model`, `max_input_chars`) with in-app defaults and a 2.5 s fetch timeout. On macOS, Firebase Installations needs a keychain access group (a signed provisioning profile), so a local Mac build without one uses the defaults. |

### Requirements

- Xcode 26.4 or later (built with Xcode 27.2).
- iOS 26.4 or macOS 26.4 or later.
- For on-device answers: an Apple Intelligence device (iPhone 15 Pro or later, a Mac with Apple silicon) with Apple Intelligence turned on. The iOS Simulator on such a Mac also runs the on-device model. Without it, the app works in the cloud after consent.

### Download (judges)

`Lucido-Lens-macOS.zip` on the [latest release](https://github.com/dooly6276/lucido-lens/releases/latest) is a Release build for Apple silicon Macs (macOS 26.4 or later). It is signed but not notarized, because Apple's certificate portal is closed for our team while the membership moves from an individual to an organization. On first launch, macOS blocks it: open **System Settings > Privacy & Security** and click **Open Anyway**, or run `xattr -dr com.apple.quarantine "/Applications/Lucido Lens.app"`. The build carries the App Check debug token registered for judging, so cloud requests work without setup.

### Build and run

```bash
brew install xcodegen
cd apple
xcodegen generate
open LucidoLens.xcodeproj    # choose your team under Signing, then Run on "My Mac" or a simulator
```

Optional `apple/Local.xcconfig` (ignored by git): `APPCHECK_DEBUG_TOKEN = <your registered debug token>`. Without it the App Check debug provider prints a new token in the Xcode console; register it under App Check > Apps > Manage debug tokens.

### Testing

- **Unit tests** (`apple/LucidoLensTests`, Swift Testing, `xcodebuild test` on macOS): the router for every privacy mode and device state (device-only never reaches the cloud), the declined-by-safety path, term filtering, joining OCR lines, and vertical manga text (columns right to left, one line per bubble, furigana dropped, panel by panel, watermarks dropped, overlapping readings, dot runs).
- **Self-test against the real models.** Launch the app with `-selftest` and it prints one JSON line per check and quits: device status, German clause on device, in the cloud and through the hybrid session, a medical note, a billing notice, an insurance denial, a text longer than the context, and OCR. `-selftest-image -` reads an image from stdin (the app is sandboxed). Signs in four scripts are in `demo/`.
- **Demo arguments** for screenshots and the video: `-demo-text`, `-demo-image`, `-demo-policy device-only|ask|auto`, `-demo-target ko`, `-demo-run`, `-demo-settings`. `scripts/apple-shot.sh` launches the Mac app in the background with them and captures its window.

Results on a MacBook Pro (Apple M5 Pro, macOS 27.2) and the iOS Simulator (iPhone 18 Pro, iOS 27.2), 2026-11-22:

| Check | Result |
|---|---|
| German lease clause to Korean, on device | Apple Foundation Models, 4.7 to 6.1 s |
| Same, cloud | gemini-3.5-flash-lite, 2.2 to 2.8 s |
| Same, hybrid session, English | answered on device |
| English medical note, billing notice | on device (with the permissive content-transformation guardrails) |
| English insurance denial | declined on device by Apple's safety rules; *Ask* shows the consent card with that reason, the hybrid session answers from Gemini |
| 120 copies of the clause | 11,993 tokens against a context of 8,192; asks before using the cloud |
| OCR of signs in Japanese, German, Korean, Chinese | correct text, 0.2 to 0.4 s per image on the Mac after the first run, 1 to 2 s in the simulator |
| 23 Japanese manga pages, vertical text (2026-11-28) | 94.1 % of characters match a hand-checked transcript, in reading order (91.4 % before bubbles were read again one by one); 1.3 to 3.7 s per page on the Mac. Translated and explained on device (Apple Translation + Apple Foundation Models) in 4 to 14 s |

### Project structure

```
apple/project.yml               XcodeGen spec (one multiplatform target for iOS and macOS)
apple/LucidoLens/Router.swift   Privacy router (pure, unit tested), same cases as src/lib/router.ts
apple/LucidoLens/Explainer.swift  @Generable schema, instructions, device checks, Firebase AI Logic sessions
apple/LucidoLens/OCR.swift      Vision text recognition with per-script passes
apple/LucidoLens/LensModel.swift  Request flow: read image, check device, route, run, consent
apple/LucidoLens/Firebase.swift App Check, AI Logic, Remote Config
apple/LucidoLens/ContentView.swift, ResultViews.swift  SwiftUI screens
apple/LucidoLens/Strings.swift  English and Korean UI strings
```

## Built during the hackathon, and prior work

Everything in this repository was written from scratch during the hackathon submission period; the repository starts on 2026-11-20 and the git history shows all work. It does not include code from other projects.

The idea comes from our existing mobile app **Lucido** (scan and screen translation, built by the same team), whose rule is that photos and documents stay on the device. Lucido Lens is a new Chrome extension and a new iPhone and Mac app that bring that rule to the browser and the desktop with Firebase AI Logic hybrid inference. No Lucido source code is reused.

Third-party code: the Firebase JS SDK and the Firebase Apple SDK (Apache-2.0). Build and test tools: Vite, esbuild, TypeScript, Vitest, Playwright, XcodeGen (all MIT or Apache-2.0).

## Privacy

- Lucido Lens has no server and stores no content. Settings (privacy mode, language, remembered consent) are kept in `chrome.storage.local` in the extension and in `UserDefaults` in the app.
- On-device requests never leave the browser or the device. Images never leave the device in the app; only text read from them can be sent, with consent.
- Cloud requests go to the Gemini Developer API through Firebase AI Logic only after the privacy mode or the user's consent allows it. Google's terms for the Gemini API apply to those requests.

## License

MIT. See [LICENSE](LICENSE).
