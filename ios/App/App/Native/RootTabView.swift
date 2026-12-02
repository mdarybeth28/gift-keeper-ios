import SwiftUI
import UIKit

/// The app's front door: a native tab bar, behind the
/// entitlement gate.
/// - Signed out / restoring: the tabs themselves show the sign-in
///   form (People / Still to buy handle it). Signing in is an
///   account action only — it syncs the person's own gift data;
///   it never grants access by itself.
/// - Signed in: the gate asks ONE question — does this device
///   hold a verified Apple entitlement? (SubscriptionStore,
///   StoreKit 2.) A yes opens the app, from inside the binary,
///   the moment the entitlement is verified. No entitlement yet
///   -> the native paywall (PaywallView) instead of the tabs, so
///   no gift-list reads fire for an account that has not paid.
///   While the first entitlement check is still running, a brief
///   "Checking your account…" spinner stands in, so a customer
///   who already paid never flashes the paywall.
/// - Build 9 (1.0.5) — App Review, Guideline 2.5.19: builds 1–8
///   also let a backend approved-emails list open the app (the
///   web app's current_email_is_approved RPC — how people who
///   paid on the WEBSITE got in), and build 8's paywall also
///   carried a website payment link-out. App Review identified
///   both — "a website card-payment path that bypasses in-app
///   purchase, and a server-side list that decides who gets in"
///   — so both are REMOVED: the approval service is deleted
///   from the binary, the paywall sells only the approved Apple
///   subscriptions, and the entitlement is the only door. No
///   account — the demo and the owner included — is
///   pre-approved past the paywall.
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
        .environmentObject(subscriptions)
        .environmentObject(giftStore)
        .preferredColorScheme(.light)
        .task {
            await session.restore()
        }
        .task(id: session.state) {
            // The entitlement check starts on sign-in, and the
            // stores stand down on sign-out. Purchases/restores
            // refresh entitlements themselves (see PaywallView).
            if session.state == .signedIn {
                subscriptions.start()
            } else if session.state == .signedOut {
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

    /// The gate itself. A signed-in account enters on ONE
    /// condition: a verified Apple entitlement on this device
    /// (subscriptions.hasAppleEntitlement, kept current by
    /// SubscriptionStore). Because the store is @Published, this
    /// view re-evaluates the moment a purchase, restore or
    /// renewal lands — the tabs replace the paywall on their
    /// own, no restart, no re-ask, and no server-side list is
    /// consulted at any point.
    @ViewBuilder
    private var gateContent: some View {
        if session.state == .signedIn && !subscriptions.hasAppleEntitlement {
            if subscriptions.entitlementsChecked {
                PaywallView()
            } else {
                // The first entitlement check is still running.
                // One moment; the tabs or the paywall appear as
                // soon as StoreKit answers.
                ProgressView("Checking your account…")
            }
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
