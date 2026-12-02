import SwiftUI

/// The native waiting room — shown when a signed-in account has
/// no verified Apple entitlement yet, the native twin of the web
/// app's gate screen.
///
/// It offers exactly ONE payment door: Apple in-app purchase
/// (the two approved Gift Keeper Premium subscriptions, loaded
/// from StoreKit). Build 9 (1.0.5) — App Review, Guideline
/// 2.5.19: previous builds also offered a "Pay on our website"
/// link-out to a Stripe payment page, and access could also be
/// granted by a backend approved-emails list. App Review
/// identified both — "a website card-payment path that bypasses
/// in-app purchase, and a server-side list that decides who gets
/// in" — and both have been removed from the app entirely. This
/// screen now sells Premium only through Apple, and the app
/// opens only from a verified StoreKit entitlement (see
/// RootTabView): when a purchase finishes, the entitlement
/// refresh opens the app by itself — the brief "finishing
/// setup" state is just that handoff.
///
/// Layout (cleaned up for 1.0.4, Mary's word: "cleaner"): one
/// short header, the plan choices, then restore and sign out.
struct PaywallView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var subscriptions: SubscriptionStore

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                header
                statusSection
                appleDoor
                restoreRow
                signOutRow
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .task {
            subscriptions.start()
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: 8) {
            Text("🎁").font(.system(size: 44))
            Text("You're almost in")
                .font(.title2).fontWeight(.bold)
            Text("Gift Keeper is $15.99 a year, or $2.99 a month. No ads, ever. Pay below and Gift Keeper lets you in by itself, as soon as your payment finishes.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let email = session.currentEmail {
                Text("Signed in as \(email)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var statusSection: some View {
        switch subscriptions.phase {
        case .finishingSetup:
            Label("Payment finished — opening your app…", systemImage: "hourglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .statusCard()
        case .failed(let message):
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
                .statusCard()
        default:
            EmptyView()
        }
    }

    private var appleDoor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Choose your plan")
                .font(.headline)
            if subscriptions.products.isEmpty {
                Text(subscriptions.phase == .loadingProducts
                     ? "Loading the subscription options…"
                     : "The subscription options could not be loaded from Apple right now. Check your connection, then tap \"Try loading again.\"")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if subscriptions.phase != .loadingProducts {
                    Button("Try loading again") {
                        Task { await subscriptions.loadProducts() }
                    }
                }
            } else {
                ForEach(subscriptions.products, id: \.id) { product in
                    Button {
                        Task {
                            await subscriptions.purchase(productID: product.id, session: session)
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(product.displayName).fontWeight(.semibold)
                                Text(product.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if subscriptions.phase == .purchasing(productID: product.id) {
                                ProgressView()
                            } else {
                                Text(product.displayPrice).fontWeight(.bold)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(subscriptions.isBusy)
                }
            }
            if subscriptions.hasAppleEntitlement {
                Text("This Apple account already has an active Gift Keeper subscription — the app opens for it on its own.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var restoreRow: some View {
        VStack(spacing: 6) {
            Button("Restore purchases") {
                Task {
                    await subscriptions.restore()
                }
            }
            .disabled(subscriptions.isBusy)
            Text("Bought Gift Keeper in the app before? Restore brings the purchase back and opens the app.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var signOutRow: some View {
        Button("Sign out", role: .destructive) {
            Task {
                await session.signOut()
            }
        }
        .font(.subheadline)
    }
}

/// A status message on the paywall, set apart from the plan
/// choices: soft amber card, like the web gate's notice box.
private struct StatusCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.amberSoft, in: RoundedRectangle(cornerRadius: 12))
    }
}

private extension View {
    func statusCard() -> some View { modifier(StatusCardModifier()) }
}
