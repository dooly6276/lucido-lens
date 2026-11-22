# Demo video plan (under 3:00)

Draft. The owner reviews both apps before anything is recorded; scenes and wording will change after that review.

## Proposed outline with the iPhone and Mac app (draft)

The Chrome plan below was written before the app existed. With two clients, the scenes have to be shorter. Proposed split, about 1:30 Chrome and 1:10 app:

| Time | Scene | Voice-over idea |
|---|---|---|
| 0:00 to 0:12 | Problem: a German contract paragraph, cursor over it. | Same opening as below. |
| 0:12 to 0:40 | Chrome: right-click, on-device result with the green label. | Gemini Nano in Chrome through Firebase AI Logic. |
| 0:40 to 1:00 | Chrome: Alt+Shift+L over a sign; Korean target with *Gemini Nano + Chrome Translator*. | Images and languages Nano cannot output, still on device. |
| 1:00 to 1:30 | Chrome: consent card, *Use cloud once*, blue cloud label. | Cloud only after a yes, with the reason and the size of what is sent. |
| 1:30 to 1:55 | Mac: select text in another app, *Services > Translate and explain with Lucido Lens*. Result with *Apple Foundation Models*. Drop a Japanese sign photo: read on device, answered on device. | Same product on the Mac: Apple's on-device model first, through the Firebase AI Logic hybrid session. The image never leaves the Mac. |
| 1:55 to 2:20 | iPhone (simulator or device): an insurance denial. Card: *declined under Apple's safety rules*. *Use cloud once*, Gemini answers. | When Apple's model declines or the text is too long, the app says exactly why before anything is sent. |
| 2:20 to 2:45 | Code: `decideRoute` in TypeScript and Swift side by side, then `.hybridModel(primary: .systemModel, secondary: .geminiModel)`. | One privacy router, two platforms, tested. |
| 2:45 to 3:00 | Both apps on screen, title card "Lucido Lens". | Closing line. |

## Chrome-only plan (first draft)

Format: screen recording of Chrome with the side panel open, voice-over in English (Korean subtitles optional). 1920x1080, browser zoom 110% so panel text is readable. Hide bookmarks bar and other extensions.

Prepare before recording:
- Load the `dist` build. Gemini Nano downloaded (status line says *On-device AI ready*).
- Tabs: (1) a German rental contract page or a German news article, (2) a page with an image that contains foreign text (for example a photo of a Japanese or German sign), (3) an English insurance or hospital FAQ page.
- Settings: Explain in = English, Privacy mode = Ask before using the cloud. "Always allow" not set.
- For scene 6, turn on Wi-Fi off/airplane mode is optional; only show it if it works on the recording machine.

## Scenes and script

| Time | Scene (what to show) | Voice-over |
|---|---|---|
| 0:00 to 0:15 | Tab 1, a dense German contract paragraph. Cursor hovers over it. | "You get a contract, a letter or a form in a language you don't read well. Pasting it into a chatbot sends it to a server. Lucido Lens keeps it on your device." |
| 0:15 to 0:45 | Select the paragraph, right-click, *Translate and explain*. Side panel opens, shows *Running on this device*, then the result. Zoom on the green label *Processed on this device, Gemini Nano, x s*. Scroll through Translation, In plain words, Key terms. | "Select, right-click, translate and explain. Firebase AI Logic runs this on Gemini Nano inside Chrome. The label shows where it ran. Nothing was sent to a server." |
| 0:45 to 1:10 | Tab 2. Press Alt+Shift+L, drag over the sign in the image. Result appears, again on device. Open *Selected image* to show the crop. | "Text inside images works too. Alt+Shift+L, drag over any part of the page. The crop is made locally and Nano reads it." |
| 1:10 to 1:40 | Open Settings, switch *Explain in* to 한국어. Back to the main view; the status line shows the chain hint. Explain the same German paragraph. Label: *Gemini Nano + Chrome Translator*. | "Nano can't answer in Korean yet. Instead of sending Korean users to the cloud, Lucido Lens asks Nano in English and translates the answer with Chrome's on-device translator. Still private." |
| 1:40 to 2:10 | Settings, *Explain in* = a language that is unavailable on device and has no translator on this machine (check before recording which one gives the consent card), or use a machine without Nano. Explain tab 3 text. Consent card appears: reason, "(N characters) will be sent". Click *Use cloud once*. Blue label *Processed in the cloud, gemini-3.5-flash-lite*. | "When the device can't do it, Lucido Lens asks first. It tells you why and exactly what would be sent. Only after you say yes does Firebase AI Logic send it to Gemini in the cloud, protected by App Check." |
| 2:10 to 2:30 | Settings, show the three privacy modes. Select *On-device only*, retry the same request: *Not processed*, nothing sent. | "Prefer never to use the cloud? On-device only means exactly that. The rule is enforced in code and covered by tests." |
| 2:30 to 2:50 | Quick cut to `src/lib/router.ts` and the README hybrid flow diagram. | "Under the hood: one routing function picks ONLY_ON_DEVICE, ONLY_IN_CLOUD or PREFER_ON_DEVICE from your privacy mode and the device's real availability. Remote Config sets the cloud model." |
| 2:50 to 3:00 | Side panel with a finished result; title card "Lucido Lens for Chrome". | "Lucido Lens. Understand anything on the web, privately by default." |

## Shot checklist
- [ ] On-device text result with green label visible and readable
- [ ] Area selection overlay and image result
- [ ] Korean chain result with *Gemini Nano + Chrome Translator*
- [ ] Consent card, then cloud result with blue label
- [ ] On-device only blocked state
- [ ] Code and diagram, 5 seconds or less each
- [ ] Total length under 3:00, no personal data (emails, names, account pages) on screen
