import Foundation

/// UI strings. English is the default; Korean is the second UI language.
/// Same wording as the Chrome extension (`src/lib/i18n.ts`) where the meaning is the same.
enum L {
    static var isKorean: Bool {
        (Locale.preferredLanguages.first ?? "en").hasPrefix("ko")
    }

    static func t(_ key: Key, _ args: [String: String] = [:]) -> String {
        var s = (isKorean ? ko[key] : nil) ?? en[key] ?? key.rawValue
        for (k, v) in args { s = s.replacingOccurrences(of: "{\(k)}", with: v) }
        return s
    }

    enum Key: String {
        case settings, done
        case deviceReady, deviceNotReady, deviceNotEnabled, deviceNotEligible
        case inputPlaceholder, explain, chooseImage, paste, clear
        case emptyTitle, emptyBodyMac, emptyBodyPhone
        case working, workingDevice, workingCloud, readingImage
        case sourceDevice, sourceCloud, sourceDeviceNote, sourceCloudNote, ocrNote
        case translationDownloadNote, translationDownload
        case original, translation, plain, terms, copy, copied, imageInput
        case consentTitle, consentNotEligible, consentNotEnabled, consentNotReady
        case consentLanguage, consentTooLong, consentDeviceFailed, consentDeclined, consentWhatText, consentImageStays
        case useCloudOnce, alwaysAllow, cancel
        case blockedTitle, blockedBody, blockedFailedBody, retry, setupNotEnabled, setupNotEnabledPhone, setupNotReady
        case truncated
        case canceled, errorTitle, errorQuota, errorAppCheck, errorNoText, errorNoTextInImage, errorGeneric
        case setLanguage, setPrivacy, privDevice, privDeviceDesc, privAsk, privAskDesc, privAuto, privAutoDesc
        case alwaysAllowedNote, resetConsent, modelLine, about, timing
    }

    static let en: [Key: String] = [
        .settings: "Settings",
        .done: "Done",
        .deviceReady: "On-device AI ready",
        .deviceNotReady: "On-device AI is downloading",
        .deviceNotEnabled: "Apple Intelligence is turned off",
        .deviceNotEligible: "On-device AI not available on this device",
        .inputPlaceholder: "Paste text to translate and explain",
        .explain: "Translate and explain",
        .chooseImage: "Choose image",
        .paste: "Paste",
        .clear: "Clear",
        .emptyTitle: "Translate and explain anything you read",
        .emptyBodyMac: "Paste text, choose an image, or drop one here. In any app, select text and choose Services > Translate and explain with Lucido Lens.",
        .emptyBodyPhone: "Paste text or choose a photo of a letter, sign or form.",
        .working: "Working on it",
        .workingDevice: "Running on this device",
        .workingCloud: "Running in the cloud",
        .readingImage: "Reading text in the image on this device",
        .sourceDevice: "Processed on this device",
        .sourceCloud: "Processed in the cloud",
        .sourceDeviceNote: "Nothing was sent to a server.",
        .sourceCloudNote: "Sent to Gemini through Firebase AI Logic.",
        .ocrNote: "Text was read from the image on this device. The image was not sent.",
        .translationDownloadNote: "Download the language for Apple's on-device translation to get a more accurate translation.",
        .translationDownload: "Download language",
        .original: "Original",
        .translation: "Translation",
        .plain: "In plain words",
        .terms: "Key terms",
        .copy: "Copy",
        .copied: "Copied",
        .imageInput: "Selected image",
        .consentTitle: "Use the cloud for this request?",
        .consentNotEligible: "This device does not support Apple Intelligence.",
        .consentNotEnabled: "Apple Intelligence is turned off on this device.",
        .consentNotReady: "The on-device model is still downloading.",
        .consentLanguage: "On-device AI does not support {lang} yet.",
        .consentTooLong: "This text is too long for on-device AI ({tokens} of {limit} tokens).",
        .consentDeviceFailed: "On-device AI could not complete this request.",
        .consentDeclined: "On-device AI declined to process this text under Apple's safety rules.",
        .consentWhatText: "The text ({n} characters) will be sent to Gemini through Firebase AI Logic. It is not stored by Lucido Lens.",
        .consentImageStays: "Only the text read from the image is sent. The image stays on this device.",
        .useCloudOnce: "Use cloud once",
        .alwaysAllow: "Always allow",
        .cancel: "Cancel",
        .blockedTitle: "Not processed",
        .blockedFailedBody: "On-device AI did not respond to this request. Try again. To use the cloud, change the privacy mode in Settings.",
        .retry: "Try again",
        .blockedBody: "Privacy mode is set to On-device only, and on-device AI cannot handle this request. Change the privacy mode in Settings to use the cloud.",
        .setupNotEnabled: "Privacy mode is set to On-device only. Turn on Apple Intelligence in System Settings to continue.",
        .setupNotEnabledPhone: "Privacy mode is set to On-device only. Turn on Apple Intelligence in Settings to continue.",
        .setupNotReady: "Privacy mode is set to On-device only. The on-device model is still downloading. Try again in a few minutes.",
        .truncated: "The text is long, so only the first {n} characters were used.",
        .canceled: "Canceled. Nothing was sent.",
        .errorTitle: "Something went wrong",
        .errorQuota: "The cloud model is busy or over its free quota. Try again in a minute.",
        .errorAppCheck: "App Check failed, so the cloud request was refused.",
        .errorNoText: "Enter some text or choose an image first.",
        .errorNoTextInImage: "No readable text was found in this image.",
        .errorGeneric: "The request could not be completed. Try again.",
        .setLanguage: "Explain in",
        .setPrivacy: "Privacy mode",
        .privDevice: "On-device only",
        .privDeviceDesc: "Never sends text or images off this device.",
        .privAsk: "Ask before using the cloud",
        .privAskDesc: "Uses on-device AI and asks each time a request needs the cloud.",
        .privAuto: "Use the cloud when needed",
        .privAutoDesc: "Uses on-device AI when ready, otherwise the cloud without asking.",
        .alwaysAllowedNote: "Cloud requests are always allowed.",
        .resetConsent: "Ask again",
        .modelLine: "Cloud model: {m}",
        .about: "Lucido Lens runs Apple's on-device model first. Text leaves this device only when the privacy mode allows it, and images never do.",
        .timing: "{s} s",
    ]

    static let ko: [Key: String] = [
        .settings: "설정",
        .done: "완료",
        .deviceReady: "온디바이스 AI 사용 가능",
        .deviceNotReady: "온디바이스 AI 다운로드 중",
        .deviceNotEnabled: "Apple Intelligence 꺼짐",
        .deviceNotEligible: "온디바이스 AI를 지원하지 않는 기기",
        .inputPlaceholder: "번역하고 설명할 텍스트를 붙여넣어 주세요",
        .explain: "번역 및 설명",
        .chooseImage: "이미지 선택",
        .paste: "붙여넣기",
        .clear: "입력 내용 삭제",
        .emptyTitle: "외국어 글을 번역하고 쉽게 설명합니다",
        .emptyBodyMac: "텍스트를 붙여넣거나 이미지를 선택해 주세요. 다른 앱에서는 텍스트를 선택한 후 서비스 > Lucido Lens로 번역 및 설명을 클릭해 주세요.",
        .emptyBodyPhone: "텍스트를 붙여넣거나 안내문, 표지판, 서류 사진을 선택해 주세요.",
        .working: "처리 중",
        .workingDevice: "이 기기에서 처리 중",
        .workingCloud: "클라우드에서 처리 중",
        .readingImage: "이 기기에서 이미지의 텍스트를 인식하는 중",
        .sourceDevice: "이 기기에서 처리됨",
        .sourceCloud: "클라우드에서 처리됨",
        .sourceDeviceNote: "서버로 전송된 내용이 없습니다.",
        .sourceCloudNote: "Firebase AI Logic을 통해 Gemini로 전송되었습니다.",
        .ocrNote: "이미지의 텍스트는 이 기기에서 인식되었습니다. 이미지는 전송되지 않았습니다.",
        .translationDownloadNote: "Apple 기기 번역 언어를 다운로드하면 더 정확하게 번역합니다.",
        .translationDownload: "언어 다운로드",
        .original: "원문",
        .translation: "번역",
        .plain: "쉬운 설명",
        .terms: "주요 용어",
        .copy: "복사",
        .copied: "복사됨",
        .imageInput: "선택한 이미지",
        .consentTitle: "이 요청에 클라우드를 사용하시겠습니까?",
        .consentNotEligible: "이 기기는 Apple Intelligence를 지원하지 않습니다.",
        .consentNotEnabled: "이 기기에서 Apple Intelligence가 꺼져 있습니다.",
        .consentNotReady: "온디바이스 AI를 다운로드하고 있습니다.",
        .consentLanguage: "온디바이스 AI는 아직 설명 언어({lang})를 지원하지 않습니다.",
        .consentTooLong: "텍스트가 길어 온디바이스 AI로 처리할 수 없습니다({tokens}/{limit} 토큰).",
        .consentDeviceFailed: "온디바이스 AI로 이 요청을 처리할 수 없습니다.",
        .consentDeclined: "Apple 안전 기준에 따라 온디바이스 AI가 이 텍스트를 처리하지 않았습니다.",
        .consentWhatText: "텍스트({n}자)가 Firebase AI Logic을 통해 Gemini로 전송됩니다. Lucido Lens는 이 내용을 저장하지 않습니다.",
        .consentImageStays: "이미지에서 인식한 텍스트만 전송됩니다. 이미지는 전송되지 않습니다.",
        .useCloudOnce: "이번만 허용",
        .alwaysAllow: "항상 허용",
        .cancel: "취소",
        .blockedTitle: "처리할 수 없음",
        .blockedFailedBody: "온디바이스 AI가 이 요청에 응답하지 않았습니다. 다시 시도해 주세요. 클라우드를 사용하려면 설정에서 개인정보 보호 모드를 변경해 주세요.",
        .retry: "다시 시도",
        .blockedBody: "개인정보 보호 모드가 '기기에서만 처리'로 설정되어 있고, 온디바이스 AI로 이 요청을 처리할 수 없습니다. 클라우드를 사용하려면 설정에서 개인정보 보호 모드를 변경해 주세요.",
        .setupNotEnabled: "개인정보 보호 모드가 '기기에서만 처리'로 설정되어 있습니다. 계속하려면 시스템 설정에서 Apple Intelligence를 켜 주세요.",
        .setupNotEnabledPhone: "개인정보 보호 모드가 '기기에서만 처리'로 설정되어 있습니다. 계속하려면 설정 앱에서 Apple Intelligence를 켜 주세요.",
        .setupNotReady: "개인정보 보호 모드가 '기기에서만 처리'로 설정되어 있습니다. 온디바이스 AI를 다운로드하고 있습니다. 잠시 후 다시 시도해 주세요.",
        .truncated: "텍스트가 길어 앞부분 {n}자만 처리했습니다.",
        .canceled: "취소되었습니다. 전송된 내용은 없습니다.",
        .errorTitle: "문제가 발생했습니다",
        .errorQuota: "클라우드 사용량이 많거나 무료 사용 한도를 초과했습니다. 잠시 후 다시 시도해 주세요.",
        .errorAppCheck: "보안 확인에 실패해 클라우드 요청이 거부되었습니다.",
        .errorNoText: "텍스트를 입력하거나 이미지를 선택해 주세요.",
        .errorNoTextInImage: "이미지에서 인식된 텍스트가 없습니다.",
        .errorGeneric: "요청을 처리하지 못했습니다. 다시 시도해 주세요.",
        .setLanguage: "설명 언어",
        .setPrivacy: "개인정보 보호 모드",
        .privDevice: "기기에서만 처리",
        .privDeviceDesc: "텍스트와 이미지를 기기 밖으로 전송하지 않습니다.",
        .privAsk: "클라우드 사용 전 확인",
        .privAskDesc: "온디바이스 AI를 사용하고, 클라우드가 필요한 요청은 매번 확인합니다.",
        .privAuto: "필요할 때 클라우드 사용",
        .privAutoDesc: "온디바이스 AI를 우선 사용하고, 사용할 수 없으면 확인 없이 클라우드를 사용합니다.",
        .alwaysAllowedNote: "클라우드 사용이 항상 허용되어 있습니다.",
        .resetConsent: "항상 허용 해제",
        .modelLine: "클라우드 모델: {m}",
        .about: "Lucido Lens는 Apple 온디바이스 모델을 우선 사용합니다. 텍스트는 개인정보 보호 모드가 허용할 때만 기기 밖으로 전송되고, 이미지는 전송되지 않습니다.",
        .timing: "{s}초",
    ]
}
