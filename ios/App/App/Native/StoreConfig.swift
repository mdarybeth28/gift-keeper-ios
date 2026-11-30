import Foundation

/// Everything about Gift Keeper's two payment doors, in one place.
///
/// The price is SETTLED and does not change here: $15.99 a year on
/// every door (web Stripe, Apple IAP). Mary's call, 2026-11-09 — it
/// replaced the old one-time price before any paying customer ever
/// arrived, and the live web app sells exactly this today.
///
/// APPLE IAP DOOR: the product ID below is a named constant, not an
/// App Store Connect fact yet. At submission time (after Mary's
/// Apple Developer enrollment activates) ONE auto-renewable
/// subscription product must be created in App Store Connect with
/// EXACTLY this ID, at $15.99/year:
///   - com.marybethsfinds.giftkeeper.yearly   (PROPOSED bundle id —
///     the bundle id itself locks only at first submission)
/// Until that product exists, Product.products(for:) returns
/// nothing and the paywall says so honestly (see PaywallView).
///
/// WEB STRIPE DOOR (link-out): the same payment link the web app's
/// gate uses ($15.99/yr — buy.stripe.com/14A9AT2O26mPfSd8030ZW04).
/// US storefront rules currently allow this link-out alongside IAP
/// with no entitlement; it sits behind ONE switchable flag so a
/// future rule change is a one-line switch, not a rebuild. The flag
/// is a plain constant today on purpose: flipping it ships in the
/// next build, and no server can silently change what a reviewed
/// build does.
enum StoreConfig {
    // MARK: Apple IAP product ID (create in App Store Connect, submission time)

    static let yearlyProductID = "com.marybethsfinds.giftkeeper.yearly"
    /// Monthly door added 2026-11-24 (Mary's call, matching the web
    /// app's $2.99/month Stripe option): create in App Store Connect
    /// with EXACTLY this ID, at $2.99/month, in the same
    /// "Gift Keeper Premium" subscription group as the yearly.
    static let monthlyProductID = "com.marybethsfinds.giftkeeper.monthly"
    static let allProductIDs = [yearlyProductID, monthlyProductID]

    // MARK: US link-out door (switchable)

    /// Set to false to remove the "Pay on our website" door from
    /// the paywall entirely. US storefront only while true.
    static let linkOutEnabledUS = true

    // The client_reference_id tags checkouts that start from THIS
    // app, so app sales can be told apart from website sales in
    // Stripe (added 1.0.3, 2026-11-24). The approval webhook keys
    // off the checkout email, never this tag, so approvals are
    // unaffected.
    static let webYearlyURL = URL(string: "https://buy.stripe.com/14A9AT2O26mPfSd8030ZW04?client_reference_id=ios_app")!

    // NOTE (build 8): there is deliberately NO owner account
    // here. Builds 1–7 mirrored the web app's OWNER_EMAIL as a
    // hardcoded isOwner() bypass in this file; App Review
    // (Guideline 2.5.19) flagged hidden access paths in the
    // binary, so the bypass was removed. On iOS every account —
    // the owner's included — enters the same two ways as every
    // customer: a verified Apple entitlement, or the backend
    // approved list (which the owner's own payments land on
    // automatically, like anyone's). The web app keeps its own
    // OWNER_EMAIL; that is the website's business, not the
    // binary's.
}
