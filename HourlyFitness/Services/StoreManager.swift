import Foundation
import StoreKit

/// Native StoreKit 2 manager designed to support Lifetime-only OR Annual + Lifetime hybrid pricing
/// without code changes—only products configured in App Store Connect are presented on the paywall.
@MainActor
final class StoreManager: ObservableObject {
    static let shared = StoreManager()

    static let lifetimeProductID = "com.hourlyfitness.pro.lifetime"
    static let annualProductID = "com.hourlyfitness.pro.annual"
    static let allProductIDs: [String] = [annualProductID, lifetimeProductID]

    @Published private(set) var products: [Product] = []
    @Published private(set) var purchasedProductIDs: Set<String> = []
    @Published private(set) var isLoading = false
    @Published var statusMessage: String?

    #if DEBUG
    @Published var debugUnlockPro: Bool = UserDefaults.standard.bool(forKey: "HourlyFitness.DebugUnlockPro") {
        didSet {
            UserDefaults.standard.set(debugUnlockPro, forKey: "HourlyFitness.DebugUnlockPro")
        }
    }
    #endif

    var isProUnlocked: Bool {
        #if DEBUG
        if debugUnlockPro { return true }
        #endif
        return !purchasedProductIDs.isEmpty
    }

    private var updatesTask: Task<Void, Never>?

    private init() {
        updatesTask = listenForTransactions()
        Task {
            await loadProducts()
            await refreshEntitlements()
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    func loadProducts() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched = try await Product.products(for: Self.allProductIDs)
            products = fetched.sorted { $0.price < $1.price }
        } catch {
            statusMessage = "Unable to load store options right now."
        }
    }

    func purchase(_ product: Product) async -> Bool {
        isLoading = true
        statusMessage = nil
        defer { isLoading = false }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try verify(verification)
                await transaction.finish()
                await refreshEntitlements()
                statusMessage = "HourlyFitness Pro unlocked!"
                return true
            case .userCancelled:
                return false
            case .pending:
                statusMessage = "Purchase is pending approval."
                return false
            @unknown default:
                return false
            }
        } catch {
            statusMessage = "Purchase failed: \(error.localizedDescription)"
            return false
        }
    }

    func restorePurchases() async {
        isLoading = true
        statusMessage = nil
        defer { isLoading = false }

        do {
            try await AppStore.sync()
            await refreshEntitlements()
            statusMessage = isProUnlocked
                ? "Purchases restored!"
                : "No active Pro purchases found for this Apple Account."
        } catch {
            statusMessage = "Restore failed: \(error.localizedDescription)"
        }
    }

    func refreshEntitlements() async {
        var activeIDs: Set<String> = []
        for await result in Transaction.currentEntitlements {
            if let transaction = try? verify(result),
               transaction.revocationDate == nil {
                activeIDs.insert(transaction.productID)
            }
        }
        purchasedProductIDs = activeIDs
    }

    private func listenForTransactions() -> Task<Void, Never> {
        Task.detached { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if let transaction = try? await self.verify(result) {
                    await transaction.finish()
                    await self.refreshEntitlements()
                }
            }
        }
    }

    private func verify<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw StoreError.failedVerification
        case .verified(let safe):
            return safe
        }
    }

    enum StoreError: LocalizedError {
        case failedVerification

        var errorDescription: String? {
            "Transaction verification failed."
        }
    }
}
