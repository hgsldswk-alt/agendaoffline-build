import SwiftUI
import PhotosUI

enum ClientSort: String, CaseIterable, Identifiable { case name, recent, owed; var id: String { rawValue } }

struct ClientsScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var purchases: Purchases
    @Binding var showPaywall: Bool
    @State private var query = ""
    @State private var sort: ClientSort = .name
    @State private var editing: Client?
    @State private var showComeback = false

    private var list: [Client] {
        let d = store.data
        let base = d.clients.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.phone.contains(query) }
        switch sort {
        case .name: return base.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        case .recent: return base.sorted { (Money.lastVisit(of: $0.id, in: d) ?? .distantPast) > (Money.lastVisit(of: $1.id, in: d) ?? .distantPast) }
        case .owed: return base.filter { Money.owed(by: $0.id, in: d) > 0 }.sorted { Money.owed(by: $0.id, in: d) > Money.owed(by: $1.id, in: d) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                let birthdays = Money.birthdaysToday(store.data)
                let comeback = Money.comeback(store.data)
                if !birthdays.isEmpty || !comeback.isEmpty {
                    Section {
                        ForEach(birthdays) { c in
                            NavigationLink { ClientDetail(clientID: c.id, showPaywall: $showPaywall) } label: {
                                Label(L.f("client.birthday %@", c.name), systemImage: "gift.fill").foregroundStyle(Color.brand)
                            }
                        }
                        if !comeback.isEmpty {
                            Button { if purchases.hasPro { showComeback = true } else { showPaywall = true } } label: {
                                Label(L.f("comeback.count %lld", comeback.count), systemImage: "arrow.uturn.backward.circle")
                            }
                            .accessibilityIdentifier("clients.comeback")
                        }
                    }
                }
                Picker("", selection: $sort) { ForEach(ClientSort.allCases) { Text(L.t("sort.\($0.rawValue)")).tag($0) } }
                    .pickerStyle(.segmented).listRowBackground(Color.clear)
                if store.data.clients.isEmpty {
                    StateBanner(symbol: "person.2", text: L.t("clients.empty"), tint: .muted, button: L.t("clients.add"), buttonID: "clients.empty.add", action: { add() })
                        .listRowBackground(Color.clear)
                }
                ForEach(list) { c in
                    NavigationLink { ClientDetail(clientID: c.id, showPaywall: $showPaywall) } label: { ClientRow(client: c) }
                        .accessibilityIdentifier("client.row")
                }
                if !purchases.hasPro && store.data.clients.count >= AppData.freeClients - 5 {
                    Text(L.f("limit.clients %lld %lld", store.data.clients.count, AppData.freeClients)).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .searchable(text: $query, prompt: L.t("clients.search"))
            .scrollContentBackground(.hidden)
            .background(Color.cream.ignoresSafeArea())
            .navigationTitle(L.t("tab.clients"))
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { add() } label: { Image(systemName: "person.badge.plus") }.accessibilityIdentifier("clients.add") } }
            .sheet(item: $editing) { ClientEditor(client: $0) }
            .sheet(isPresented: $showComeback) { ComebackSheet() }
        }
    }

    private func add() {
        guard Gate.canAddClient(store.data, pro: purchases.hasPro) else { showPaywall = true; return }
        editing = Client(name: "")
    }
}

struct ClientRow: View {
    @EnvironmentObject var store: Store
    var client: Client
    var body: some View {
        let owed = Money.owed(by: client.id, in: store.data)
        HStack(spacing: 12) {
            Text(String(client.name.prefix(1))).font(.headline).foregroundStyle(.white)
                .frame(width: 38, height: 38).background(Color.service(client.name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 6), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(client.name).font(.body.weight(.medium))
                if let last = Money.lastVisit(of: client.id, in: store.data) {
                    Text(L.f("client.last %@", last.formatted(date: .abbreviated, time: .omitted))).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if owed > 0 { Chip(text: L.f("client.owes %@", L.money(owed, symbol: store.data.settings.currencySymbol)), color: .wait) }
        }
    }
}

struct ClientDetail: View {
    var clientID: UUID
    @Binding var showPaywall: Bool
    @EnvironmentObject var store: Store
    @EnvironmentObject var purchases: Purchases
    @State private var editing: Client?
    @State private var photo: PhotosPickerItem?
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let c = store.data.clients.first(where: { $0.id == clientID }) {
            let visits = store.data.appointments.filter { $0.clientID == c.id }.sorted { $0.start > $1.start }
            let owed = Money.owed(by: c.id, in: store.data)
            List {
                if owed > 0 {
                    Section {
                        HStack {
                            Label(L.f("client.owes %@", L.money(owed, symbol: store.data.settings.currencySymbol)), systemImage: "exclamationmark.circle.fill").foregroundStyle(Color.wait).bold()
                            Spacer()
                            Button(L.t("client.settle")) { store.settle(client: c.id, method: "Pix") }.buttonStyle(.bordered).accessibilityIdentifier("client.settle")
                        }
                    }
                }
                Section {
                    if !c.phone.isEmpty {
                        HStack {
                            Text(c.phone)
                            Spacer()
                            Button { WhatsApp.open(Templates.whatsappURL(phone: c.phone, text: "")) } label: { Image(systemName: "message.fill") }
                        }
                    }
                    if let b = c.birthday { Label(b.formatted(.dateTime.day().month(.wide)), systemImage: "gift") }
                    if !c.notes.isEmpty { Text(c.notes) }
                    if c.birthday != nil || owed == 0, let url = templateURL(c) {
                        Button { WhatsApp.open(url) } label: { Label(L.t(Money.birthdaysToday(store.data).contains(c) ? "whats.birthday" : "whats.comeback"), systemImage: "paperplane") }
                    }
                }
                Section(L.t("client.photos")) {
                    if purchases.hasPro {
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(c.photos, id: \.self) { name in
                                    if let img = Photos.load(name) { Image(uiImage: img).resizable().scaledToFill().frame(width: 90, height: 90).clipShape(RoundedRectangle(cornerRadius: 12)) }
                                }
                                PhotosPicker(selection: $photo, matching: .images) {
                                    Image(systemName: "plus").frame(width: 90, height: 90).background(Color.brand.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                                }
                            }
                        }
                    } else {
                        Button(L.t("client.photos.locked")) { showPaywall = true }
                    }
                }
                Section(L.f("client.visits %lld", visits.filter { $0.status == .done }.count)) {
                    ForEach(visits) { a in
                        HStack {
                            VStack(alignment: .leading) { Text(a.title); Text(L.day(a.start)).font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            Chip(text: L.t(a.payment == .fiado ? "pay.fiado" : a.status.key), color: a.payment == .fiado ? .wait : a.status.color)
                        }
                    }
                }
                Section { Button(L.t("common.delete"), role: .destructive) { confirmDelete = true } }
            }
            .navigationTitle(c.name)
            .toolbar { Button(L.t("common.edit")) { editing = c } }
            .sheet(item: $editing) { ClientEditor(client: $0) }
            .confirmationDialog(L.t("client.delete.confirm"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(L.t("common.delete"), role: .destructive) { store.deleteClient(c.id); dismiss() }
            }
            .onChange(of: photo) { _, item in
                Task {
                    guard let item, let raw = try? await item.loadTransferable(type: Data.self), let name = Photos.save(raw) else { return }
                    var copy = c; copy.photos.append(name); store.save(copy)
                }
            }
        }
    }

    private func templateURL(_ c: Client) -> URL? {
        let kind: TemplateKind = Money.birthdaysToday(store.data).contains(c) ? .birthday : .comeback
        let text = Templates.fill(Templates.text(kind, settings: store.data.settings), values: [.name: c.name.split(separator: " ").first.map(String.init) ?? c.name])
        return Templates.whatsappURL(phone: c.phone, text: text)
    }
}

enum Photos {
    static var dir: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Store.groupID)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("photos", isDirectory: true)
    }
    static func save(_ raw: Data) -> String? {
        guard let img = UIImage(data: raw), let jpg = img.jpegData(compressionQuality: 0.7) else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".jpg"
        return (try? jpg.write(to: dir.appendingPathComponent(name))) != nil ? name : nil
    }
    static func load(_ name: String) -> UIImage? { UIImage(contentsOfFile: dir.appendingPathComponent(name).path) }
}

struct ClientEditor: View {
    @State var client: Client
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var hasBirthday = false

    var body: some View {
        NavigationStack {
            Form {
                TextField(L.t("booking.client.name"), text: $client.name).accessibilityIdentifier("client.name")
                TextField(L.t("booking.phone"), text: $client.phone).keyboardType(.phonePad)
                Toggle(L.t("client.hasbirthday"), isOn: $hasBirthday)
                if hasBirthday {
                    DatePicker(L.t("client.birthday"), selection: Binding(get: { client.birthday ?? Clock.now }, set: { client.birthday = $0 }), displayedComponents: .date)
                }
                TextField(L.t("client.notes"), text: $client.notes, axis: .vertical)
            }
            .navigationTitle(L.t("clients.add"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L.t("common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("common.save")) {
                        if !hasBirthday { client.birthday = nil }
                        client.name = client.name.trimmingCharacters(in: .whitespaces)
                        store.save(client); dismiss()
                    }
                    .disabled(client.name.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("client.save")
                }
            }
            .onAppear { hasBirthday = client.birthday != nil }
        }
    }
}

struct ComebackSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List(Money.comeback(store.data)) { c in
                HStack {
                    VStack(alignment: .leading) {
                        Text(c.name)
                        if let last = Money.lastVisit(of: c.id, in: store.data) { Text(L.f("client.last %@", last.formatted(date: .abbreviated, time: .omitted))).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Button(L.t("confirm.send")) {
                        let text = Templates.fill(Templates.text(.comeback, settings: store.data.settings), values: [.name: c.name.split(separator: " ").first.map(String.init) ?? c.name])
                        WhatsApp.open(Templates.whatsappURL(phone: c.phone, text: text))
                    }.buttonStyle(.borderedProminent)
                }
            }
            .navigationTitle(L.t("comeback.title"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L.t("common.done")) { dismiss() } } }
        }
    }
}
