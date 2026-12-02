import SwiftUI
import StoreKit

struct PaywallView: View {
    @EnvironmentObject private var store: StoreManager
    @Environment(\.dismiss) private var dismiss

    private let proFeatures: [(icon: String, title: String, subtitle: String)] = [
        ("plus.square.on.square", "Unlimited Custom Exercises", "Add Pull-ups, Planks (sec), Kettlebell Swings, or any movement."),
        ("heart.fill", "Apple Health Sync", "Automatically log completed sets as indoor micro-workouts."),
        ("calendar", "Workday & Custom Day Schedules", "Run prompts Monday–Friday only or pick exact active days."),
        ("square.and.arrow.up", "CSV History Export", "Export your complete set log anytime for personal analytics.")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 44))
                            .foregroundStyle(.blue.gradient)
                            .padding(18)
                            .background(Color.blue.opacity(0.12))
                            .clipShape(Circle())

                        Text("HourlyFitness Pro")
                            .font(.title.bold())
                        Text("Unlock full customization, workday schedules, and Apple Health sync — still 100% private on your device.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                    }
                    .padding(.top, 12)

                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(proFeatures, id: \.title) { feature in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: feature.icon)
                                    .font(.title3)
                                    .foregroundStyle(.blue)
                                    .frame(width: 28)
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
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal)

                    // Dynamically renders whichever StoreKit 2 products are configured in App Store Connect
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
                            ForEach(store.products, id: \.id) { product in
                                Button {
                                    Task {
                                        let unlocked = await store.purchase(product)
                                        if unlocked { dismiss() }
                                    }
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(product.displayName)
                                                .font(.headline)
                                            Text(product.description)
                                                .font(.caption)
                                                .opacity(0.85)
                                        }
                                        Spacer()
                                        Text(product.displayPrice)
                                            .font(.headline.bold())
                                    }
                                    .padding()
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(store.isLoading)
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

                    VStack(spacing: 8) {
                        Button("Restore Purchases") {
                            Task {
                                await store.restorePurchases()
                                if store.isProUnlocked { dismiss() }
                            }
                        }
                        .font(.subheadline.weight(.semibold))

                        HStack(spacing: 16) {
                            Link("Privacy Policy", destination: URL(string: "https://github.com/vicks1981/HourlyFitness/blob/main/docs/privacy-policy.md")!)
                            Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.bottom, 24)
                }
            }
            .background(Color(.systemGroupedBackground))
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
}
