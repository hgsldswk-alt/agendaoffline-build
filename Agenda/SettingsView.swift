import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct SettingsView: View {
    @Binding var showPaywall: Bool
    @EnvironmentObject var store: Store
    @EnvironmentObject var purchases: Purchases
    @Environment(\.dismiss) private var dismiss
    @State private var editingService: Service?
    @State private var importing = false
    @State private var importingCSV = false
    @State private var message: String?
    @State private var notificationsDenied = false
    @Environment(\.scenePhase) private var phase

    private func checkNotifications() async {
        notificationsDenied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L.t("settings.business")) {
                    TextField(L.t("settings.name"), text: $store.data.settings.businessName).accessibilityIdentifier("settings.name")
                    TextField(L.t("settings.pix"), text: $store.data.settings.pixKey)
                    TextField(L.t(Phone.knowsRegion ? "settings.whatsapp" : "settings.whatsapp.plus"),
                              text: Binding(get: { store.data.settings.whatsapp ?? "" }, set: { store.data.settings.whatsapp = $0.isEmpty ? nil : $0 }))
                        .keyboardType(.phonePad).accessibilityIdentifier("settings.whatsapp")
                    TextField(L.t("settings.currency"), text: $store.data.settings.currencySymbol)
                }
                Section(L.t("settings.services")) {
                    ForEach(store.data.services) { s in
                        Button { editingService = s } label: {
                            HStack {
                                Circle().fill(Color.service(s.color)).frame(width: 10)
                                Text(s.name).foregroundStyle(Color.ink)
                                Spacer()
                                Text("\(s.minutes) min · \(L.money(s.price, symbol: store.data.settings.currencySymbol))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { idx in idx.map { store.data.services[$0].id }.forEach(store.deleteService) }
                    Button { editingService = Service(name: "", price: 0, minutes: 60, color: store.data.services.count % 6) } label: { Label(L.t("settings.service.add"), systemImage: "plus") }
                        .accessibilityIdentifier("settings.service.add")
                    Button {
                        let n = store.importTable(UIPasteboard.general.string ?? "")
                        message = n > 0 ? L.f("table.added %lld", n) : L.t("table.none")
                    } label: { Label(L.t("table.paste"), systemImage: "doc.on.clipboard") }
                }
                Section(L.t("settings.hours")) {
                    NavigationLink(L.t("settings.hours.edit")) { HoursEditor() }
                    Stepper(L.f("settings.step %lld", store.data.settings.slotStep), value: $store.data.settings.slotStep, in: 5...60, step: 5)
                }
                Section(L.t("settings.templates")) {
                    ForEach(TemplateKind.allCases) { k in
                        NavigationLink(L.t(k.key)) { TemplateEditor(kind: k) }
                    }
                }
                Section(L.t("settings.reminders")) {
                    Toggle(L.t("settings.nightly"), isOn: $store.data.settings.nightlyConfirm)
                        .onChange(of: store.data.settings.nightlyConfirm) { _, on in if on { Task { _ = await Reminders.requestPermission(); await checkNotifications() } } }
                    if store.data.settings.nightlyConfirm && notificationsDenied {
                        Button { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } } label: {
                            Label(L.t("settings.nightly.denied"), systemImage: "bell.slash.fill").foregroundStyle(Color.wait)
                        }
                        .accessibilityIdentifier("settings.nightly.denied")
                    }
                    Stepper(L.f("settings.nightly.hour %lld", store.data.settings.nightlyHour), value: $store.data.settings.nightlyHour, in: 17...23)
                    Toggle(isOn: Binding(get: { store.data.settings.liveActivity && purchases.hasPro }, set: { v in
                        if purchases.hasPro { store.data.settings.liveActivity = v } else { showPaywall = true }
                    })) { Label(L.t("settings.live"), systemImage: purchases.hasPro ? "iphone" : "lock.fill") }
                }
                Section(L.t("settings.images")) {
                    Toggle(L.t("settings.appname"), isOn: $store.data.settings.showAppName)
                    Toggle(L.t("settings.recapincome"), isOn: $store.data.settings.showIncomeOnRecap)
                }
                Section(footer: Text(L.t("settings.backup.footer"))) {
                    ShareButton(items: { [backupFile()] }, label: L.t("settings.backup.export"), id: "settings.backup")
                    Button { importing = true } label: { Label(L.t("settings.backup.import"), systemImage: "square.and.arrow.down") }
                    if purchases.hasPro {
                        ShareButton(items: { [csvFile()] }, label: L.t("settings.csv.export"), symbol: "tablecells", id: "settings.csv")
                        Button { importingCSV = true } label: { Label(L.t("settings.csv.import"), systemImage: "person.crop.rectangle.stack") }
                    } else {
                        Button { showPaywall = true } label: { Label(L.t("settings.csv.locked"), systemImage: "lock.fill") }
                    }
                }
                Section(L.t("settings.purchase")) {
                    if purchases.hasPro { Label(L.t("paywall.owned"), systemImage: "checkmark.seal.fill").foregroundStyle(Color.brand) }
                    else { Button(L.t("settings.upgrade")) { showPaywall = true }.accessibilityIdentifier("settings.upgrade") }
                    Button(L.t("settings.restore")) { Task { await purchases.restore() } }
                }
                Section {
                    Link(L.t("settings.privacy"), destination: URL(string: Codes.site + "privacy.html")!)
                    Link(L.t("settings.support"), destination: URL(string: Codes.site)!)
                    Link(destination: URL(string: "mailto:2522855586@qq.com?subject=Agenda%20Offline%20\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")%20Feedback")!) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.t("settings.contact"))
                            Text(L.t("settings.feedback")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text(L.t("settings.trademark")).font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(L.t("settings.title"))
            .task { await checkNotifications() }
            .onChange(of: phase) { _, p in if p == .active { Task { await checkNotifications() } } }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L.t("common.done")) { dismiss() }.accessibilityIdentifier("settings.done") } }
            .sheet(item: $editingService) { ServiceEditor(service: $0) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result, url.startAccessingSecurityScopedResource() else { return }
                defer { url.stopAccessingSecurityScopedResource() }
                message = (try? Data(contentsOf: url)).map { store.restore(from: $0) } == true ? L.t("settings.backup.restored") : L.t("settings.backup.bad")
            }
            .fileImporter(isPresented: $importingCSV, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                guard case .success(let url) = result, url.startAccessingSecurityScopedResource() else { return }
                defer { url.stopAccessingSecurityScopedResource() }
                let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                message = L.f("csv.added %lld", store.importClientsCSV(text, pro: purchases.hasPro))
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button(L.t("common.ok")) {} }
        }
    }

    private func backupFile() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Agenda-backup-\(Date().formatted(.iso8601.year().month().day())).json")
        try? store.backupData().write(to: url)
        return url
    }

    private func csvFile() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("clientes.csv")
        try? store.clientsCSV().write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

struct ServiceEditor: View {
    @State var service: Service
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                TextField(L.t("service.name"), text: $service.name).accessibilityIdentifier("service.name")
                TextField(L.t("service.price"), value: $service.price, format: .number).keyboardType(.decimalPad).accessibilityIdentifier("service.price")
                Stepper(L.f("service.minutes %lld", service.minutes), value: $service.minutes, in: 5...600, step: 5)
                HStack {
                    ForEach(0..<6, id: \.self) { i in
                        Circle().fill(Color.service(i)).frame(width: 28)
                            .overlay(Circle().stroke(Color.ink, lineWidth: service.color == i ? 2 : 0))
                            .onTapGesture { service.color = i }
                    }
                }
                if store.data.services.contains(where: { $0.id == service.id }) {
                    Button(L.t("common.delete"), role: .destructive) { store.deleteService(service.id); dismiss() }
                }
            }
            .navigationTitle(L.t("settings.services"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L.t("common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("common.save")) { service.name = service.name.trimmingCharacters(in: .whitespaces); store.save(service); dismiss() }
                        .disabled(service.name.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("service.save")
                }
            }
        }
    }
}

struct HoursEditor: View {
    @EnvironmentObject var store: Store
    private func time(_ minute: Int) -> Date { Scheduling.date(Date(), minute: minute) }
    private func minute(_ d: Date) -> Int { Calendar.current.component(.hour, from: d) * 60 + Calendar.current.component(.minute, from: d) }
    var body: some View {
        Form {
            ForEach(0..<7, id: \.self) { i in
                Section(Calendar.current.weekdaySymbols[i]) {
                    Toggle(L.t("hours.open"), isOn: $store.data.settings.week[i].open)
                    if store.data.settings.week[i].open {
                        DatePicker(L.t("hours.from"), selection: Binding(get: { time(store.data.settings.week[i].startMinute) }, set: { store.data.settings.week[i].startMinute = minute($0) }), displayedComponents: .hourAndMinute)
                        DatePicker(L.t("hours.to"), selection: Binding(get: { time(store.data.settings.week[i].endMinute) }, set: { store.data.settings.week[i].endMinute = minute($0) }), displayedComponents: .hourAndMinute)
                    }
                }
            }
            Section(L.t("hours.break")) {
                Toggle(L.t("hours.break.on"), isOn: Binding(get: { store.data.settings.breakStart != nil }, set: { on in
                    store.data.settings.breakStart = on ? 720 : nil; store.data.settings.breakEnd = on ? 780 : nil }))
                if let bs = store.data.settings.breakStart, let be = store.data.settings.breakEnd {
                    DatePicker(L.t("hours.from"), selection: Binding(get: { time(bs) }, set: { store.data.settings.breakStart = minute($0) }), displayedComponents: .hourAndMinute)
                    DatePicker(L.t("hours.to"), selection: Binding(get: { time(be) }, set: { store.data.settings.breakEnd = minute($0) }), displayedComponents: .hourAndMinute)
                }
            }
        }
        .navigationTitle(L.t("settings.hours"))
    }
}

struct TemplateEditor: View {
    var kind: TemplateKind
    @EnvironmentObject var store: Store
    @State private var text = ""
    var body: some View {
        Form {
            Section(footer: Text(L.t("template.vars"))) {
                TextEditor(text: $text).frame(minHeight: 160)
            }
            Button(L.t("template.reset")) { text = L.t("template.\(kind.rawValue).default") }
        }
        .navigationTitle(L.t(kind.key))
        .onAppear { text = Templates.text(kind, settings: store.data.settings) }
        .onDisappear { store.data.settings.templates[kind] = text == L.t("template.\(kind.rawValue).default") ? nil : text }
    }
}
