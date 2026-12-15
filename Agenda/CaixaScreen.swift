import SwiftUI

enum Period: String, CaseIterable, Identifiable { case today, week, month, year; var id: String { rawValue } }

struct CaixaScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var purchases: Purchases
    @Binding var showPaywall: Bool
    @State private var period: Period = .month
    @State private var showSettings = Launch.has("-settings")
    @State private var addingExpense = false
    @State private var showRecap = false

    private var interval: DateInterval {
        let cal = Calendar.current
        switch period {
        case .today: return cal.dateInterval(of: .day, for: Clock.now)!
        case .week: return cal.dateInterval(of: .weekOfYear, for: Clock.now)!
        case .month: return cal.dateInterval(of: .month, for: Clock.now)!
        case .year: return cal.dateInterval(of: .year, for: Clock.now)!
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("", selection: Binding(get: { period }, set: { p in
                        if p == .month || purchases.hasPro { period = p } else { showPaywall = true }
                    })) { ForEach(Period.allCases) { Text(L.t("period.\($0.rawValue)")).tag($0) } }
                        .pickerStyle(.segmented).accessibilityIdentifier("caixa.period")
                    let s = Money.summary(store.data, from: interval.start, to: interval.end)
                    let sym = store.data.settings.currencySymbol
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L.t("caixa.income")).font(.subheadline).foregroundStyle(.secondary)
                        Text(L.money(s.income, symbol: sym)).font(.system(size: 40, weight: .bold, design: .rounded)).accessibilityIdentifier("caixa.income")
                        HStack {
                            stat(L.t("caixa.expenses"), L.money(s.expenses, symbol: sym), .danger)
                            stat(L.t("caixa.profit"), L.money(s.profit, symbol: sym), .ok)
                            stat(L.t("caixa.services"), "\(s.count)", .teal)
                        }
                    }.surface()
                    if period == .month || period == .year { chart }
                    owedSection
                    expensesSection
                    ShareButton(items: { [RecapImage.render(store.data, year: Calendar.current.component(.year, from: Clock.now))] },
                                label: L.t("recap.share"), symbol: "sparkles", id: "caixa.recap")
                        .buttonStyle(.bordered)
                }
                .padding()
            }
            .background(Color.cream.ignoresSafeArea())
            .navigationTitle(L.t("tab.caixa"))
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { showSettings = true } label: { Image(systemName: "gearshape") }.accessibilityIdentifier("caixa.settings") } }
            .sheet(isPresented: $showSettings) { SettingsView(showPaywall: $showPaywall) }
            .sheet(isPresented: $addingExpense) { ExpenseEditor() }
        }
    }

    private func stat(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout.bold()).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chart: some View {
        let cal = Calendar.current
        let buckets: [(String, Double)] = {
            if period == .month {
                let days = cal.range(of: .day, in: .month, for: Clock.now)!.count
                return (0..<days).map { i in
                    let d = cal.date(byAdding: .day, value: i, to: interval.start)!
                    return ("\(i + 1)", Money.summary(store.data, from: d, to: cal.date(byAdding: .day, value: 1, to: d)!).income)
                }
            }
            return (0..<12).map { i in
                let d = cal.date(byAdding: .month, value: i, to: interval.start)!
                return (d.formatted(.dateTime.month(.narrow)), Money.month(store.data, of: d).income)
            }
        }()
        let top = max(buckets.map(\.1).max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(buckets.enumerated()), id: \.offset) { _, b in
                RoundedRectangle(cornerRadius: 2).fill(b.1 > 0 ? Color.brand : Color.muted.opacity(0.2))
                    .frame(height: max(3, 90 * b.1 / top))
            }
        }
        .frame(height: 90).surface()
    }

    @ViewBuilder private var owedSection: some View {
        let owing = store.data.clients.filter { Money.owed(by: $0.id, in: store.data) > 0 }
        if !owing.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(L.t("caixa.owed")).font(.headline)
                ForEach(owing) { c in
                    HStack {
                        Text(c.name)
                        Spacer()
                        Text(L.money(Money.owed(by: c.id, in: store.data), symbol: store.data.settings.currencySymbol)).foregroundStyle(Color.wait).bold()
                        Button(L.t("client.settle")) { store.settle(client: c.id, method: "Pix") }.buttonStyle(.bordered).controlSize(.small)
                    }
                }
            }.surface()
        }
    }

    private var expensesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L.t("caixa.expenses")).font(.headline)
                Spacer()
                Button { addingExpense = true } label: { Image(systemName: "plus.circle.fill") }.accessibilityIdentifier("caixa.addexpense")
            }
            let list = store.data.expenses.filter { interval.contains($0.date) }.sorted { $0.date > $1.date }
            if list.isEmpty { Text(L.t("caixa.noexpenses")).font(.callout).foregroundStyle(.secondary) }
            ForEach(list) { e in
                HStack {
                    VStack(alignment: .leading) { Text(e.note.isEmpty ? L.t("caixa.expense") : e.note); Text(L.day(e.date)).font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    Text("−" + L.money(e.amount, symbol: store.data.settings.currencySymbol)).foregroundStyle(Color.danger)
                }
                .contextMenu { Button(L.t("common.delete"), role: .destructive) { store.deleteExpense(e.id) } }
            }
        }.surface()
    }
}

struct ExpenseEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var amount: Double?
    @State private var note = ""
    @State private var date = Clock.now
    var body: some View {
        NavigationStack {
            Form {
                TextField(L.t("caixa.amount"), value: $amount, format: .number).keyboardType(.decimalPad).accessibilityIdentifier("expense.amount")
                TextField(L.t("caixa.note"), text: $note)
                DatePicker(L.t("booking.day"), selection: $date, displayedComponents: .date)
            }
            .navigationTitle(L.t("caixa.expense"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L.t("common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("common.save")) { store.save(Expense(date: date, amount: amount ?? 0, note: note)); dismiss() }
                        .disabled((amount ?? 0) <= 0).accessibilityIdentifier("expense.save")
                }
            }
        }
        .presentationDetents([.medium])
    }
}
