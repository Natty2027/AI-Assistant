import StoreKit
import SwiftUI

/// Everything the assistant proposed. Nothing reaches the public until it's approved here.
struct ReviewView: View {
    /// A proposal to open, by id; cleared once it's shown (or can't be found).
    @Binding var open: String?
    @Environment(AppModel.self) private var model
    @State private var path: [Proposal] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    let pending = model.proposals.filter(\.isPending)
                    // Approved posts waiting for their time, soonest first.
                    let comingUp = model.proposals.filter(\.isScheduled).sorted { ($0.postAt ?? .distantFuture) < ($1.postAt ?? .distantFuture) }
                    let history = model.proposals.filter { !$0.isPending && !$0.isScheduled }
                    if pending.isEmpty && history.isEmpty {
                        ContentUnavailableView("Nothing to review", systemImage: "checkmark.seal",
                                               description: Text("When Hera has a post, listing or email ready to go, it appears here for you to approve."))
                            .glowCard()
                    }
                    if !pending.isEmpty {
                        group("Waiting for you", pending)
                    }
                    if !comingUp.isEmpty {
                        group("Coming up", comingUp, color: Theme.calm)
                    }
                    if !history.isEmpty {
                        group("Earlier", history, color: .secondary)
                    }
                }
                .padding(20)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .auroraBackground()
            .navigationTitle("Review")
            .navigationDestination(for: Proposal.self) { ProposalDetailView(proposal: $0) }
            .refreshable { await model.refreshProposals() }
            .toolbar {
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.refreshProposals() } }
            }
            .task { await model.refreshProposals() }
            .task(id: open) { await openRequested() }
        }
    }

    /// Opens the proposal a Lock Screen tap asked for, loading the latest first if it isn't here.
    private func openRequested() async {
        guard let id = open else { return }
        if !model.proposals.contains(where: { $0.id == id }) { await model.refreshProposals() }
        if let proposal = model.proposals.first(where: { $0.id == id }) { path = [proposal] }
        open = nil
    }

    private func group(_ title: String, _ proposals: [Proposal], color: Color = Theme.spectrum[0]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title, color: color)
            ForEach(proposals) { p in
                NavigationLink(value: p) { row(p) }
                    .buttonStyle(.plain)
            }
        }
    }

    private func row(_ p: Proposal) -> some View {
        HStack(spacing: 14) {
            IconTile(systemImage: p.icon, size: 42)
            VStack(alignment: .leading, spacing: 6) {
                Text(p.summary)
                    .font(.headline)
                    .lineLimit(2)
                Text(p.postAt.map { "\(p.label) · \(HeraTime.spoken($0))" } ?? p.label)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                StatusPill(status: p.status)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .glowCard(padding: 16)
        .contentShape(.rect)
    }
}

/// One proposal: the exact content, the rule results, and the confirmations required to approve.
struct ProposalDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.requestReview) private var requestReview
    @State private var proposal: Proposal
    @State private var confirmed: Set<String> = []
    @State private var acknowledgedTaint = false
    @State private var showPublishConfirmation = false
    @State private var isWorking = false

    init(proposal: Proposal) {
        _proposal = State(initialValue: proposal)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                content
                if !proposal.checks.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel("Checks")
                        CheckList(checks: proposal.checks).glowCard()
                    }
                }
                if proposal.isPending { decision }
                if proposal.isScheduled { scheduledCard }
                if let result = proposal.result { outcome(result) }
                if let message = model.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .glowCard(padding: 14)
                }
            }
            .padding(20)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .animation(.spring(duration: 0.4), value: proposal)
        }
        .auroraBackground()
        .navigationTitle(proposal.label)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .overlay { if isWorking { ProgressView().controlSize(.large) } }
        .sensoryFeedback(.success, trigger: proposal.status) { _, status in status == "executed" }
        .confirmationDialog(confirmationTitle, isPresented: $showPublishConfirmation, titleVisibility: .visible) {
            Button(proposal.isEmail ? "Send" : proposal.isListing ? "List it" : proposal.postAt != nil ? "Schedule" : "Publish") { Task { await publish() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(proposal.isEmail
                 ? "It's sent from your Outlook account to everyone on the To and Cc lines, exactly as you see it. A sent email can't be taken back."
                 : proposal.isListing
                 ? "It goes live on eBay at this price, and anyone can buy it. eBay's selling fees apply."
                 : proposal.postAt != nil ? "It goes out then, exactly as you see it. You can cancel it in Review until then."
                 : "Once published, anyone can see it.")
        }
    }

    private var confirmationTitle: String {
        if proposal.isEmail { return "Send this email now?" }
        if proposal.isListing { return "List this on eBay now?" }
        return proposal.postAt.map { "Post this \(HeraTime.spoken($0))?" } ?? "Publish this now?"
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            IconTile(systemImage: proposal.icon, size: 48)
            VStack(alignment: .leading, spacing: 8) {
                Text(proposal.summary).font(Theme.heading(.title2))
                StatusPill(status: proposal.status)
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(proposal.isEmail ? "Exactly what will be sent" : proposal.isListing ? "Exactly what will be listed" : "Exactly what will be posted")
            VStack(alignment: .leading, spacing: 10) {
                if proposal.isEmail {
                    email
                } else if proposal.isListing {
                    listing
                } else {
                    Text(proposal.postText ?? "")
                        .font(.body)
                        .textSelection(.enabled)
                    if let at = proposal.postAt {
                        Label("Goes out \(HeraTime.spoken(at))", systemImage: "calendar.badge.clock")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Theme.calm)
                    }
                    if let link = proposal.postLink, let url = URL(string: link) {
                        Link(destination: url) { Label(link, systemImage: "link") }
                            .font(.callout)
                    }
                }
            }
            .glowCard()
        }
    }

    /// An approved post waiting for its time: when, and a way to stop it.
    private var scheduledCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Scheduled", color: Theme.calm)
            VStack(alignment: .leading, spacing: 12) {
                if let at = proposal.postAt {
                    Label("Goes out \(HeraTime.spoken(at)), exactly as above.", systemImage: "calendar.badge.clock")
                }
                Button(role: .destructive) {
                    Task {
                        isWorking = true
                        await model.reject(proposal)
                        refreshFromModel()
                        isWorking = false
                    }
                } label: {
                    Text("Cancel this post").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(isWorking)
            }
            .glowCard()
        }
    }

    /// An email as its recipients will get it: who, the subject, the text and any invite.
    @ViewBuilder
    private var email: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
            detailRow("To", proposal.emailTo.joined(separator: ", "))
            if !proposal.emailCc.isEmpty { detailRow("Cc", proposal.emailCc.joined(separator: ", ")) }
            detailRow("Subject", proposal.emailSubject.flatMap { $0.isEmpty ? nil : $0 } ?? "(no subject)")
        }
        .font(.callout)
        .textSelection(.enabled)
        Divider()
        Text(proposal.emailBody ?? "")
            .font(.body)
            .textSelection(.enabled)
        if let invite = proposal.emailInviteName {
            Label("Attached: \(invite) (calendar invite)", systemImage: "calendar.badge.plus")
                .font(.callout)
        }
        Text("Sent from your Outlook account. A copy goes to your Sent Items.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    /// An eBay listing as buyers will see it: title, price, condition, details and description.
    @ViewBuilder
    private var listing: some View {
        Text(proposal.listingTitle ?? "")
            .font(.headline)
            .textSelection(.enabled)
        if let price = proposal.listingPrice {
            Text("$\(price)").font(Theme.heading(.title2))
        }
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
            if let condition = proposal.listingCondition { detailRow("Condition", condition) }
            if let note = proposal.listingConditionNote { detailRow("Condition notes", note) }
            if let category = proposal.listingCategory { detailRow("Category", category) }
            if let quantity = proposal.listingQuantity { detailRow("Quantity", "\(quantity)") }
            ForEach(proposal.listingSpecifics, id: \.name) { detailRow($0.name, $0.value) }
            if let zip = proposal.listingShipsFrom { detailRow("Ships from", zip) }
        }
        .font(.callout)
        Divider()
        Text(proposal.listingDescription ?? "")
            .font(.body)
            .textSelection(.enabled)
        Text("Your attached photo goes on the listing. Shipping, payment and returns use your eBay business policies.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func detailRow(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary)
            Text(value)
        }
    }

    private var decision: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Your decision")
            VStack(alignment: .leading, spacing: 16) {
                ForEach(proposal.requiredAttestations) { check in
                    Toggle(isOn: binding(for: check.id)) {
                        Text(check.message).font(.callout)
                    }
                }
                if proposal.tainted {
                    Toggle("I've checked this. It used outside content (a web page, an email or a text someone sent), and it says only what I intend.", isOn: $acknowledgedTaint)
                        .font(.callout)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(AIDisclosure.reviewNote)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    ReportButton(kind: ContentReport.kind(of: proposal), text: ContentReport.text(of: proposal))
                }
                if !proposal.canBeCarriedOut {
                    Text("There's no connected account that can publish this yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Button {
                    showPublishConfirmation = true
                } label: {
                    Label(proposal.isEmail ? "Approve and send" : proposal.isListing ? "Approve and list on eBay" : proposal.postAt != nil ? "Approve and schedule" : "Approve and publish",
                          systemImage: proposal.isEmail ? "paperplane.fill" : proposal.postAt != nil ? "calendar.badge.clock" : "checkmark.seal.fill")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(!canApprove || isWorking)

                Button(role: .destructive) {
                    Task {
                        isWorking = true
                        await model.reject(proposal)
                        refreshFromModel()
                        isWorking = false
                    }
                } label: {
                    Text("Decline").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                // The same size as Approve above it, so the two read as a pair.
                .controlSize(.large)
                .disabled(isWorking)
            }
            .glowCard()
        }
    }

    private func outcome(_ result: Proposal.Outcome) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Outcome", color: result.ok ? .green : .red)
            VStack(alignment: .leading, spacing: 12) {
                Label(result.detail, systemImage: result.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(result.ok ? .green : .red)
                if let ref = result.ref, let url = URL(string: ref) {
                    Link(destination: url) {
                        Label("Open", systemImage: "arrow.up.right")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
                // After a success on the free plan: what Pro adds, once, quietly.
                if result.ok, model.pro.isOffered, model.pro.status?.isPro == false {
                    Button {
                        model.pro.offerPlans()
                    } label: {
                        Label("Get more requests every month with Hera Pro",
                              systemImage: "sparkles")
                            .labelStyle(.alignedIcon)
                            .font(.footnote)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
            .glowCard()
        }
        .transition(.scale(scale: 0.95).combined(with: .opacity))
    }

    private var canApprove: Bool {
        proposal.isPending && proposal.canBeCarriedOut && !proposal.isBlocked
            && proposal.requiredAttestations.allSatisfy { confirmed.contains($0.id) }
            && (!proposal.tainted || acknowledgedTaint)
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding {
            confirmed.contains(id)
        } set: { on in
            if on { confirmed.insert(id) } else { confirmed.remove(id) }
        }
    }

    private func publish() async {
        isWorking = true
        defer { isWorking = false }
        let attestations = proposal.requiredAttestations.map(\.id).filter(confirmed.contains)
        if let updated = await model.approveAndCarryOut(proposal, attestations: attestations, acknowledgeTaint: acknowledgedTaint) {
            proposal = updated
            // Something just went live: a good moment to ask for a rating, now and then.
            if updated.result?.ok == true, HappyMoments.recordSuccess() {
                try? await Task.sleep(for: .seconds(1.5))
                requestReview()
            }
        } else {
            refreshFromModel()
        }
    }

    private func refreshFromModel() {
        if let latest = model.proposals.first(where: { $0.id == proposal.id }) { proposal = latest }
    }
}

#Preview {
    ReviewView(open: .constant(nil))
        .environment(AppModel())
}

private extension Proposal {
    /// The symbol for this kind of proposal, in lists and at the top of its page.
    var icon: String { isEmail ? "envelope.fill" : isListing ? "tag.fill" : "text.bubble.fill" }
}
