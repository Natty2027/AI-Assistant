import Foundation

/// What Hera says about AI, in one place, so the consent card, Settings and the drafts all say
/// the same thing as the Privacy Policy (server/pages.ts). App Store guideline 5.1.2(i): name the
/// AI provider, say what is sent, and ask before the first request.
enum AIDisclosure {
    /// The "Allow AI" card, shown before the first request.
    static let consent = "Hera uses AI from Anthropic (Claude) to write and plan. When you ask for something, your request is sent to Anthropic, with what's needed for it: things Hera remembers about your business, your upcoming events and reminders if you let Hera see your calendar, a text you share, and Outlook emails if you let Hera read them. Your photos, contacts and voice recordings aren't sent to Anthropic. Nothing is published or changed until you approve it, and you can turn this off in Settings."

    /// Settings → AI.
    static let settings = "Your requests, and what's needed for them (things Hera remembers, your upcoming events and reminders if you let Hera see your calendar, texts you share, and Outlook emails if you let Hera read them), are sent to Claude, by Anthropic, to write and plan. Photos, contacts and audio aren't sent to Anthropic: your voice is recognized on this device. Rewrites and quick replies use Apple Intelligence on this device. You can turn this off at any time."

    /// Near everything Hera made, before it's shared, approved or sent.
    static let reviewNote = "Made with AI. Check names, dates, prices and wording before you post or send it."
}

/// Someone who says they may hurt themselves is always told where to get help, even when Hera
/// can't answer (not signed in, AI off, offline). The server does the same for every reply
/// (server/agent/safety.ts); the phrases here are the same tight list.
enum CrisisSupport {
    static let resources = "If you're thinking about hurting yourself, please reach out now: you don't have to go through this alone. In the US, call or text 988 to reach the Suicide and Crisis Lifeline, any time. Outside the US, findahelpline.com lists free local lines. If you're in danger right now, call 911 or your local emergency number."

    private static let phrases: [String] = [
        #"\bkill(?:ing)? myself\b"#,
        #"\bsuicidal\b"#,
        #"\b(?:commit(?:ting)?|attempt(?:ing|ed)?|thinking (?:about|of)|thought about|considering|contemplating) suicide\b"#,
        #"\b(?:end|ending|take|taking) my (?:own )?life\b"#,
        #"\bself[- ]?harm(?:ing)?\b"#,
        #"\b(?:want|wanna|going|gonna|planning|plan|trying|tried|urge|thinking about|thought about) (?:to )?(?:hurt|harm|cut)(?:ing)? myself\b"#,
        #"\b(?:i|i'm|im|i am|i've been|ive been) (?:hurting|harming) myself\b"#,
        #"\b(?:i|i really|i just) (?:want|wanna) to die\b"#,
        #"\bi wanna die\b"#,
        #"\bi wish i (?:was|were) dead\b"#,
        #"\bbetter off dead\b"#,
        #"\bdon'?t want to (?:live|be alive) any ?more\b"#,
        #"\b(?:no|no more) reason to (?:live|go on)\b"#,
    ]

    /// True when the person's own words say they may be in crisis.
    static func mentionsCrisis(_ text: String) -> Bool {
        let said = text.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return phrases.contains { said.range(of: $0, options: .regularExpression) != nil }
    }

    /// `message`, with the resources added when the person's words call for them.
    static func adding(to message: String, said: String) -> String {
        mentionsCrisis(said) ? "\(message) \(resources)" : message
    }
}
