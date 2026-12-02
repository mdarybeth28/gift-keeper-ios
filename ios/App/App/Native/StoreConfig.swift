import Foundation

/// Everything about how Gift Keeper Premium is sold INSIDE this
/// app, in one place.
///
/// There is exactly ONE payment door in the app: Apple in-app
/// purchase. The two auto-renewable subscription products below
/// live in App Store Connect, in the "Gift Keeper Premium"
/// group, and both are approved:
///   - com.marybethsfinds.giftkeeper.yearly   — $15.99/year
///   - com.marybethsfinds.giftkeeper.monthly  — $2.99/month
///     (monthly added 2026-11-24, Mary's call)
/// The price is SETTLED and does not change here. Mary's call,
/// 2026-11-09.
///
/// Build 9 (1.0.5) — App Review, Guideline 2.5.19: the previous
/// build's paywall also carried a "Pay on our website" link-out
/// to a Stripe payment page, and App Review identified that as
/// "a website card-payment path that bypasses in-app purchase."
/// The link-out, its URL, and its on/off flag have been REMOVED
/// from the binary entirely — there is no website payment path
/// in this app, and no switch that could bring one back. The
/// website (giftkeepersecret.com) sells the same subscription
/// separately, to people using the website in a browser; this
/// binary contains no link to its payment pages and never
/// consults them.
///
/// There is likewise deliberately NO owner account here, and no
/// server-side list decides who gets in: access inside the app
/// comes only from a verified StoreKit entitlement (see
/// RootTabView and SubscriptionStore). Builds 1–7 mirrored the
/// web app's OWNER_EMAIL as a hardcoded isOwner() bypass in this
/// file; build 8 removed it, and it stays removed.
enum StoreConfig {
    // MARK: Apple IAP product IDs (created in App Store Connect)

    static let yearlyProductID = "com.marybethsfinds.giftkeeper.yearly"
    static let monthlyProductID = "com.marybethsfinds.giftkeeper.monthly"
    static let allProductIDs = [yearlyProductID, monthlyProductID]
}
