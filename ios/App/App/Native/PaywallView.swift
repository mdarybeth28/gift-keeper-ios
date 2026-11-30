import SwiftUI

/// The native waiting room — shown when a signed-in account is not
/// in yet (no Apple entitlement, no backend approval), the native
/// twin of the web app's gate screen. Its wording carries the web
/// gate's own facts: Gift Keeper is $15.99 a year, check out with
/// this same email, and paying lets you in by itself.
///
/// It offers BOTH payment doors side by side, neither hidden:
///   1. Apple IAP (required to exist; the primary in-app door).
///   2. The web Stripe link-out, behind StoreConfig.linkOutEnabledUS
///      (US storefront rule; one-line switch).
/// Both doors open automatically (build 8): an Apple purchase
/// opens the app from the verified entitlement itself, the
/// moment it finishes — the brief "finishing setup" state is
/// just the handoff. A website payment lands on the backend
/// approved list by itself (the Stripe webhook adds the email —
/// no manual approval step), and while that row is still on its
/// way this screen says so and offers Check again instead of
/// pretending.
///
/// Layout cleaned up for 1.0.4 (Mary's word: "cleaner"): one
/// short header, the plan choices, the website door, then
/// restore and sign out — same doors, same states, same words
/// wherever the words carry facts.
struct PaywallView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var approval: ApprovalStore
    @EnvironmentObject private var subscriptions: SubscriptionStore
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                header
                statusSection
                appleDoor
                if StoreConfig.linkOutEnabledUS { webDoor }
                restoreRow
                signOutRow
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .task {
            subscriptions.start()
            if approval.state == .unknown {
                await approval.check(session: session)
            }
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
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.red)
                checkAgainButton
            }
            .statusCard()
        default:
            if approval.state == .waiting {
                VStack(alignment: .leading, spacing: 8) {
                    Text("This email isn't on the approved list yet. Just paid? Give it a minute, then tap Check again. Use the same email you paid with.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    checkAgainButton
                }
                .statusCard()
            } else if approval.state == .checkFailed {
                VStack(alignment: .leading, spacing: 8) {
                    Text("We couldn't check your access just now — check your connection and tap Check again.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    checkAgainButton
                }
                .statusCard()
            }
        }
    }

    private var checkAgainButton: some View {
        Button("Check again") {
            Task { await approval.check(session: session) }
        }
        .disabled(approval.state == .checking)
    }

    private var appleDoor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Choose your plan")
                .font(.headline)
            if subscriptions.products.isEmpty {
                Text(subscriptions.phase == .loadingProducts
                     ? "Loading the subscription options…"
                     : "The subscription options could not be loaded from Apple right now. Check your connection, or use the website door below.")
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
                            await subscriptions.purchase(productID: product.id, session: session) {
                                _ = await approval.checkUntilApproved(session: session)
                            }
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

    private var webDoor: some View {
        VStack(spacing: 8) {
            Button("Pay on our website — $15.99 a year") {
                openURL(StoreConfig.webYearlyURL)
            }
            .buttonStyle(SecondaryButtonStyle())
            Text("Same price, same account. Use this same email at checkout — then come back here and tap \"Check again.\"")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var restoreRow: some View {
        VStack(spacing: 6) {
            Button("Restore purchases") {
                Task {
                    await subscriptions.restore()
                    _ = await approval.checkUntilApproved(session: session, attempts: 3, delaySeconds: 3)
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
                approval.reset()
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
