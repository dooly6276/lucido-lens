import Foundation
import FirebaseCore
import FirebaseAppCheck
import FirebaseAILogic
import FirebaseRemoteConfig

/// Firebase setup: App Check before anything else, then Firebase AI Logic and Remote Config.
enum FirebaseSetup {
    /// Defaults used until (or if never) Remote Config answers. Same keys as the Chrome build.
    static let defaults: [String: NSObject] = [
        "cloud_model": "gemini-3.5-flash-lite" as NSString,
        "max_input_chars": 6000 as NSNumber,
    ]

    static func configure() {
        // App Check is required by the hackathon and protects the Gemini API from abuse.
        // Development and judging builds use a registered debug token. The token comes from the
        // untracked Local.xcconfig through Info.plist, never from source control. The debug
        // provider reads it from the `AppCheckDebugToken` environment variable.
        if let token = Bundle.main.object(forInfoDictionaryKey: "LLAppCheckDebugToken") as? String,
           !token.isEmpty, !token.hasPrefix("$(") {
            setenv("AppCheckDebugToken", token, 1)
        }
        AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
        FirebaseApp.configure()

        let rc = RemoteConfig.remoteConfig()
        let settings = RemoteConfigSettings()
        settings.minimumFetchInterval = 6 * 60 * 60
        rc.configSettings = settings
        rc.setDefaults(defaults)
    }

    static var ai: FirebaseAI { FirebaseAI.firebaseAI(backend: .googleAI()) }

    struct Runtime: Sendable {
        var cloudModel: String
        var maxInputChars: Int
    }

    /// Remote Config lets the cloud model and limits change without a new app release.
    static func loadRuntime() async -> Runtime {
        let rc = RemoteConfig.remoteConfig()
        _ = try? await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { _ = try await rc.fetchAndActivate() }
            group.addTask { try await Task.sleep(for: .seconds(2.5)) }
            try await group.next()
            group.cancelAll()
        }
        let model = rc.configValue(forKey: "cloud_model").stringValue
        let maxChars = rc.configValue(forKey: "max_input_chars").numberValue.intValue
        return Runtime(
            cloudModel: model.isEmpty ? "gemini-3.5-flash-lite" : model,
            maxInputChars: maxChars > 0 ? maxChars : 6000
        )
    }
}
