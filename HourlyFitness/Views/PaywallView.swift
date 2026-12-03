import SwiftUI
import StoreKit

struct PaywallView: View {
    @EnvironmentObject private var store: StoreManager
    @Environment(\.dismiss) private var dismiss

    private let proFeatures: [(icon: String, title: String, subtitle: String)] = [
        ("plus.square.on.square", "Unlimited Custom Exercises", "Add Pull-ups, Planks (sec), Kettlebell Swings, or any movement."),
        ("heart.fill", "Apple Health Sync", "Sync a clean daily workout with active calories and exercise minutes."),
        ("calendar", "Workday & Custom Day Schedules", "Run prompts Monday–Friday only or pick exact active days."),
        ("square.and.arrow.up", "CSV History Export", "Export your complete set log anytime for personal analytics.")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Header (cleanly positioned below navigation bar)
                    VStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 36, weight: .semibold))
                            .foregroundStyle(.blue.gradient)
                            .padding(16)
                            .background(Color.blue.opacity(0.14))
                            .clipShape(Circle())

                        Text("HourlyFitness Pro")
                            .font(.title2.bold())
                        Text("Unlock full customization, workday schedules, and Apple Health sync — 100% private on your device.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                    }
                    .padding(.top, 8)

                    // Feature Card
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(proFeatures, id: \.title) { feature in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: feature.icon)
                                    .font(.title3)
                                    .foregroundStyle(.blue)
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(feature.title)
                                        .font(.subheadline.bold())
                                    Text(feature.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal)

                    // StoreKit 2 Pricing Cards
                    VStack(spacing: 12) {
                        if store.isLoading && store.products.isEmpty {
                            ProgressView("Loading pricing options…")
                                .padding()
                        } else if store.products.isEmpty {
                            VStack(spacing: 8) {
                                Text("Store options will appear once configured in App Store Connect.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                Button("Reload Store Options") {
                                    Task { await store.loadProducts() }
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding()
                        } else {
                            ForEach(orderedProducts, id: \.id) { product in
                                productCardButton(for: product)
                            }
                        }
                    }
                    .padding(.horizontal)

                    if let status = store.statusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }

                    // Restore + App Review Guideline 3.1.2 Legal Footer
                    VStack(spacing: 10) {
                        Button("Restore Purchases") {
                            Task {
                                await store.restorePurchases()
                                if store.isProUnlocked { dismiss() }
                            }
                        }
                        .font(.subheadline.weight(.semibold))

                        Text("Annual subscription renews automatically unless canceled at least 24 hours before the end of the current period in your Apple Account Settings. Lifetime is a single one-time purchase.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20)

                        HStack(spacing: 18) {
                            Link("Privacy Policy", destination: URL(string: "https://github.com/vicks1981/HourlyFitness/blob/main/docs/privacy-policy.md")!)
                            Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Upgrade")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .task {
                if store.products.isEmpty {
                    await store.loadProducts()
                }
            }
        }
    }

    /// Show Lifetime first as Best Value, followed by Annual.
    private var orderedProducts: [Product] {
        store.products.sorted { lhs, rhs in
            if lhs.id == StoreManager.lifetimeProductID { return true }
            if rhs.id == StoreManager.lifetimeProductID { return false }
            return lhs.price < rhs.price
        }
    }

    @ViewBuilder
    private func productCardButton(for product: Product) -> some View {
        let isLifetime = product.id == StoreManager.lifetimeProductID

        Button {
            Task {
                let unlocked = await store.purchase(product)
                if unlocked { dismiss() }
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(isLifetime ? "Lifetime Pro" : "Annual Pro")
                            .font(.headline.bold())
                        if isLifetime {
                            Text("BEST VALUE")
                                .font(.system(size: 10, weight: .heavy))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.white.opacity(0.22))
                                .clipShape(Capsule())
                        }
                    }
                    Text(isLifetime ? "Pay once, own forever · No subscription" : "Billed yearly · Cancel anytime")
                        .font(.caption)
                        .opacity(isLifetime ? 0.9 : 0.75)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 1) {
                    Text(product.displayPrice)
                        .font(.title3.bold())
                        .monospacedDigit()
                    Text(isLifetime ? "one-time" : "per year")
                        .font(.caption2)
                        .opacity(isLifetime ? 0.85 : 0.7)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .foregroundStyle(isLifetime ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isLifetime ? Color.blue : Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isLifetime ? Color.clear : Color.blue.opacity(0.45), lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .disabled(store.isLoading)
    }
}
