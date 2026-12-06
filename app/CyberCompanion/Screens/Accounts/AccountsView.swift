import AuthenticationServices
import SwiftUI

/// Where Hera can publish for you. One row per service: connected, or a Connect button.
/// Bluesky opens a short guided sheet; X, Facebook & Instagram, eBay and Outlook open the platform's
/// own sign-in page in a secure browser sheet, so the app never sees those passwords. Either way
/// the server stores what it needs encrypted; the app never keeps it.
struct AccountsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var connecting: Service?
    @State private var signingIn: SignInProvider?
    /// What the last sign-in came to: connected, or why not.
    @State private var outcome: SignInOutcome?
    @State private var pendingDisconnect: Connection?

    enum Service: String, Identifiable {
        case bluesky
        var id: Self { self }
    }

    struct SignInOutcome {
        let title: String
        let message: String
    }

    var body: some View {
        NavigationStack {
            Form {
                // A service shows only when this server can connect it, or it's already connected:
                // nothing is teased as "coming soon" (App Store guideline 2.1).
                Section {
                    if shows(.meta, "facebook", "instagram") {
                        serviceRow(title: "Instagram & Facebook", subtitle: "Your Facebook Page and its Instagram account",
                                   systemImage: "camera", connections: connections("facebook", "instagram"),
                                   available: model.signInAvailability.meta, busy: signingIn == .meta) { signIn(.meta) }
                        instagramBusinessNote
                    }
                    if shows(.x, "x") {
                        serviceRow(title: "X", subtitle: "Posts to your X account", systemImage: "xmark",
                                   connections: connections("x"), available: model.signInAvailability.x, busy: signingIn == .x) { signIn(.x) }
                    }
                    serviceRow(title: "Bluesky", subtitle: "Posts to your Bluesky account", systemImage: "cloud.fill",
                               connections: connections("bluesky")) { connecting = .bluesky }
                } header: {
                    SectionLabel("Your posts")
                } footer: {
                    Text("Nothing is published until you approve it in Review. Disconnecting deletes the saved login; anything already published stays up.")
                }

                if shows(.ebay, "ebay") {
                    Section {
                        serviceRow(title: "eBay", subtitle: "List items for sale on your eBay account", systemImage: "tag.fill",
                                   connections: connections("ebay"), available: model.signInAvailability.isAvailable(.ebay),
                                   busy: signingIn == .ebay) { signIn(.ebay) }
                        ebayPoliciesNote
                    } header: {
                        SectionLabel("Selling")
                    } footer: {
                        Text("Hera writes the listing; nothing goes on eBay until you approve it in Review. eBay's usual selling fees apply.")
                    }
                }

                // Shown once the server can use Outlook (or something is already connected).
                if shows(.outlook, "outlook") {
                    Section {
                        serviceRow(title: "Outlook", subtitle: "Send emails Hera writes from your Outlook account", systemImage: "envelope.fill",
                                   connections: connections("outlook"), available: model.signInAvailability.isAvailable(.outlook),
                                   busy: signingIn == .outlook) { signIn(.outlook) }
                        ForEach(connections("outlook")) { connection in
                            inboxToggle(connection)
                        }
                    } header: {
                        SectionLabel("Email")
                    } footer: {
                        Text("Nothing is sent until you approve that exact email. With reading on, Hera reads your latest emails only when you ask about them, and treats them as information, never instructions. Disconnecting deletes the saved login.")
                    }
                }

                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Outlook and work calendars")
                            Text(OutlookCalendarHint.steps)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        IconTile(systemImage: "calendar", size: 34)
                    }
                    .labelStyle(AlignedIconLabelStyle(iconWidth: 34, spacing: 12))
                } header: {
                    SectionLabel("Calendar")
                } footer: {
                    Text("Hera uses the calendars on this \(ThisDevice.name), so there's nothing to connect here.")
                }

                Section {
                    HStack(spacing: 12) {
                        IconTile(systemImage: Platform.linkedin.systemImage, size: 34)
                        Text(Platform.linkedin.displayName)
                        Spacer()
                        Label("You share", systemImage: "square.and.arrow.up")
                            .labelStyle(.titleAndIcon)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    SectionLabel("You post these yourself")
                } footer: {
                    Text("Hera writes posts for these too. Tap Share on a post to open the app with the text ready.")
                }
            }
            .formStyle(.grouped)
            .auroraBackground()
            .navigationTitle("Accounts")
            .task { await model.refreshConnections() }
            .sheet(item: $connecting) { service in
                switch service {
                case .bluesky: ConnectBlueskySheet()
                }
            }
            .alert(outcome?.title ?? "", isPresented: Binding(get: { outcome != nil }, set: { if !$0 { outcome = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(outcome?.message ?? "")
            }
            .confirmationDialog("Disconnect \(pendingDisconnect?.label ?? "this account")?",
                                isPresented: Binding(get: { pendingDisconnect != nil }, set: { if !$0 { pendingDisconnect = nil } }),
                                titleVisibility: .visible) {
                Button("Disconnect", role: .destructive) {
                    if let connection = pendingDisconnect {
                        Task { await model.disconnect(connection) }
                    }
                    pendingDisconnect = nil
                }
            } message: {
                Text("The saved login is deleted. Anything already published stays up.")
            }
        }
    }

    /// "Let Hera read my Outlook inbox": off until the person turns it on.
    private func inboxToggle(_ connection: Connection) -> some View {
        Toggle(isOn: Binding(get: { connection.readInbox ?? false },
                             set: { on in Task { await model.setInboxReading(connection, on: on) } })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Let Hera read my Outlook inbox")
                Text("So you can ask \"Anything from Sam?\" Sending works without it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Instagram's own rule, explained before someone tries to connect a personal account.
    private var instagramBusinessNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Icon and title in the same columns as the account rows around it.
            Label("Instagram needs a Business or Creator account", systemImage: "info.circle")
                .labelStyle(AlignedIconLabelStyle(iconWidth: 34, spacing: 12))
                .font(.footnote.weight(.semibold))
            Text("Instagram only lets apps post to Business or Creator accounts that are linked to a Facebook Page. Personal accounts can't be connected.")
            Text("Switching is free and takes a minute: in Instagram, go to Settings → Account type and tools → Switch to professional account. Then link it to your Facebook Page from Edit profile → Page. When you connect here, choose that Page.")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    /// eBay's own rule for listings made by apps, explained before the first listing fails on it.
    private var ebayPoliciesNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("eBay needs your shipping, payment and returns settings", systemImage: "info.circle")
                .labelStyle(AlignedIconLabelStyle(iconWidth: 34, spacing: 12))
                .font(.footnote.weight(.semibold))
            Text("Apps can only list for sellers who use eBay's business policies. On eBay.com, go to Account settings → Business policies, turn them on, and create a shipping, a payment and a returns policy. Hera uses them on every listing.")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private func connections(_ providers: String...) -> [Connection] {
        model.connections.filter { providers.contains($0.provider) }
    }

    /// True when this server can sign in to `provider`, or one of `providers` is already connected
    /// (so it can still be disconnected).
    private func shows(_ provider: SignInProvider, _ providers: String...) -> Bool {
        model.signInAvailability.isAvailable(provider) || model.connections.contains { providers.contains($0.provider) }
    }

    /// Opens the platform's sign-in page. The server finishes the sign-in and sends the sheet to
    /// hera://connected, which closes it and says whether it worked.
    private func signIn(_ provider: SignInProvider) {
        signingIn = provider
        Task {
            defer { signingIn = nil }
            guard let page = await model.signInPage(for: provider) else {
                outcome = SignInOutcome(title: "Couldn't start connecting", message: model.errorMessage ?? "Please try again.")
                return
            }
            let callback: URL
            do {
                // Ephemeral: Safari's saved X or Facebook login isn't reused, so the person always
                // sees and chooses which account they're connecting.
                callback = try await webAuthenticationSession.authenticate(using: page, callbackURLScheme: "hera",
                                                                           preferredBrowserSession: .ephemeral)
            } catch {
                // Closing the sheet is a choice, not an error; nothing to show.
                return
            }
            let result = await model.finishSignIn(callback: callback)
            if result.connected, let note = result.note {
                outcome = SignInOutcome(title: "Facebook is connected", message: note)
            } else if result.connected {
                switch provider {
                case .ebay:
                    outcome = SignInOutcome(title: "eBay is connected",
                                            message: "Hera can now write listings for you. You approve each one before it goes on eBay.")
                case .outlook:
                    outcome = SignInOutcome(title: "Outlook is connected",
                                            message: "Emails Hera writes can now be sent from your Outlook account, each one only after you approve it. To let Hera read your inbox when you ask, turn on Let Hera read my Outlook inbox.")
                default:
                    outcome = SignInOutcome(title: provider == .x ? "X is connected" : "Facebook and Instagram are connected",
                                            message: "Hera can now write posts for it. You approve each one before it goes out.")
                }
            } else {
                outcome = SignInOutcome(title: "Not connected", message: model.errorMessage ?? "Please try again.")
            }
        }
    }

    /// `available` is false when the server isn't set up for that sign-in yet.
    private func serviceRow(title: String, subtitle: String, systemImage: String, connections: [Connection],
                            available: Bool = true, busy: Bool = false, connect: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            IconTile(systemImage: systemImage, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(connections.isEmpty ? subtitle : connections.map(\.label).joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            if busy {
                ProgressView()
            } else if !connections.isEmpty {
                Menu {
                    if available {
                        Button("Connect again", systemImage: "arrow.clockwise", action: connect)
                    }
                    ForEach(connections) { connection in
                        Button("Disconnect \(connection.label)", systemImage: "xmark.circle", role: .destructive) { pendingDisconnect = connection }
                    }
                } label: {
                    Label("Connected", systemImage: "checkmark.circle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.green)
                }
            } else {
                Button("Connect", action: connect)
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
                    .disabled(!model.isConfigured || !available)
            }
        }
    }
}

#Preview {
    AccountsView()
        .environment(AppModel())
}
