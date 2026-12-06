import Foundation
import Testing
@testable import CyberCompanion

/// What App Review checks that code can hold (docs/APP-REVIEW.md): nothing offers Hera Pro until
/// the App Store has it on sale, services that can't be connected aren't shown, and anything Hera
/// made can be reported.
@MainActor
struct AppReviewTests {
    /* ---------------- Hera Pro only when it can be bought (3.1.1, 2.1) ---------------- */

    @Test func heraProIsNotOfferedUntilTheAppStoreHasIt() {
        let pro = HeraPro()
        #expect(!pro.isOffered)
        #expect(!pro.canUpgrade)
        pro.offerPlans()
        #expect(!pro.showPlans, "an empty plan sheet must never open")
    }

    /* ---------------- no "coming soon" connections (2.1) ---------------- */

    @Test func servicesTheServerCantConnectAreNotOffered() {
        let model = AppModel()
        #expect(model.signInAvailability == .none)
        #expect(!model.canSellOnEbay, "no eBay buttons or ideas until eBay can be connected")
        model.signInAvailability = SignInAvailability(x: false, meta: false, ebay: true, outlook: false)
        #expect(model.canSellOnEbay)
    }

    /* ---------------- reporting what Hera made (1.1, 1.2) ---------------- */

    @Test func aReportIsTrimmedToWhatTheServerKeeps() throws {
        let report = ContentReport(kind: .reply, text: "  " + String(repeating: "a", count: 2500) + "  ", reason: .offensive)
        #expect(report.text.count == ContentReport.maxLength)
        #expect(report.reason == "Offensive or harmful")
        let json = try #require(String(data: JSONEncoder().encode(report), encoding: .utf8))
        #expect(json.contains(#""kind":"reply""#))
        #expect(json.contains(#""reason":"Offensive or harmful""#))
    }

    @Test func aReportAboutARunIncludesEverythingHeraMade() throws {
        let json = #"""
        {"status":"done","text":"Here you go.","proposals":[],"tainted":false,
         "drafts":[{"id":"d1","connectionId":null,"platform":"linkedin","text":"Come to our open house","link":null,"sponsored":false,"problems":[]}],
         "emailDrafts":[{"id":"e1","to":["a@example.com"],"cc":[],"subject":"Your booking","body":"See you Saturday"}],
         "textDrafts":[{"id":"t1","to":[{"name":"Sam","number":null}],"body":"Running late"}],
         "posterDrafts":[{"id":"p1","style":"bold","headline":"Open House","details":["10 AM"],"usePhoto":false}]}
        """#
        let run = try JSONDecoder().decode(AgentRunResponse.self, from: Data(json.utf8))
        let text = ContentReport.text(of: run)
        for part in ["Here you go.", "Post: Come to our open house", "Email: Your booking", "See you Saturday",
                     "Text: Running late", "Poster: Open House", "10 AM"] {
            #expect(text.contains(part), "\(part)")
        }
    }
}
