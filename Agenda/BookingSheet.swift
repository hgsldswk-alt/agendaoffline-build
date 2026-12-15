import SwiftUI
import ContactsUI

struct BookingDraft: Identifiable { let id = UUID(); var day: Date; var start: Date?; var editing: Appointment? = nil }

struct BookingSheet: View {
    var draft: BookingDraft
    @Binding var showPaywall: Bool
    @EnvironmentObject var store: Store
    @EnvironmentObject var purchases: Purchases
    @Environment(\.dismiss) private var dismiss
    @State private var clientName = ""
    @State private var clientID: UUID?
    @State private var phone = ""
    @State private var picked: [UUID] = []
    @State private var day = Date()
    @State private var start: Date?
    @State private var custom = false
    @State private var customTime = Date()
    @State private var note = ""
    @State private var showContacts = false
    @State private var loaded = false
    @State private var limitPaywall = false

    private var services: [Service] { picked.compactMap { id in store.data.services.first { $0.id == id } } }
    private var minutes: Int { max(services.reduce(0) { $0 + $1.minutes }, 15) }
    private var price: Double { services.reduce(0) { $0 + $1.price } }
    private var chosenStart: Date? { custom ? Scheduling.date(day, minute: Calendar.current.component(.hour, from: customTime) * 60 + Calendar.current.component(.minute, from: customTime)) : start }
    private var conflicts: [Appointment] { chosenStart.map { Scheduling.conflicts(in: store.data, start: $0, minutes: minutes, ignoring: draft.editing?.id) } ?? [] }
    private var suggestions: [Client] {
        let q = clientName.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, clientID == nil else { return [] }
        return store.data.clients.filter { $0.name.localizedCaseInsensitiveContains(q) }.prefix(4).map { $0 }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L.t("booking.client")) {
                    HStack {
                        TextField(L.t("booking.client.name"), text: $clientName)
                            .accessibilityIdentifier("booking.name")
                            .onChange(of: clientName) { _, v in if let id = clientID, store.data.clients.first(where: { $0.id == id })?.name != v { clientID = nil } }
                        Button { showContacts = true } label: { Image(systemName: "person.crop.circle.badge.plus") }
                            .accessibilityIdentifier("booking.contacts")
                    }
                    ForEach(suggestions) { c in
                        Button { clientName = c.name; clientID = c.id; phone = c.phone } label: {
                            HStack { Text(c.name); Spacer(); if Money.owed(by: c.id, in: store.data) > 0 { Chip(text: L.t("client.owes"), color: .wait) } }
                        }
                    }
                    if clientID == nil { TextField(L.t("booking.phone"), text: $phone).keyboardType(.phonePad) }
                }
                Section(L.t("booking.services")) {
                    if store.data.services.isEmpty { Text(L.t("booking.noservices")).foregroundStyle(.secondary) }
                    ForEach(store.data.services) { s in
                        Button { toggle(s.id) } label: {
                            HStack {
                                Circle().fill(Color.service(s.color)).frame(width: 10)
                                Text(s.name).foregroundStyle(Color.ink)
                                Spacer()
                                Text("\(s.minutes) min · \(L.money(s.price, symbol: store.data.settings.currencySymbol))").font(.caption).foregroundStyle(.secondary)
                                Image(systemName: picked.contains(s.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(Color.brand)
                            }
                        }
                        .accessibilityIdentifier("service.\(s.name)")
                    }
                }
                Section(L.t("booking.time")) {
                    DatePicker(L.t("booking.day"), selection: $day, displayedComponents: .date)
                    let times = Scheduling.startTimes(on: day, minutes: minutes, data: dataIgnoringSelf, now: Calendar.current.isDate(day, inSameDayAs: Clock.now) ? Clock.now : nil)
                    if !custom {
                        if times.isEmpty { Text(L.t("booking.nofree")).foregroundStyle(.secondary) }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(times, id: \.self) { t in
                                    Button(L.time(t)) { start = t }
                                        .buttonStyle(.bordered).tint(start == t ? .brand : .gray)
                                        .accessibilityIdentifier("time.\(L.time(t))")
                                }
                            }
                        }
                    } else {
                        DatePicker(L.t("booking.customtime"), selection: $customTime, displayedComponents: .hourAndMinute)
                    }
                    Toggle(L.t("booking.custom"), isOn: $custom).accessibilityIdentifier("booking.custom")
                    if let c = conflicts.first {
                        Text(L.f("conflict.with %@ %@", c.clientName, L.time(c.start))).foregroundStyle(Color.danger).font(.callout)
                            .accessibilityIdentifier("booking.conflict")
                    }
                }
                Section { TextField(L.t("booking.note"), text: $note, axis: .vertical) }
                Section {
                    HStack { Text(L.t("booking.total")); Spacer(); Text("\(minutes) min · \(L.money(price, symbol: store.data.settings.currencySymbol))").bold() }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.cream.ignoresSafeArea())
            .navigationTitle(L.t(draft.editing == nil ? "booking.new" : "booking.edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L.t("common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t(conflicts.isEmpty ? "common.save" : "booking.squeeze.save")) { save() }
                        .bold().disabled(!canSave).accessibilityIdentifier("booking.save")
                }
            }
            .sheet(isPresented: $showContacts) {
                ContactPicker { name, number in clientName = name; phone = number; clientID = store.client(named: name)?.id }
            }
            .onAppear(perform: load)
            .sheet(isPresented: $limitPaywall) { PaywallView() }
        }
    }

    private var dataIgnoringSelf: AppData {
        var d = store.data
        if let e = draft.editing { d.appointments.removeAll { $0.id == e.id } }
        return d
    }

    private var canSave: Bool { !clientName.trimmingCharacters(in: .whitespaces).isEmpty && !picked.isEmpty && chosenStart != nil }

    private func toggle(_ id: UUID) { if let i = picked.firstIndex(of: id) { picked.remove(at: i) } else { picked.append(id) } }

    private func load() {
        guard !loaded else { return }
        loaded = true
        day = draft.day
        start = draft.start
        if let s = draft.start { customTime = s }
        if let e = draft.editing {
            clientName = e.clientName; clientID = e.clientID; picked = e.serviceIDs; start = e.start; day = e.start; note = e.note
            customTime = e.start
        }
    }

    private func save() {
        guard let s = chosenStart else { return }
        var cid = clientID
        if cid == nil {
            if let existing = store.client(named: clientName) { cid = existing.id } else {
                guard Gate.canAddClient(store.data, pro: purchases.hasPro) else { limitPaywall = true; return }
                cid = store.save(Client(name: clientName.trimmingCharacters(in: .whitespaces), phone: phone)).id
            }
        }
        var a = draft.editing ?? Appointment(clientName: clientName, start: s, minutes: minutes, price: price)
        a.clientID = cid; a.clientName = clientName.trimmingCharacters(in: .whitespaces)
        a.serviceIDs = services.map(\.id); a.serviceNames = services.map(\.name)
        a.start = s; a.minutes = minutes; a.price = price; a.note = note
        a.squeezedIn = !conflicts.isEmpty
        store.save(a)
        dismiss()
    }
}

struct ContactPicker: UIViewControllerRepresentable {
    var onPick: (String, String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }
    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let c = CNContactPickerViewController()
        c.delegate = context.coordinator
        c.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        return c
    }
    func updateUIViewController(_ controller: CNContactPickerViewController, context: Context) {}
    final class Coordinator: NSObject, CNContactPickerDelegate {
        var onPick: (String, String) -> Void
        init(onPick: @escaping (String, String) -> Void) { self.onPick = onPick }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            let name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
            onPick(name, contact.phoneNumbers.first?.value.stringValue ?? "")
        }
    }
}

struct AppointmentSheet: View {
    var appointmentID: UUID
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var editing: BookingDraft?
    @State private var dummyPaywall = false

    private var a: Appointment? { store.data.appointments.first { $0.id == appointmentID } }

    var body: some View {
        NavigationStack {
            if let a {
                let client = a.clientID.flatMap { id in store.data.clients.first { $0.id == id } }
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(a.clientName).font(.title3.bold())
                            Text(a.title).foregroundStyle(.secondary)
                            Text("\(L.day(a.start)) · \(L.time(a.start))–\(L.time(a.end)) · \(L.money(a.price, symbol: store.data.settings.currencySymbol))")
                            HStack { Chip(text: L.t(a.status.key), color: a.status.color); if a.payment == .fiado { Chip(text: L.t("pay.fiado"), color: .wait) } }
                            if !a.note.isEmpty { Text(a.note).font(.callout) }
                        }
                    }
                    if a.payment != .paid {
                        Section(L.t("pay.title")) {
                            ForEach(["Pix", L.t("pay.cash"), L.t("pay.card")], id: \.self) { m in
                                Button { store.markPaid(a.id, method: m); dismiss() } label: { Label(L.f("pay.paidwith %@", m), systemImage: "checkmark.circle.fill") }
                                    .accessibilityIdentifier("pay.\(m)")
                            }
                            if a.payment != .fiado {
                                Button { store.markFiado(a.id); dismiss() } label: { Label(L.t("pay.fiado.mark"), systemImage: "hourglass") }.tint(.wait)
                                    .accessibilityIdentifier("pay.fiado")
                            }
                        }
                    }
                    Section {
                        if let url = Templates.whatsappURL(phone: client?.phone ?? "", text: Templates.fill(Templates.text(.reminder, settings: store.data.settings), values: Templates.values(for: a, settings: store.data.settings))) {
                            Button { WhatsApp.open(url); store.markReminderSent(a.id) } label: { Label(L.t("whats.remind"), systemImage: "message.fill") }
                                .accessibilityIdentifier("appt.whatsapp")
                        }
                        if a.status == .pending {
                            Button { store.setStatus(a.id, .confirmed) } label: { Label(L.t("status.confirm"), systemImage: "checkmark.circle") }
                                .accessibilityIdentifier("appt.confirm")
                        }
                        Button { editing = BookingDraft(day: a.start, start: a.start, editing: a) } label: { Label(L.t("booking.edit"), systemImage: "pencil") }
                        Button { store.setStatus(a.id, .noShow); dismiss() } label: { Label(L.t("status.noShow"), systemImage: "person.fill.xmark") }
                        Button(role: .destructive) { store.setStatus(a.id, .cancelled); dismiss() } label: { Label(L.t("status.cancel"), systemImage: "xmark.circle") }
                            .accessibilityIdentifier("appt.cancel")
                        if a.status == .cancelled || a.status == .noShow {
                            Button { store.setStatus(a.id, .pending) } label: { Label(L.t("status.restore"), systemImage: "arrow.uturn.backward") }
                        }
                    }
                }
                .navigationTitle(L.t("appt.title"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L.t("common.close")) { dismiss() }.accessibilityIdentifier("appt.close") } }
                .sheet(item: $editing) { BookingSheet(draft: $0, showPaywall: $dummyPaywall) }
            }
        }
        .presentationDetents([.large])
    }
}

struct ConfirmRoundSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            let list = Reminders.tomorrow(store.data, now: Clock.now)
            List {
                if list.isEmpty {
                    StateBanner(symbol: "moon.stars", text: L.t("confirm.empty"), tint: .muted).listRowBackground(Color.clear)
                }
                ForEach(list) { a in
                    let phone = a.clientID.flatMap { id in store.data.clients.first { $0.id == id }?.phone } ?? ""
                    HStack {
                        VStack(alignment: .leading) {
                            Text("\(L.time(a.start)) · \(a.clientName)").font(.headline)
                            Text(a.title).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if a.status == .confirmed {
                            Chip(text: L.t("status.confirmed"), color: .ok)
                        } else {
                            Button(L.t(a.reminderSentAt == nil ? "confirm.send" : "confirm.resend")) {
                                let text = Templates.fill(Templates.text(.confirm, settings: store.data.settings), values: Templates.values(for: a, settings: store.data.settings))
                                WhatsApp.open(Templates.whatsappURL(phone: phone, text: text)); store.markReminderSent(a.id)
                            }
                            .buttonStyle(.borderedProminent).tint(a.reminderSentAt == nil ? .brand : .teal)
                            .accessibilityIdentifier("confirm.send")
                            Button { store.setStatus(a.id, .confirmed) } label: { Image(systemName: "checkmark.circle") }
                                .buttonStyle(.bordered).tint(.ok).accessibilityIdentifier("confirm.mark")
                        }
                    }
                }
            }
            .navigationTitle(L.f("notify.tomorrow %lld", list.count))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L.t("common.done")) { finish(list) }.accessibilityIdentifier("confirm.done") } }
        }
    }

    private func finish(_ list: [Appointment]) {
        if !list.isEmpty && list.allSatisfy({ a in store.data.appointments.first { $0.id == a.id }?.reminderSentAt != nil }) {
            store.data.confirmRoundsDone += 1
            Review.askIfDue(store)
        }
        dismiss()
    }
}
