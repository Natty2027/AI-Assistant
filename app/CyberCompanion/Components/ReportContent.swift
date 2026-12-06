import SwiftUI

/// Reporting something Hera made that's offensive, harmful or wrong (App Store guidelines 1.1 and
/// 1.2). The report goes to the server (POST /agent/report), which keeps it for review; if that
/// fails, the Support page is offered so the person can email instead.
struct ContentReport: Encodable, Hashable, Sendable {
    /// What was reported; the server's REPORT_KINDS.
    enum Kind: String, Encodable, Sendable {
        case reply, post, poster, email, text, talk, listing, other
    }

    enum Reason: String, CaseIterable, Identifiable, Sendable {
        case offensive = "Offensive or harmful"
        case wrong = "Wrong or misleading"
        case other = "Something else"
        var id: Self { self }
    }

    let kind: Kind
    let text: String
    let reason: String

    /// The server keeps at most 2,000 characters; there's no need to send more.
    static let maxLength = 2000

    init(kind: Kind, text: String, reason: Reason) {
        self.kind = kind
        self.text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxLength))
        self.reason = reason.rawValue
    }

    /// Everything a run made, as plain text, for one report about all of it.
    static func text(of run: AgentRunResponse) -> String {
        var parts: [String] = []
        if !run.text.isEmpty { parts.append(run.text) }
        for poster in run.posterDrafts ?? [] {
            parts.append((["Poster: " + poster.headline] + [poster.subheadline].compactMap { $0 } + poster.details
                          + [poster.callToAction, poster.footer].compactMap { $0 }).joined(separator: "\n"))
        }
        for draft in run.drafts { parts.append("Post: " + draft.text) }
        for email in run.emailDrafts ?? [] { parts.append("Email: \(email.subject)\n\(email.body)") }
        for text in run.textDrafts ?? [] { parts.append("Text: " + text.body) }
        for proposal in run.proposals { parts.append(text(of: proposal)) }
        for change in run.scheduleChanges ?? [] { parts.append("Schedule: " + change.summary) }
        return parts.joined(separator: "\n\n")
    }

    /// A post, listing or email waiting in Review, as plain text.
    static func text(of proposal: Proposal) -> String {
        if proposal.isEmail {
            return "Email: \(proposal.emailSubject ?? "")\n\(proposal.emailBody ?? "")"
        }
        if proposal.isListing {
            return "Listing: \(proposal.listingTitle ?? "")\n\(proposal.listingDescription ?? "")"
        }
        return "Post: " + (proposal.postText ?? proposal.summary)
    }

    static func kind(of proposal: Proposal) -> Kind {
        proposal.isEmail ? .email : proposal.isListing ? .listing : .post
    }
}

/// A small "Report" button for something Hera made. Asks why, sends the report, and says it went.
struct ReportButton: View {
    let kind: ContentReport.Kind
    /// Read when the report is sent, so it's what's on screen at that moment.
    let text: () -> String

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var asking = false
    @State private var sending = false
    @State private var sent = false
    @State private var failure: String?

    init(kind: ContentReport.Kind, text: @escaping @autoclosure () -> String) {
        self.kind = kind
        self.text = text
    }

    var body: some View {
        Button {
            asking = true
        } label: {
            Label(sending ? "Sending…" : "Report", systemImage: "flag")
                .font(.footnote)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .disabled(sending || text().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .help("Report this if it's offensive, harmful or wrong")
        .accessibilityLabel("Report what Hera made")
        .confirmationDialog("What's wrong with it?", isPresented: $asking, titleVisibility: .visible) {
            ForEach(ContentReport.Reason.allCases) { reason in
                Button(reason.rawValue) { send(reason) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your report and the text it's about are sent to the Hera team to review.")
        }
        .alert("Thanks for telling us", isPresented: $sent) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("We review every report and use it to make Hera safer.")
        }
        .alert("The report didn't send", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            if let support = model.serverURL?.appending(path: "support") {
                Button("Open Support") { openURL(support) }
            }
            Button("Close", role: .cancel) {}
        } message: {
            Text("\(failure ?? "") You can email us from the Support page instead.")
        }
    }

    private func send(_ reason: ContentReport.Reason) {
        let report = ContentReport(kind: kind, text: text(), reason: reason)
        sending = true
        Task {
            defer { sending = false }
            if let problem = await model.report(report) {
                failure = problem
            } else {
                sent = true
            }
        }
    }
}
