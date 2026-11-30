import Foundation

/// The backend approval check, natively — grounded in the LIVE
/// Gift Keeper web app (the multi-person build), not in Pet
/// Keeper's gate, because the two gates behave differently and
/// the difference matters:
///
///   Web checkApproved():  sb.rpc("current_email_is_approved")
///                         -> approved ONLY when the RPC answers
///                            true with no error; ANY error or
///                            non-true answer -> false.
///
/// There is NO fail-open in this check: if the RPC errors, the
/// answer is "check failed," never an approval.
///
/// This check is ONE of the app's two doors (see RootTabView).
/// It is how people who paid on the WEBSITE get in: the Stripe
/// webhook puts their email on the approved list automatically
/// when their payment finishes — nobody approves anything by
/// hand. The other door is a verified Apple entitlement, which
/// the gate consults directly (SubscriptionStore).
///
/// History, so nobody re-adds what was removed on purpose: in
/// builds 1–7 this backend check was the ONLY door, and a
/// hardcoded owner-email short-circuit (mirroring the web app's
/// OWNER_EMAIL) sat in front of the RPC. App Review rejected
/// build 5 under Guideline 2.5.19 — a backend-controlled
/// paywall that a demo account's approval row could skip — so
/// in build 8 the owner short-circuit is GONE from the binary
/// and the Apple entitlement opens the app on its own. This
/// service now only ever reports what the backend says.
enum ApprovalService {
    enum GateResult {
        case approved
        case waiting
        /// RPC missing/errored — Gift's web behaviour: stay at the
        /// gate (NOT open). Flagged so the paywall can say the
        /// check itself failed, in honest words.
        case checkFailed
    }

    static func checkGate(accessToken: String) async -> GateResult {
        var request = URLRequest(url: SupabaseConfig.restURL("rpc/current_email_is_approved"))
        request.httpMethod = "POST"
        for (key, value) in SupabaseConfig.baseHeaders(accessToken: accessToken) {
            request.setValue(value, forHTTPHeaderField: key)
        }
        request.httpBody = Data("{}".utf8)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { return .checkFailed }
            // PostgREST returns a bare JSON boolean for this RPC.
            let text = String(decoding: data, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if text == "true" { return .approved }
            if text == "false" { return .waiting }
            return .checkFailed
        } catch {
            return .checkFailed
        }
    }
}

/// Observable holder for the gate result, owned by RootTabView.
/// Rechecked: on sign-in, after a purchase finishes, after a
/// restore, and whenever the paywall's "Check again" is tapped.
/// Between checks the last known result stands — the app never
/// upgrades a `waiting` to `approved` on its own word.
@MainActor
final class ApprovalStore: ObservableObject {
    enum State: Equatable {
        case unknown
        case checking
        case approved
        case waiting
        /// The check itself failed (Gift's web gate stays shut in
        /// this case too — it is not an approval).
        case checkFailed
    }

    @Published private(set) var state: State = .unknown

    var isWaiting: Bool { state == .waiting }
    var mayEnter: Bool { state == .approved }

    func reset() { state = .unknown }

    /// One backend question. Returns the resulting state so callers
    /// (the paywall's post-purchase poll) can loop on it.
    @discardableResult
    func check(session: SessionStore) async -> State {
        guard session.isSignedIn, let token = await session.validAccessToken() else {
            state = .unknown
            return state
        }
        state = .checking
        switch await ApprovalService.checkGate(accessToken: token) {
        case .approved: state = .approved
        case .waiting: state = .waiting
        case .checkFailed: state = .checkFailed
        }
        return state
    }

    /// Backend polling, kept as a FALLBACK (build 8). An in-app
    /// purchase no longer waits on this: the verified StoreKit
    /// entitlement opens the app by itself. This poll still
    /// serves the website-payment door — the Stripe webhook's
    /// approved_emails row can land a few seconds after the
    /// payment finishes — and the IAP bridge's row likewise
    /// arrives via Apple's server notification, asynchronously.
    /// Poll a few times, then stop and let the paywall say
    /// honestly that the confirmation is still on its way.
    @discardableResult
    func checkUntilApproved(session: SessionStore, attempts: Int = 6, delaySeconds: UInt64 = 5) async -> State {
        for attempt in 0..<attempts {
            let result = await check(session: session)
            if result != .waiting { return result }
            if attempt < attempts - 1 {
                try? await Task.sleep(nanoseconds: delaySeconds * 1_000_000_000)
            }
        }
        return state
    }
}
