/** UI strings. English is the default; Korean is the second supported UI language. */
const en = {
  appName: 'Lucido Lens',
  settings: 'Settings',
  back: 'Back',
  deviceReady: 'On-device AI ready',
  deviceDownloadable: 'On-device AI not downloaded',
  deviceDownloading: 'Downloading on-device AI',
  deviceUnavailable: 'On-device AI not available on this device',
  deviceNoApi: 'On-device AI not supported in this browser',
  deviceUnsupportedLang: 'On-device AI does not support this language yet',
  chainHint: 'Gemini Nano answers in English, then Chrome translates it on this device.',
  download: 'Download',
  downloadHint: 'Gemini Nano is downloaded once by Chrome and runs offline after that.',
  inputPlaceholder: 'Paste text to translate and explain',
  explain: 'Translate and explain',
  selectArea: 'Select area',
  chooseImage: 'Choose image',
  clear: 'Clear',
  emptyTitle: 'Select text on any page',
  emptyBody: 'Right-click selected text or an image and choose Lucido Lens. Press Alt+Shift+L to select an area of the page.',
  working: 'Working on it',
  workingDevice: 'Running on this device',
  workingCloud: 'Running in the cloud',
  sourceDevice: 'Processed on this device',
  sourceCloud: 'Processed in the cloud',
  sourceDeviceNote: 'Nothing was sent to a server.',
  sourceCloudNote: 'Sent to Gemini through Firebase AI Logic.',
  original: 'Original',
  translation: 'Translation',
  plain: 'In plain words',
  terms: 'Key terms',
  copy: 'Copy',
  copied: 'Copied',
  imageInput: 'Selected image',
  consentTitle: 'Use the cloud for this request?',
  consentNoApi: 'This browser does not support on-device AI.',
  consentUnavailable: 'On-device AI is not available for this language or content on this device.',
  consentNotDownloaded: 'On-device AI has not been downloaded yet.',
  consentDeviceFailed: 'On-device AI could not complete this request.',
  consentWhatText: 'The selected text ({n} characters) will be sent to Gemini through Firebase AI Logic. It is not stored by Lucido Lens.',
  consentWhatImage: 'The selected image will be sent to Gemini through Firebase AI Logic. It is not stored by Lucido Lens.',
  useCloudOnce: 'Use cloud once',
  alwaysAllow: 'Always allow',
  cancel: 'Cancel',
  downloadInstead: 'Download on-device AI',
  blockedTitle: 'Not processed',
  blockedBody: 'Privacy mode is set to On-device only, and on-device AI is not available. Change the privacy mode in Settings to use the cloud.',
  needsDownloadBody: 'Privacy mode is set to On-device only. Download on-device AI to continue.',
  canceled: 'Canceled. Nothing was sent.',
  errorTitle: 'Something went wrong',
  errorRetry: 'Try again',
  errorQuota: 'The cloud model is busy or over its free quota. Try again in a minute.',
  errorAppCheck: 'App Check failed, so the cloud request was refused.',
  errorConfig: 'Firebase is not configured for this build.',
  errorTooLong: 'The text is long, so only the first {n} characters were used.',
  errorNoText: 'Enter or select some text first.',
  errorCapture: 'This page cannot be captured. Chrome blocks capture on its own pages and the Web Store.',
  setLanguage: 'Explain in',
  setPrivacy: 'Privacy mode',
  privDevice: 'On-device only',
  privDeviceDesc: 'Never sends text or images off this device.',
  privAsk: 'Ask before using the cloud',
  privAskDesc: 'Uses on-device AI and asks each time a request needs the cloud.',
  privAuto: 'Use the cloud when needed',
  privAutoDesc: 'Uses on-device AI when ready, otherwise the cloud without asking.',
  alwaysAllowedNote: 'Cloud requests are always allowed.',
  resetConsent: 'Ask again',
  setUiLanguage: 'Display language',
  uiAuto: 'Same as browser',
  modelLine: 'Cloud model: {m}',
  about: 'Lucido Lens runs Gemini Nano in Chrome first. Text and images leave this device only when the privacy mode allows it.',
  timing: '{s} s',
};

export type StringKey = keyof typeof en;

const ko: Record<StringKey, string> = {
  appName: 'Lucido Lens',
  settings: '설정',
  back: '뒤로',
  deviceReady: '기기 내 AI 사용 가능',
  deviceDownloadable: '기기 내 AI 다운로드 필요',
  deviceDownloading: '기기 내 AI 다운로드 중',
  deviceUnavailable: '이 기기에서 기기 내 AI 사용 불가',
  deviceNoApi: '이 브라우저에서 기기 내 AI 미지원',
  deviceUnsupportedLang: '기기 내 AI가 아직 이 언어를 지원하지 않음',
  chainHint: 'Gemini Nano가 영어로 답하고, Chrome이 이 기기에서 번역합니다.',
  download: '다운로드',
  downloadHint: 'Gemini Nano는 Chrome이 한 번 다운로드하며, 이후에는 인터넷 연결 없이 실행됩니다.',
  inputPlaceholder: '번역하고 설명할 글을 붙여 넣어 주세요',
  explain: '번역 및 설명',
  selectArea: '영역 선택',
  chooseImage: '이미지 선택',
  clear: '초기화',
  emptyTitle: '페이지에서 글을 선택해 주세요',
  emptyBody: '선택한 글이나 이미지를 마우스 오른쪽 버튼으로 클릭한 뒤 Lucido Lens를 선택해 주세요. 페이지 영역을 선택하려면 Alt+Shift+L 키를 눌러 주세요.',
  working: '처리 중',
  workingDevice: '이 기기에서 처리 중',
  workingCloud: '클라우드에서 처리 중',
  sourceDevice: '이 기기에서 처리됨',
  sourceCloud: '클라우드에서 처리됨',
  sourceDeviceNote: '서버로 전송된 내용이 없습니다.',
  sourceCloudNote: 'Firebase AI Logic을 통해 Gemini로 전송되었습니다.',
  original: '원문',
  translation: '번역',
  plain: '쉬운 설명',
  terms: '주요 용어',
  copy: '복사',
  copied: '복사됨',
  imageInput: '선택한 이미지',
  consentTitle: '이 요청에 클라우드를 사용하시겠습니까?',
  consentNoApi: '이 브라우저는 기기 내 AI를 지원하지 않습니다.',
  consentUnavailable: '이 기기에서는 이 언어나 내용에 기기 내 AI를 사용할 수 없습니다.',
  consentNotDownloaded: '기기 내 AI가 아직 다운로드되지 않았습니다.',
  consentDeviceFailed: '기기 내 AI가 이 요청을 처리하지 못했습니다.',
  consentWhatText: '선택한 글({n}자)이 Firebase AI Logic을 통해 Gemini로 전송됩니다. Lucido Lens는 이 내용을 저장하지 않습니다.',
  consentWhatImage: '선택한 이미지가 Firebase AI Logic을 통해 Gemini로 전송됩니다. Lucido Lens는 이 내용을 저장하지 않습니다.',
  useCloudOnce: '이번만 사용',
  alwaysAllow: '항상 허용',
  cancel: '취소',
  downloadInstead: '기기 내 AI 다운로드',
  blockedTitle: '처리하지 않음',
  blockedBody: '개인정보 보호 모드가 기기 내 처리만으로 설정되어 있고, 기기 내 AI를 사용할 수 없습니다. 클라우드를 사용하려면 설정에서 개인정보 보호 모드를 변경해 주세요.',
  needsDownloadBody: '개인정보 보호 모드가 기기 내 처리만으로 설정되어 있습니다. 계속하려면 기기 내 AI를 다운로드해 주세요.',
  canceled: '취소했습니다. 전송된 내용이 없습니다.',
  errorTitle: '문제가 발생했습니다',
  errorRetry: '다시 시도',
  errorQuota: '클라우드 모델 사용량이 많거나 무료 한도를 넘었습니다. 잠시 후 다시 시도해 주세요.',
  errorAppCheck: 'App Check 확인에 실패해 클라우드 요청이 거부되었습니다.',
  errorConfig: '이 빌드에는 Firebase 설정이 없습니다.',
  errorTooLong: '글이 길어 앞의 {n}자만 사용했습니다.',
  errorNoText: '글을 먼저 입력하거나 선택해 주세요.',
  errorCapture: '이 페이지는 캡처할 수 없습니다. Chrome 자체 페이지와 웹 스토어는 캡처가 차단되어 있습니다.',
  setLanguage: '설명 언어',
  setPrivacy: '개인정보 보호 모드',
  privDevice: '기기 내 처리만',
  privDeviceDesc: '글과 이미지를 기기 밖으로 전송하지 않습니다.',
  privAsk: '클라우드 사용 전 확인',
  privAskDesc: '기기 내 AI를 사용하고, 클라우드가 필요한 요청은 매번 확인합니다.',
  privAuto: '필요할 때 클라우드 사용',
  privAutoDesc: '기기 내 AI를 사용할 수 있으면 사용하고, 아니면 확인 없이 클라우드를 사용합니다.',
  alwaysAllowedNote: '클라우드 요청을 항상 허용하고 있습니다.',
  resetConsent: '다시 확인하기',
  setUiLanguage: '표시 언어',
  uiAuto: '브라우저 설정과 같게',
  modelLine: '클라우드 모델: {m}',
  about: 'Lucido Lens는 Chrome의 Gemini Nano를 먼저 사용합니다. 글과 이미지는 개인정보 보호 모드가 허용할 때만 기기 밖으로 전송됩니다.',
  timing: '{s}초',
};

const tables: Record<string, Record<StringKey, string>> = { en, ko };

let current: Record<StringKey, string> = en;
let currentCode = 'en';

export function browserUiLanguage(): string {
  const raw =
    (typeof chrome !== 'undefined' && chrome.i18n?.getUILanguage?.()) ||
    (typeof navigator !== 'undefined' ? navigator.language : 'en');
  return (raw || 'en').toLowerCase().split('-')[0];
}

export function setUiLanguage(code: string | 'auto'): string {
  const resolved = code === 'auto' ? browserUiLanguage() : code;
  currentCode = tables[resolved] ? resolved : 'en';
  current = tables[currentCode];
  return currentCode;
}

export function uiLanguage(): string {
  return currentCode;
}

export function t(key: StringKey, vars?: Record<string, string | number>): string {
  let s = current[key] ?? en[key];
  if (vars) for (const [k, v] of Object.entries(vars)) s = s.replace(`{${k}}`, String(v));
  return s;
}

export const UI_LANGUAGES = [
  { code: 'en', name: 'English' },
  { code: 'ko', name: '한국어' },
];
