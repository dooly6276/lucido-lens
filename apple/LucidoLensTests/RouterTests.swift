import Testing
import CoreGraphics
@testable import Lucido_Lens

/// The privacy promise as tests: same cases as tests/router.test.ts in the Chrome build.
struct RouterTests {
    static let allStatuses: [DeviceStatus] = [.available, .notReady, .notEnabled, .notEligible, .unsupportedLanguage, .tooLong]

    @Test(arguments: allStatuses, [false, true])
    func deviceOnlyNeverReachesTheCloud(status: DeviceStatus, failed: Bool) {
        for always in [false, true] {
            let r = decideRoute(RouteInput(policy: .deviceOnly, device: status, cloudAlwaysAllowed: always, deviceFailed: failed))
            #expect(r != .cloud && r != .hybridAuto, "device-only routed \(status) failed=\(failed) to \(r)")
        }
    }

    @Test func readyDeviceRunsOnDevice() {
        #expect(decideRoute(RouteInput(policy: .ask, device: .available, cloudAlwaysAllowed: false)) == .device)
        #expect(decideRoute(RouteInput(policy: .deviceOnly, device: .available, cloudAlwaysAllowed: false)) == .device)
    }

    @Test func askModeAsksWithTheReason() {
        #expect(decideRoute(RouteInput(policy: .ask, device: .tooLong, cloudAlwaysAllowed: false)) == .askConsent(.tooLong))
        #expect(decideRoute(RouteInput(policy: .ask, device: .unsupportedLanguage, cloudAlwaysAllowed: false)) == .askConsent(.unsupportedLanguage))
        #expect(decideRoute(RouteInput(policy: .ask, device: .notEnabled, cloudAlwaysAllowed: false)) == .askConsent(.notEnabled))
        #expect(decideRoute(RouteInput(policy: .ask, device: .available, cloudAlwaysAllowed: false, deviceFailed: true)) == .askConsent(.deviceFailed))
    }

    @Test func alwaysAllowSkipsTheQuestion() {
        #expect(decideRoute(RouteInput(policy: .ask, device: .notEligible, cloudAlwaysAllowed: true)) == .cloud)
        // ...but never overrides a ready device.
        #expect(decideRoute(RouteInput(policy: .ask, device: .available, cloudAlwaysAllowed: true)) == .device)
    }

    @Test func autoHandsOffToTheSDK() {
        #expect(decideRoute(RouteInput(policy: .auto, device: .available, cloudAlwaysAllowed: false)) == .hybridAuto)
        #expect(decideRoute(RouteInput(policy: .auto, device: .notEnabled, cloudAlwaysAllowed: false)) == .hybridAuto)
        // Requests the device cannot take go straight to the cloud instead of failing first.
        #expect(decideRoute(RouteInput(policy: .auto, device: .tooLong, cloudAlwaysAllowed: false)) == .cloud)
        #expect(decideRoute(RouteInput(policy: .auto, device: .available, cloudAlwaysAllowed: false, deviceFailed: true)) == .cloud)
    }

    @Test func deviceOnlyOffersSetupWhenTheUserCanFixIt() {
        #expect(decideRoute(RouteInput(policy: .deviceOnly, device: .notEnabled, cloudAlwaysAllowed: false)) == .needsSetup(.notEnabled))
        #expect(decideRoute(RouteInput(policy: .deviceOnly, device: .notReady, cloudAlwaysAllowed: false)) == .needsSetup(.notReady))
        #expect(decideRoute(RouteInput(policy: .deviceOnly, device: .notEligible, cloudAlwaysAllowed: false)) == .blocked(.notEligible))
        #expect(decideRoute(RouteInput(policy: .deviceOnly, device: .tooLong, cloudAlwaysAllowed: false)) == .blocked(.tooLong))
    }
}

struct DeclinedTests {
    @Test func declinedTextAsksWithItsOwnReason() {
        let r = decideRoute(RouteInput(policy: .ask, device: .available, cloudAlwaysAllowed: false, deviceFailed: true, deviceDeclined: true))
        #expect(r == .askConsent(.deviceDeclined))
        let d = decideRoute(RouteInput(policy: .deviceOnly, device: .available, cloudAlwaysAllowed: true, deviceFailed: true, deviceDeclined: true))
        #expect(d == .blocked(.deviceDeclined))
    }
}

struct TermFilterTests {
    @Test func dropsTermsThatAreNotInTheOriginal() {
        let terms = [Term(term: "Mieter", meaning: "임차인"), Term(term: "Schnittstelle", meaning: "§ 7"), Term(term: "auszug", meaning: "퇴거")]
        let kept = Explainer.keepTermsFromOriginal(terms, original: "Der Mieter ist verpflichtet, die Wohnung bei Auszug ...")
        #expect(kept.map(\.term) == ["Mieter", "auszug"])
    }

    @Test func dropsTermsWithoutLetters() {
        let terms = [Term(term: "§ 7", meaning: "§ 7 조항"), Term(term: "Maßgabe", meaning: "기준")]
        let kept = Explainer.keepTermsFromOriginal(terms, original: "nach Maßgabe von § 7 durchzuführen")
        #expect(kept.map(\.term) == ["Maßgabe"])
    }
}

struct OCRJoinTests {
    private func line(_ t: String, _ w: CGFloat) -> (text: String, rect: CGRect) { (t, CGRect(x: 0, y: 0, width: w, height: 0.05)) }

    @Test func joinsWrappedJapaneseWithoutSpace() {
        let out = OCR.joinWrapped([line("お知らせ", 0.2), line("本日は全館点検のため、ご入館をお", 0.9), line("断りしております。", 0.5)])
        #expect(out == "お知らせ\n本日は全館点検のため、ご入館をお断りしております。")
    }

    @Test func joinsWrappedLatinWithSpaceAndHyphen() {
        let out = OCR.joinWrapped([line("Mitteilung", 0.2), line("Der Mieter ist verpflichtet, die", 0.9), line("Wohnung zu übergeben. Schönheits-", 0.88), line("reparaturen sind durchzuführen.", 0.6)])
        #expect(out == "Mitteilung\nDer Mieter ist verpflichtet, die Wohnung zu übergeben. Schönheitsreparaturen sind durchzuführen.")
    }

    @Test func keepsBreakAfterSentenceEnd() {
        let out = OCR.joinWrapped([line("Return in 4 weeks.", 0.9), line("Call us.", 0.3)])
        #expect(out == "Return in 4 weeks.\nCall us.")
    }
}

/// Vertical text as in manga: boxes in pixels (y grows upward), measured from Vision on
/// demo/manga-vertical-ja.png, given in a shuffled order like Vision returns them.
struct OCRVerticalTests {
    private func col(_ t: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> OCR.Line { (t, CGRect(x: x, y: y, width: w, height: h)) }
    private var page: [OCR.Line] {
        [col("治ってしまった", 225, 238, 28, 242), col("健太郎", 639, 525, 34, 98), col("お前がくれた", 351, 273, 30, 208),
         col("もう手遅れなんだよ", 684, 322, 32, 298), col("とっくに", 270, 343, 26, 136), col("見事な一撃も", 306, 273, 36, 210)]
    }

    @Test func readsColumnsRightToLeftOneLinePerBubble() {
        #expect(OCR.layout(page) == "もう手遅れなんだよ健太郎\nお前がくれた見事な一撃もとっくに治ってしまった")
    }

    @Test func dropsFurigana() {
        let withRuby = page + [col("けんたろう", 675, 525, 11, 98)]
        #expect(OCR.layout(withRuby) == "もう手遅れなんだよ健太郎\nお前がくれた見事な一撃もとっくに治ってしまった")
    }

    @Test func readsRowsTopToBottom() {
        // The same two bubbles moved into a lower panel come after the top panel's bubble.
        let lower = page.map { col($0.text, $0.rect.minX, $0.rect.minY - 700, $0.rect.width, $0.rect.height) }
        let top = [col("上の段です", 500, 900, 32, 200)]
        #expect(OCR.layout(lower + top).hasPrefix("上の段です\n"))
    }

    @Test func readsTheRightColumnOfAPanelFirst() {
        // 11-28 page: a lower bubble on the right was read after a higher one on the left.
        let lines = [col("この目で見た実物だからこそ", 165, 1150, 30, 260), col("絵を描くって大変なんだ", 670, 700, 30, 280),
                     col("そんなに大変な思いしないといけないなんて", 665, 1110, 30, 380), col("絵として描き出したときに", 60, 1010, 30, 300)]
        let panels = [CGRect(x: 600, y: 650, width: 170, height: 900), CGRect(x: 0, y: 650, width: 350, height: 900)]
        #expect(OCR.verticalLayout(lines, panels: panels) == "そんなに大変な思いしないといけないなんて\n絵を描くって大変なんだ\nこの目で見た実物だからこそ\n絵として描き出したときに")
    }

    @Test func readsPanelByPanel() {
        // The left panel's bubble sits higher than the right panel's second bubble on the same row.
        let lines = [col("あらぁ素敵だわ", 700, 300, 30, 160), col("じゃあ次ね", 400, 100, 30, 180), col("炭治郎", 40, 220, 30, 80)]
        let panels = [CGRect(x: 360, y: 0, width: 410, height: 340), CGRect(x: 0, y: 0, width: 350, height: 340)]
        #expect(OCR.verticalLayout(lines, panels: panels) == "あらぁ素敵だわ\nじゃあ次ね\n炭治郎")
    }

    @Test func dropsWatermarksButKeepsSigns() {
        let lines = page + [col("Do not repost!", 300, 600, 120, 20), col("転載禁止", 300, 640, 80, 22), col("理科準備室", 300, 60, 200, 50)]
        let out = OCR.layout(lines)
        #expect(!out.contains("repost") && !out.contains("転載") && out.contains("理科準備室"))
    }

    @Test func tidiesDotRuns() {
        #expect(OCR.tidyDots("・兄…・…・・さん…・・") == "…兄…さん…")
        #expect(OCR.tidyDots("えーと....") == "えーと…")
        #expect(OCR.tidyDots("行け。街の人を") == "行け。街の人を")
        #expect(OCR.tidyDots("そんなの・っ！") == "そんなの…っ！")
        #expect(OCR.tidyDots("ハイキュー・名言") == "ハイキュー・名言")
    }

    @Test func keepsOneOfTwoOverlappingReadings() {
        let kept = OCR.dedupe([col("言ってることは", 100, 100, 30, 200), col("言ってることはわかる", 98, 60, 32, 260)])
        #expect(kept.map(\.text) == ["言ってることはわかる"])
    }

    @Test func horizontalTextKeepsLineOrder() {
        let lines = [col("断りしております。", 0, 100, 400, 30), col("お知らせ", 0, 200, 120, 30), col("本日は全館点検のため、ご入館をお", 0, 150, 700, 30)]
        #expect(OCR.layout(lines) == "お知らせ\n本日は全館点検のため、ご入館をお断りしております。")
    }
}
