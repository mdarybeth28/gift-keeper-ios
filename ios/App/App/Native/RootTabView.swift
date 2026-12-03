import SwiftUI
import UIKit

/// The app's front door: a native tab bar, behind the
/// entitlement gate.
/// - Signed out / restoring: the tabs themselves show the sign-in
///   form (People / Still to buy handle it). Signing in is an
///   account action only — it syncs the person's own gift data;
///   it never grants access by itself.
/// - Signed in: the gate asks whether this account holds a
///   verified Gift Keeper subscription, by either of two doors:
///   (1) a verified Apple entitlement on this device
///   (SubscriptionStore, StoreKit 2), or (2) an active backend
///   subscription record for the signed-in account — a
///   subscription bought on the website or in the Android app,
///   carried over under Guideline 3.1.3(b) (multiplatform
///   services). A yes from either door opens the app. Neither
///   yet -> the native paywall (PaywallView) instead of the
///   tabs, so no gift-list reads fire for an account that has
///   not paid. While the checks are still running, a brief
///   "Checking your account…" spinner stands in, so a customer
///   who already paid never flashes the paywall.
/// - Access history, stated plainly for App Review: builds 1–8
///   let a backend approved-emails list open the app, and build
///   8's paywall also carried a website payment link-out. App
///   Review (Guideline 2.5.19) identified both — "a website
///   card-payment path that bypasses in-app purchase, and a
///   server-side list that decides who gets in" — and both stay
///   REMOVED: there is no website checkout or payment link
///   anywhere in this app, and no hand-kept approval list is
///   consulted. What 1.0.6 restores is subscription
///   VERIFICATION, a different thing: the backend record is
///   written only by the payment systems themselves (the Stripe
///   webhook, live re-verification against Stripe, the Apple
///   IAP bridge), each row carrying the subscription's real
///   status and paid-through date from the provider. New iOS
///   purchases are sold only through Apple in-app purchase,
///   which is also offered for the same subscription, as
///   3.1.3(b) requires.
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
                Task { await session.checkSubscriptionRecord() }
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

    /// The gate itself. A signed-in account enters on either of
    /// the two verified-subscription doors: an Apple entitlement
    /// on this device (subscriptions.hasAppleEntitlement, kept
    /// current by SubscriptionStore), or an active backend
    /// subscription record (session.hasVerifiedSubscription,
    /// kept current by SessionStore). Both stores are
    /// @Published, so this view re-evaluates the moment a
    /// purchase, restore, renewal or record check lands — the
    /// tabs replace the paywall on their own, no restart, no
    /// re-ask.
    private var hasAccess: Bool {
        subscriptions.hasAppleEntitlement || session.hasVerifiedSubscription
    }

    private var checksFinished: Bool {
        subscriptions.entitlementsChecked
            && session.subscriptionState != .unknown
            && session.subscriptionState != .checking
    }

    @ViewBuilder
    private var gateContent: some View {
        if session.state == .signedIn && !hasAccess {
            if checksFinished {
                PaywallView()
            } else {
                // The first checks are still running. One moment;
                // the tabs or the paywall appear as soon as
                // StoreKit and the subscription record answer.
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
