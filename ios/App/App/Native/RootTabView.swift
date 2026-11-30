import SwiftUI
import UIKit

/// The app's front door: a native tab bar, behind the approval
/// gate.
/// - Signed out / restoring: the tabs themselves show the sign-in
///   form (People / Still to buy handle it).
/// - Signed in: the gate asks TWO questions, and either yes opens
///   the app. (1) Does this device hold a verified Apple
///   entitlement? (SubscriptionStore — an in-app purchase opens
///   the app by itself, from inside the binary.) (2) Does the
///   backend approval check say yes? (ApprovalStore, the web
///   app's checkApproved() RPC — how people who paid on the
///   WEBSITE get in; the Stripe webhook lands their row
///   automatically when the payment finishes.) Neither yes yet
///   (waiting, or the check itself failed) -> the native paywall
///   (PaywallView) instead of the tabs, so no gift-list reads
///   fire for an account that has not paid. (Build 8 change: in
///   builds 1–7 the backend answer was the ONLY door — App
///   Review, Guideline 2.5.19, flagged that as a
///   backend-controlled paywall, so the Apple door now opens on
///   its own, from inside the binary, and no account — the
///   demo included — is pre-approved past the paywall.)
/// - People: native, reads the real account list.
/// - Still to buy: native, the cross-person errand list.
/// - More: native settings rows (the app lock) above the scoped
///   web tab (bundled local screens live there).
///
/// The optional app lock is wired here too: a lock overlay sits
/// over the tabs whenever AppLockManager says so, and app
/// background/foreground transitions feed its grace-period rule.
/// The lifecycle is observed through UIApplication notifications
/// (not SwiftUI's scenePhase) because this app's window is built
/// by the AppDelegate, not by a SwiftUI scene — the Pet Keeper
/// build's standing shape.
///
/// Native is the primary experience on purpose — that is the whole
/// shape of Option A in the build plan, and what keeps this an app
/// rather than a website in a wrapper (Guideline 4.2).
struct RootTabView: View {
    @StateObject private var session = SessionStore()
    @StateObject private var appLock = AppLockManager()
    @StateObject private var approval = ApprovalStore()
    @StateObject private var subscriptions = SubscriptionStore()
    @StateObject private var giftStore = GiftListStore()

    var body: some View {
        ZStack {
            gateContent
            if appLock.isLocked {
                LockView()
            }
        }
        .environmentObject(session)
        .environmentObject(appLock)
        .environmentObject(approval)
        .environmentObject(subscriptions)
        .environmentObject(giftStore)
        .preferredColorScheme(.light)
        .task {
            await session.restore()
        }
        .task(id: session.state) {
            // The gate is asked on sign-in, and stood down on
            // sign-out. Purchases/restores re-ask it themselves
            // (see PaywallView).
            if session.state == .signedIn {
                subscriptions.start()
                await approval.check(session: session)
            } else if session.state == .signedOut {
                approval.reset()
                subscriptions.reset()
                giftStore.clear()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            appLock.appDidEnterBackground()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            appLock.appBecameActive()
            if appLock.isLocked {
                Task { await appLock.authenticate() }
            }
        }
    }

    /// The gate itself. A signed-in account enters when EITHER
    /// door says yes — a verified Apple entitlement on this
    /// device (subscriptions.hasAppleEntitlement, kept current by
    /// SubscriptionStore) or the backend approval check (website
    /// payments). Because both stores are @Published, this view
    /// re-evaluates the moment a purchase, restore, renewal or
    /// approval lands — the tabs replace the paywall on their
    /// own, no restart, no re-ask.
    @ViewBuilder
    private var gateContent: some View {
        let mayEnter = approval.state == .approved || subscriptions.hasAppleEntitlement
        if session.state == .signedIn && !mayEnter
            && (approval.state == .waiting || approval.state == .checkFailed) {
            PaywallView()
        } else if session.state == .signedIn && !mayEnter {
            // Still asking: approval unknown/checking and no
            // entitlement reported yet. One moment while the
            // first checks answer; the tabs appear as soon as
            // either door says yes.
            ProgressView("Checking your account…")
        } else {
            TabView {
                PeopleView()
                    .tabItem { Label("People", systemImage: "person.2.fill") }
                StillToBuyView()
                    .tabItem { Label("Still to buy", systemImage: "cart.fill") }
                MoreView()
                    .tabItem { Label("More", systemImage: "square.grid.2x2") }
            }
        }
    }
}
