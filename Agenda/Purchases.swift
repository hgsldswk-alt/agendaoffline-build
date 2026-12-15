import SwiftUI
import Combine
import Foundation
import StoreKit

@MainActor
final class Purchases: ObservableObject {
    @Published private(set) var entitlement = Entitlement() {
        didSet { UserDefaults(suiteName: Store.groupID)?.set(entitlement.hasPro, forKey: "pro") }
    }
    @Published private(set) var proProduct: Product?
    @Published private(set) var busy = false
    @Published var message: String?

    static let proID = "com.hgsldswk.agendaoffline.pro"
    private var listener: Task<Void, Never>?
    private var started = false

    deinit { listener?.cancel() }

    var hasPro: Bool { entitlement.hasPro }
    var displayPrice: String? {
        if Launch.uiTesting { return "$4.99" }
        return proProduct?.displayPrice
    }

    func start() async {
        guard !started else { return }
        started = true
        guard !Launch.uiTesting else { return }
        listener = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard !Task.isCancelled, let self else { return }
                if case .verified(let t) = result, t.productID == Self.proID { await self.apply(t) }
            }
        }
        await refresh()
        await load()
    }

    func refresh() async {
        var pro = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Self.proID, t.revocationDate == nil { pro = true }
        }
        entitlement.purchasedPro = pro
    }

    func load() async {
        guard proProduct == nil, !Launch.uiTesting else { return }
        proProduct = try? await Product.products(for: [Self.proID]).first { $0.type == .nonConsumable }
        if proProduct == nil { message = L.t("purchase.catalog-error") }
    }

    func buy() async {
        if proProduct == nil { await load() }
        guard !busy, let proProduct else { return }
        busy = true
        defer { busy = false }
        message = nil
        do {
            switch try await proProduct.purchase() {
            case .success(.verified(let t)): await apply(t)
            case .success(.unverified): message = L.t("purchase.verify-error")
            case .pending: message = L.t("purchase.pending")
            case .userCancelled: break
            @unknown default: break
            }
        } catch { message = L.t("purchase.error") }
    }

    func restore() async {
        guard !busy, !Launch.uiTesting else { return }
        busy = true
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            message = L.t(hasPro ? "purchase.restored" : "purchase.none")
        } catch { message = L.t("purchase.restore-error") }
    }

    private func apply(_ t: StoreKit.Transaction) async {
        guard t.productID == Self.proID else { return }
        entitlement.purchasedPro = t.revocationDate == nil
        await t.finish()
    }
}

struct PaywallView: View {
    @EnvironmentObject var purchases: Purchases
    @Environment(\.dismiss) private var dismiss

    private let perks = ["paywall.unlimited", "paywall.reports", "paywall.styles", "paywall.live", "paywall.comeback", "paywall.csv"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "calendar.badge.checkmark").font(.system(size: 56)).foregroundStyle(Color.brand)
                        .frame(width: 110, height: 110).background(Color.brand.opacity(0.12), in: Circle())
                    Text(L.t("paywall.title")).font(.title2.bold()).multilineTextAlignment(.center)
                        .accessibilityIdentifier("paywall.title")
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(perks, id: \.self) { key in
                            Label(L.t(key), systemImage: "checkmark.circle.fill").foregroundStyle(Color.primary)
                                .symbolRenderingMode(.multicolor)
                        }
                    }
                    .surface()
                    Text(L.t("paywall.free")).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if purchases.hasPro {
                        Label(L.t("paywall.owned"), systemImage: "checkmark.seal.fill").foregroundStyle(Color.brand)
                    } else {
                        Button { Task { await purchases.buy() } } label: {
                            Text(purchases.displayPrice.map { L.f("paywall.buy %@", $0) } ?? L.t("paywall.loading"))
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(purchases.busy)
                        .accessibilityIdentifier("paywall.buy")
                        Button(L.t("settings.restore")) { Task { await purchases.restore() } }.font(.footnote)
                    }
                    if let m = purchases.message { Text(m).font(.caption).foregroundStyle(.secondary) }
                }
                .padding(24)
            }
            .background(Color.cream.ignoresSafeArea())
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L.t("common.close")) { dismiss() }.accessibilityIdentifier("paywall.close") } }
        }
    }
}
