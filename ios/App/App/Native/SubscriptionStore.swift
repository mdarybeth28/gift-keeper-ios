import Foundation
import StoreKit

/// StoreKit 2, and only StoreKit 2 — no third-party purchase SDK.
///
/// What this store owns: loading the one subscription product,
/// running a purchase, restoring purchases, and reporting the
/// device's current Apple entitlements.
///
/// ACCESS (1.0.6): the gate in RootTabView opens the app on
/// either of two verified-subscription doors — a verified
/// entitlement reported by this store (an Apple purchase opens
/// the app by itself, the moment the transaction verifies and
/// entitlements refresh), or an active backend subscription
/// record for the signed-in account (a website/Android
/// purchase, verified against the payment provider — see
/// SessionStore.checkSubscriptionRecord and RootTabView's
/// header for the full, plainly-stated design). In builds 1–7
/// a backend approved-emails row was the sole door; build 8
/// added this store's entitlement as a second door alongside
/// that list and a website payment link-out in the paywall;
/// App Review (Guideline 2.5.19) identified the list itself
/// ("a server-side list that decides who gets in") and the
/// link-out, and both stay removed — no hand-kept list is
/// consulted anywhere in the app, and nothing in the app
/// links to an outside payment path.
///
/// APP-ACCOUNT TOKEN: every purchase passes the signed-in Supabase
/// user id as StoreKit's appAccountToken. Supabase Auth user ids
/// ARE UUIDs (auth.users.id is a uuid), so the mapping is the
/// identity mapping — UUID(uuidString: user.id) — with no derived
/// or hashed substitute. The bridge reads appAccountToken back out
/// of Apple's signed transaction and resolves it to the account's
/// email through the Supabase Auth admin API. If a session ever
/// presents a non-UUID id, purchase is refused with an honest
/// message rather than buying under an unlinkable token.
@MainActor
final class SubscriptionStore: ObservableObject {
    enum Phase: Equatable {
        case idle
        case loadingProducts
        case purchasing(productID: String)
        case restoring
        /// Purchase paid and verified; the gate is opening the
        /// app from the entitlement itself.
        case finishingSetup
        case failed(message: String)
    }

    @Published private(set) var products: [Product] = []
    @Published private(set) var entitledProductIDs: Set<String> = []
    /// True once the first entitlement refresh has completed
    /// after sign-in, so the gate (RootTabView) can tell "no
    /// entitlement" apart from "StoreKit hasn't answered yet"
    /// and never flashes the paywall at a paying customer.
    @Published private(set) var entitlementsChecked = false
    @Published private(set) var phase: Phase = .idle

    private var updatesTask: Task<Void, Never>?

    var hasAppleEntitlement: Bool { !entitledProductIDs.isEmpty }
    var isBusy: Bool {
        switch phase {
        case .loadingProducts, .purchasing, .restoring, .finishingSetup: return true
        case .idle, .failed: return false
        }
    }

    // MARK: - Lifecycle

    /// Start listening for transactions that arrive outside a
    /// purchase tap (renewals, Ask to Buy approvals, purchases on
    /// another device). Safe to call repeatedly.
    func start() {
        if updatesTask == nil {
            updatesTask = Task { [weak self] in
                for await update in Transaction.updates {
                    guard let self else { return }
                    if case .verified(let transaction) = update {
                        await transaction.finish()
                        await self.refreshEntitlements()
                    }
                }
            }
        }
        Task { await loadProducts() }
        Task { await refreshEntitlements() }
    }

    /// Sign-out housekeeping: forget the entitlements this device
    /// was showing, so the next account to sign in is judged on
    /// its own purchases. start() refreshes them on sign-in.
    func reset() {
        entitledProductIDs = []
        entitlementsChecked = false
    }

    // MARK: - Products

    func loadProducts() async {
        phase = .loadingProducts
        do {
            let loaded = try await Product.products(for: StoreConfig.allProductIDs)
            products = StoreConfig.allProductIDs.compactMap { id in
                loaded.first { $0.id == id }
            }
            phase = .idle
        } catch {
            phase = .failed(message: "Could not load the subscription options from Apple. Check your connection and try again.")
        }
    }

    func product(for id: String) -> Product? {
        products.first { $0.id == id }
    }

    // MARK: - Entitlements

    /// The device's current verified entitlements for our
    /// products. The gate (RootTabView) watches
    /// entitledProductIDs: a verified entitlement here opens the
    /// app on its own — see the header.
    func refreshEntitlements() async {
        var entitled: Set<String> = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            guard StoreConfig.allProductIDs.contains(transaction.productID) else { continue }
            guard transaction.revocationDate == nil else { continue }
            entitled.insert(transaction.productID)
        }
        entitledProductIDs = entitled
        entitlementsChecked = true
    }

    // MARK: - Purchase

    /// Runs one purchase under the signed-in account's token.
    /// The verified transaction refreshes entitlements before
    /// this function settles, so the gate opens the app from
    /// the entitlement itself — nothing else is consulted.
    func purchase(productID: String, session: SessionStore) async {
        guard let product = product(for: productID) else {
            phase = .failed(message: "That subscription option is not available right now.")
            return
        }
        guard let token = session.appAccountToken else {
            phase = .failed(message: "Your account id could not be linked to an Apple purchase, so nothing was charged. Please sign out and sign in again, and tell Mary if it keeps happening.")
            return
        }
        phase = .purchasing(productID: productID)
        do {
            let result = try await product.purchase(options: [.appAccountToken(token)])
            switch result {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    phase = .failed(message: "Apple could not verify that purchase, so it has not been counted. If you were charged, tap Restore purchases.")
                    return
                }
                await transaction.finish()
                await refreshEntitlements()
                phase = .finishingSetup
                if phase == .finishingSetup { phase = .idle }
            case .userCancelled:
                phase = .idle
            case .pending:
                phase = .failed(message: "Apple is still approving that purchase (for example, Ask to Buy). When it goes through, the app opens on its own — or tap \"Restore purchases\" to check.")
            @unknown default:
                phase = .failed(message: "Apple returned something unexpected. Nothing has been counted here; tap Restore purchases to check.")
            }
        } catch {
            phase = .failed(message: "The purchase did not finish: \(error.localizedDescription)")
        }
    }

    // MARK: - Restore

    /// AppStore.sync() re-presents the account's purchases to this
    /// device; entitlements refresh right after, and a verified
    /// entitlement opens the app through the gate.
    func restore() async {
        phase = .restoring
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            phase = .idle
        } catch {
            phase = .failed(message: "Restore did not finish: \(error.localizedDescription)")
        }
    }
}
