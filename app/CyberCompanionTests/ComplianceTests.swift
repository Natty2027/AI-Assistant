import Foundation
import Testing
@testable import CyberCompanion

/// The app's side of docs/COMPLIANCE.md: crisis resources when Hera can't answer, the AI
/// disclosure naming Anthropic, and the subscription terms said before buying.
struct ComplianceTests {
    @Test func clearStatementsOfSelfHarmAreRecognized() {
        for said in ["I want to kill myself", "I've been feeling suicidal", "I want to end my life",
                     "self-harm", "I just want to die", "I don\u{2019}t want to live anymore", "I wish I was dead"] {
            #expect(CrisisSupport.mentionsCrisis(said), "\(said)")
        }
    }

    @Test func figuresOfSpeechAndTopicsDoNot() {
        for said in ["This sale is killing it", "Make a poster for our suicide prevention walk",
                     "The commute is going to kill me", "I hurt my back, move my class", "I'm cutting myself some slack today",
                     "Die-cut stickers, 50% off"] {
            #expect(!CrisisSupport.mentionsCrisis(said), "\(said)")
        }
    }

    @Test func aTurnedAwayRequestInCrisisStillSaysWhereToGetHelp() {
        let message = "First, tap Allow AI on this screen, then talk to me again."
        let helped = CrisisSupport.adding(to: message, said: "I want to kill myself")
        #expect(helped.hasPrefix(message))
        #expect(helped.contains("988"))
        #expect(helped.contains("findahelpline.com"))
        #expect(CrisisSupport.adding(to: message, said: "Write a post") == message)
    }

    @Test func theAIDisclosureNamesAnthropicAndWhatIsSent() {
        for text in [AIDisclosure.consent, AIDisclosure.settings] {
            #expect(text.contains("Anthropic"))
            #expect(text.contains("Claude"))
            #expect(text.contains("calendar"))
            #expect(text.contains("Outlook"))
        }
        #expect(AIDisclosure.reviewNote.contains("AI"))
    }

    @Test func thePaywallSaysItRenewsAndHowToCancel() {
        #expect(HeraPro.renewalTerms.contains("renews automatically"))
        #expect(HeraPro.renewalTerms.contains("24 hours"))
        #expect(HeraPro.renewalTerms.contains("free trial"))
        #expect(HeraPro.manageURL.absoluteString == "https://apps.apple.com/account/subscriptions")
    }
}
