import SwiftUI

@main
struct AgendaApp: App {
    @StateObject private var store = Store()
    @StateObject private var purchases = Purchases()
    @StateObject private var router: NotificationRouter
    @Environment(\.scenePhase) private var phase

    init() {
        let router = NotificationRouter()
        _router = StateObject(wrappedValue: router)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(purchases)
                .environmentObject(router)
                .tint(.brand)
                .task { await purchases.start() }
                .onChange(of: phase) { _, p in
                    if p == .background { Reminders.reschedule(store.data); LiveCard.sync(store.data, pro: purchases.hasPro) }
                    if p == .active { LiveCard.sync(store.data, pro: purchases.hasPro) }
                }
        }
    }
}

enum Tab: Hashable { case agenda, clients, caixa }

struct Incoming: Identifiable { let id = UUID(); var request: Codes.Request?; var table: String? }

struct RootView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var purchases: Purchases
    @EnvironmentObject var router: NotificationRouter
    @State private var tab: Tab = Launch.has("-tab-clients") ? .clients : (Launch.has("-tab-caixa") ? .caixa : .agenda)
    @State private var showPaywall = Launch.uiTesting && Launch.has("-paywall")
    @State private var incoming: Incoming?
    @State private var milestone: Int?

    var body: some View {
        Group {
            if Launch.uiTesting && Launch.has("-lock-preview") {
                LockPreview()
            } else if store.data.settings.industry == nil {
                OnboardingView()
            } else {
                TabView(selection: $tab) {
                    AgendaScreen(showPaywall: $showPaywall, incoming: $incoming)
                        .tabItem { Label(L.t("tab.agenda"), systemImage: "calendar") }
                        .tag(Tab.agenda)
                    ClientsScreen(showPaywall: $showPaywall)
                        .tabItem { Label(L.t("tab.clients"), systemImage: "person.2") }
                        .tag(Tab.clients)
                    CaixaScreen(showPaywall: $showPaywall)
                        .tabItem { Label(L.t("tab.caixa"), systemImage: "banknote") }
                        .tag(Tab.caixa)
                }
            }
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .sheet(item: $incoming) { IncomingSheet(incoming: $0) }
        .sheet(item: Binding(get: { milestone.map(MilestoneBox.init) }, set: { if $0 == nil { milestone = nil } })) { box in
            VStack(spacing: 18) {
                Image(uiImage: RecapImage.milestone(box.id)).resizable().scaledToFit().frame(maxWidth: 280).clipShape(RoundedRectangle(cornerRadius: 20))
                ShareButton(items: { [RecapImage.milestone(box.id)] }, label: L.t("image.share"), id: "milestone.share", prominent: true)
            }
            .padding(24).presentationDetents([.medium, .large])
        }
        .onChange(of: Money.completedCount(store.data)) { _, _ in
            if let m = Milestones.pending(store.data) { store.data.milestonesShown = Milestones.steps.filter { $0 <= Money.completedCount(store.data) }; milestone = m }
        }
        .onChange(of: store.data.appointments.count) { old, new in
            guard new > old, store.data.settings.nightlyConfirm, !Launch.uiTesting else { return }
            Task { if await Reminders.requestPermission() { Reminders.reschedule(store.data) } }
        }
        .onReceive(router.$openConfirm) { if $0 { tab = .agenda } }
        .onOpenURL { url in
            let text = url.absoluteString.removingPercentEncoding ?? url.absoluteString
            incoming = RootView.parse(text)
        }
    }

    static func parse(_ text: String) -> Incoming? {
        if let r = Codes.decodeRequest(text) { return Incoming(request: r) }
        if Codes.decodeTable(text) != nil { return Incoming(table: text) }
        return nil
    }
}

struct IncomingSheet: View {
    var incoming: Incoming
    @EnvironmentObject var store: Store
    @EnvironmentObject var purchases: Purchases
    @Environment(\.dismiss) private var dismiss
    @State private var result: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let r = incoming.request {
                    let clash = Scheduling.conflicts(in: store.data, start: r.startDate, minutes: r.m)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.n).font(.title3.bold())
                        Text(r.sv.joined(separator: " + ")).foregroundStyle(.secondary)
                        Text("\(L.day(r.startDate)) · \(L.time(r.startDate)) · \(r.m) min · \(L.money(r.p, symbol: store.data.settings.currencySymbol))")
                    }.surface()
                    if let c = clash.first {
                        Text(L.f("conflict.with %@ %@", c.clientName, L.time(c.start))).foregroundStyle(Color.danger).font(.callout)
                    }
                    Button {
                        guard Gate.canAddAppointment(store.data, on: r.startDate, pro: purchases.hasPro) else { result = L.f("limit.appointments %lld", AppData.freeMonthlyAppointments); return }
                        _ = store.accept(r); dismiss()
                    } label: { Text(L.t("request.confirm")).frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).accessibilityIdentifier("request.confirm")
                } else if let t = incoming.table, let list = Codes.decodeTable(t) {
                    Text(L.f("table.import %lld", list.count)).font(.headline)
                    ForEach(list.prefix(8)) { s in
                        HStack { Text(s.name); Spacer(); Text(L.money(s.price)).foregroundStyle(.secondary) }
                    }.surface()
                    Button { result = L.f("table.added %lld", store.importTable(t)) } label: { Text(L.t("table.add")).frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).accessibilityIdentifier("table.add")
                }
                if let result { Text(result).font(.callout).foregroundStyle(.secondary).accessibilityIdentifier("incoming.result") }
                Spacer()
            }
            .padding()
            .background(Color.cream.ignoresSafeArea())
            .navigationTitle(L.t(incoming.request != nil ? "request.title" : "table.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L.t("common.close")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct MilestoneBox: Identifiable { var id: Int }

struct OnboardingView: View {
    @EnvironmentObject var store: Store
    @State private var picked: Industry?

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "calendar.badge.checkmark").font(.system(size: 54)).foregroundStyle(Color.brand)
                    .frame(width: 110, height: 110).background(Color.brand.opacity(0.12), in: Circle()).padding(.top, 30)
                Text(L.t("onboarding.title")).font(.title2.bold()).multilineTextAlignment(.center)
                Text(L.t("onboarding.subtitle")).foregroundStyle(.secondary).multilineTextAlignment(.center)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(Industry.allCases) { i in
                        Button { picked = i } label: {
                            VStack(spacing: 8) {
                                Image(systemName: i.symbol).font(.title2)
                                Text(L.t(i.key)).font(.callout.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity, minHeight: 86)
                            .background(picked == i ? Color.brand.opacity(0.15) : .white, in: RoundedRectangle(cornerRadius: 18))
                            .overlay(RoundedRectangle(cornerRadius: 18).stroke(picked == i ? Color.brand : .clear, lineWidth: 2))
                        }
                        .foregroundStyle(Color.ink)
                        .accessibilityIdentifier("industry.\(i.rawValue)")
                    }
                }
                Button { if let p = picked { store.choose(industry: p, usePresets: true) } } label: {
                    Text(L.t("onboarding.presets")).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent).disabled(picked == nil).accessibilityIdentifier("onboarding.presets")
                Button(L.t("onboarding.empty")) { if let p = picked { store.choose(industry: p, usePresets: false) } }
                    .font(.footnote).disabled(picked == nil).accessibilityIdentifier("onboarding.empty")
                Text(L.t("onboarding.offline")).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(24)
        }
        .background(Color.cream.ignoresSafeArea())
    }
}
