import Foundation
import Observation
import StoreKit

/// Hera Pro: the subscription, and this month's requests.
///
/// Purchases happen in Apple's own subscription sheet (PlanSheet). Each purchase carries the Hera
/// account id as its appAccountToken, and the App Store's signed transaction is sent to the server,
/// which checks Apple's signature before giving Pro. Renewals, refunds and purchases made on another
/// device arrive through Transaction.updates and are sent the same way.
@MainActor
@Observable
final class HeraPro {
    nonisolated static let productIDs = ["com.natty2027.hera.pro.monthly", "com.natty2027.hera.pro.yearly"]
    /// Apple's own page for managing and cancelling subscriptions, on iPhone, iPad and Mac.
    nonisolated static let manageURL = URL(string: "https://apps.apple.com/account/subscriptions")!
    /// Shown before buying. If a free trial is offered, Apple's sheet shows its length and the
    /// price after it; this says when billing starts.
    nonisolated static let renewalTerms = "Hera Pro renews automatically at the price shown until you cancel. If there's a free trial, you're charged when it ends. Cancel at least 24 hours before it renews, in Settings → Plan or your Apple account."

    /// From the server: plan, requests used and allowed this month. nil until first loaded.
    private(set) var status: PlanStatus?
    /// The Hera Pro subscriptions the App Store has on sale. Empty until loaded, and stays empty
    /// when there are none (not set up or not approved in App Store Connect yet, or the App Store
    /// can't be reached): then nothing in the app offers Hera Pro, so nobody meets an empty or
    /// broken plan sheet (App Store guidelines 2.1 and 3.1.1).
    private(set) var products: [Product] = []
    /// True when Hera Pro can actually be bought here.
    var isOffered: Bool { !products.isEmpty }
    /// Suggest upgrading: Pro is on sale and this person doesn't have it.
    var canUpgrade: Bool { isOffered && status?.isPro != true }
    /// Set when a request was refused because the month's requests are used up. Only ever set
    /// when Pro is on sale (`offerPlans`).
    var showPlans = false

    private var listening: Task<Void, Never>?

    /// Starts listening for purchases, renewals and refunds, and sends what's current to the server.
    func start(client: @escaping @MainActor () -> APIClient?) {
        guard listening == nil else { return }
        listening = Task { [weak self] in
            for await update in Transaction.updates {
                await self?.handle(update, client: client())
            }
        }
        Task { await sync(client: client()) }
        Task { await loadProducts() }
    }

    /// Asks the App Store which Hera Pro subscriptions are on sale.
    func loadProducts() async {
        guard let loaded = try? await Product.products(for: Self.productIDs), !loaded.isEmpty else { return }
        products = loaded
    }

    /// Opens the plan sheet, but only when there's something in it to buy.
    func offerPlans() {
        if isOffered { showPlans = true }
    }

    /// Sends every current subscription to the server. Each one sent comes back with the plan as
    /// it now stands; the plan itself is loaded at launch with everything else (AppModel.refreshAll),
    /// so it isn't asked for a second time here.
    func sync(client: APIClient?) async {
        guard let client else { return }
        for await entitlement in Transaction.currentEntitlements {
            await handle(entitlement, client: client, refresh: false)
        }
    }

    func apply(_ latest: PlanStatus) { status = latest }

    func refresh(client: APIClient?) async {
        guard let client else { return }
        if let latest = try? await client.planStatus() { status = latest }
        // Launched offline, or before the App Store had them: try again now and then.
        if products.isEmpty { await loadProducts() }
    }

    private func handle(_ result: VerificationResult<Transaction>, client: APIClient?, refresh: Bool = true) async {
        // Only transactions StoreKit verified on the device; the server checks Apple's signature again.
        guard case .verified(let transaction) = result, Self.productIDs.contains(transaction.productID), let client else { return }
        if let updated = try? await client.redeemPurchase(signedTransaction: result.jwsRepresentation) { status = updated }
        await transaction.finish()
        if refresh { await self.refresh(client: client) }
    }
}

/// The person's plan as the server sees it (server/billing.ts).
struct PlanStatus: Codable, Hashable, Sendable {
    let plan: String
    let used: Int
    let limit: Int
    let resetsAt: String?
    /// False while limits are off on the server: nothing is stopped yet.
    let enforced: Bool
    let proExpiresAt: String?

    var isPro: Bool { plan == "pro" }
    var remaining: Int { max(0, limit - used) }

    /// "12 of 20 requests used this month".
    var usageLine: String { "\(used) of \(limit) requests used this month" }

    var resetsLine: String? {
        guard let resetsAt else { return nil }
        // The server writes milliseconds ("…T00:00:00.000Z"); accept it with or without them.
        let reader = ISO8601DateFormatter()
        reader.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = reader.date(from: resetsAt) ?? ISO8601DateFormatter().date(from: resetsAt) else { return nil }
        // Months start at midnight UTC on the server; shown as that date, not the evening before.
        var style = Date.FormatStyle.dateTime.month(.wide).day()
        style.timeZone = TimeZone(identifier: "UTC")!
        return "Starts again \(date.formatted(style))"
    }
}
