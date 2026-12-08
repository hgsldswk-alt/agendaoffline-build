import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

@MainActor
final class Store: ObservableObject {
    @Published var data: AppData { didSet { scheduleSave() } }

    private let url: URL
    private let queue = DispatchQueue(label: "agenda.save", qos: .utility)

    nonisolated static var groupID: String { Bundle.main.object(forInfoDictionaryKey: "AgendaAppGroup") as? String ?? "group.com.hgsldswk.agendaoffline" }

    nonisolated static var defaultURL: URL {
        let group = Bundle.main.object(forInfoDictionaryKey: "AgendaAppGroup") as? String ?? "group.com.hgsldswk.agendaoffline"
        if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            return dir.appendingPathComponent("agenda.json")
        }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("agenda.json")
    }

    nonisolated static func load(from url: URL = Store.defaultURL) -> AppData {
        guard let raw = try? Data(contentsOf: url), let d = try? JSONDecoder().decode(AppData.self, from: raw) else { return AppData() }
        return d
    }

    init(url: URL? = nil, initial: AppData? = nil) {
        self.url = url ?? Store.defaultURL
        if let initial {
            data = initial
        } else if Launch.reset {
            data = Launch.seed ? Seed.make() : AppData()
        } else {
            data = Store.load(from: self.url)
        }
    }

    private func scheduleSave() {
        let snapshot = data, target = url
        queue.async {
            try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let raw = try? JSONEncoder().encode(snapshot) { try? raw.write(to: target, options: .atomic) }
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
    }

    func flush() { queue.sync {} }


    func choose(industry: Industry, usePresets: Bool) {
        data.settings.industry = industry
        if usePresets && data.services.isEmpty { data.services = Presets.services(for: industry) }
    }


    func save(_ s: Service) {
        if let i = data.services.firstIndex(where: { $0.id == s.id }) { data.services[i] = s } else { data.services.append(s) }
    }
    func deleteService(_ id: UUID) { data.services.removeAll { $0.id == id } }

    @discardableResult
    func importTable(_ text: String) -> Int {
        guard let list = Codes.decodeTable(text) else { return 0 }
        var added = 0
        for s in list where !data.services.contains(where: { $0.name.caseInsensitiveCompare(s.name) == .orderedSame }) {
            var copy = s; copy.color = data.services.count % 6
            data.services.append(copy); added += 1
        }
        return added
    }


    @discardableResult
    func save(_ c: Client) -> Client {
        if let i = data.clients.firstIndex(where: { $0.id == c.id }) {
            data.clients[i] = c
            for j in data.appointments.indices where data.appointments[j].clientID == c.id { data.appointments[j].clientName = c.name }
        } else { data.clients.append(c) }
        return c
    }

    func client(named name: String) -> Client? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return data.clients.first { $0.name.caseInsensitiveCompare(clean) == .orderedSame }
    }

    func deleteClient(_ id: UUID) {
        data.clients.removeAll { $0.id == id }
        for j in data.appointments.indices where data.appointments[j].clientID == id { data.appointments[j].clientID = nil }
    }


    func save(_ a: Appointment) {
        if let i = data.appointments.firstIndex(where: { $0.id == a.id }) { data.appointments[i] = a } else { data.appointments.append(a) }
    }

    func setStatus(_ id: UUID, _ status: AppointmentStatus) {
        guard let i = data.appointments.firstIndex(where: { $0.id == id }) else { return }
        data.appointments[i].status = status
        if status != .done { data.appointments[i].payment = .open }
    }

    func markPaid(_ id: UUID, method: String) {
        guard let i = data.appointments.firstIndex(where: { $0.id == id }) else { return }
        data.appointments[i].status = .done
        data.appointments[i].payment = .paid
        data.appointments[i].paidMethod = method
    }

    func markFiado(_ id: UUID) {
        guard let i = data.appointments.firstIndex(where: { $0.id == id }) else { return }
        data.appointments[i].status = .done
        data.appointments[i].payment = .fiado
    }

    func settle(client: UUID, method: String) {
        for i in data.appointments.indices where data.appointments[i].clientID == client && data.appointments[i].payment == .fiado {
            data.appointments[i].payment = .paid
            data.appointments[i].paidMethod = method
        }
    }

    func markReminderSent(_ id: UUID, at date: Date = Date()) {
        guard let i = data.appointments.firstIndex(where: { $0.id == id }) else { return }
        data.appointments[i].reminderSentAt = date
    }

    func deleteAppointment(_ id: UUID) { data.appointments.removeAll { $0.id == id } }

    func accept(_ r: Codes.Request) -> Appointment {
        let c = client(named: r.n) ?? save(Client(name: r.n.trimmingCharacters(in: .whitespacesAndNewlines)))
        let ids = r.sv.compactMap { name in data.services.first { $0.name == name }?.id }
        let a = Appointment(clientID: c.id, clientName: c.name, serviceIDs: ids, serviceNames: r.sv, start: r.startDate, minutes: r.m, price: r.p)
        save(a)
        return a
    }


    func save(_ e: Expense) {
        if let i = data.expenses.firstIndex(where: { $0.id == e.id }) { data.expenses[i] = e } else { data.expenses.append(e) }
    }
    func deleteExpense(_ id: UUID) { data.expenses.removeAll { $0.id == id } }


    func backupData() -> Data {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; e.dateEncodingStrategy = .iso8601
        return (try? e.encode(data)) ?? Data()
    }

    func restore(from raw: Data) -> Bool {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        guard let decoded = (try? d.decode(AppData.self, from: raw)) ?? (try? JSONDecoder().decode(AppData.self, from: raw)) else { return false }
        data = decoded
        return true
    }

    func clientsCSV() -> String {
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let df = ISO8601DateFormatter(); df.formatOptions = [.withFullDate]
        var rows = ["name,phone,birthday,notes,owed"]
        for c in data.clients.sorted(by: { $0.name < $1.name }) {
            rows.append([q(c.name), q(c.phone), c.birthday.map { df.string(from: $0) } ?? "", q(c.notes),
                         String(format: "%.2f", Money.owed(by: c.id, in: data))].joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }

    @discardableResult
    func importClientsCSV(_ text: String, pro: Bool) -> Int {
        let df = ISO8601DateFormatter(); df.formatOptions = [.withFullDate]
        var added = 0
        for line in text.split(whereSeparator: \.isNewline).dropFirst(text.lowercased().hasPrefix("name") || text.lowercased().hasPrefix("nome") ? 1 : 0) {
            let cols = CSV.split(String(line))
            guard let name = cols.first?.trimmingCharacters(in: .whitespaces), !name.isEmpty, client(named: name) == nil else { continue }
            guard Gate.canAddClient(data, pro: pro) else { break }
            var c = Client(name: name)
            if cols.count > 1 { c.phone = cols[1] }
            if cols.count > 2 { c.birthday = df.date(from: cols[2]) }
            data.clients.append(c); added += 1
        }
        return added
    }
}

enum CSV {
    static func split(_ line: String) -> [String] {
        var out: [String] = [], cur = "", quoted = false
        var it = Array(line), i = 0
        while i < it.count {
            let ch = it[i]
            if ch == "\"" {
                if quoted, i + 1 < it.count, it[i + 1] == "\"" { cur.append("\""); i += 1 } else { quoted.toggle() }
            } else if (ch == "," || ch == ";") && !quoted { out.append(cur); cur = "" } else { cur.append(ch) }
            i += 1
        }
        out.append(cur)
        it.removeAll()
        return out
    }
}

enum Seed {
    static func make(now: Date = Date(), calendar: Calendar = .current) -> AppData {
        var d = AppData()
        d.settings.industry = .nails
        d.settings.businessName = "Bia Nails"
        d.settings.pixKey = "bia.nails@email.com"
        d.services = Presets.services(for: .nails)
        let names = ["Ana Souza", "Júlia Lima", "Carla Mendes", "Fernanda Rocha", "Patrícia Alves", "Renata Costa", "Luana Dias", "Mariana Prado"]
        d.clients = names.enumerated().map { i, n in
            var c = Client(name: n, phone: "11 9\(8100 + i * 37) \(4200 + i * 11)")
            c.createdAt = now.addingTimeInterval(Double(-200 + i * 10) * 86400)
            if i == 2 { c.birthday = now.addingTimeInterval(-29 * 365 * 86400) }
            if i == 1 { c.notes = "Alérgica a acetona" }
            return c
        }
        let today = calendar.startOfDay(for: now)
        func at(_ dayOffset: Int, _ h: Int, _ m: Int = 0) -> Date { today.addingTimeInterval(TimeInterval(dayOffset * 86400 + h * 3600 + m * 60)) }
        func book(_ client: Int, _ services: [Int], _ start: Date, _ status: AppointmentStatus, _ pay: PaymentState = .open) -> Appointment {
            let ss = services.map { d.services[$0] }
            var a = Appointment(clientID: d.clients[client].id, clientName: d.clients[client].name, serviceIDs: ss.map(\.id),
                                serviceNames: ss.map(\.name), start: start, minutes: ss.reduce(0) { $0 + $1.minutes }, price: ss.reduce(0) { $0 + $1.price })
            a.status = status; a.payment = pay; a.paidMethod = pay == .paid ? "Pix" : ""
            return a
        }
        var list: [Appointment] = [
            book(0, [2], at(0, 9), .done, .paid),
            book(1, [6], at(0, 10, 45), .done, .fiado),
            book(2, [3], at(0, 14), .confirmed),
            book(3, [0], at(0, 16, 45), .pending),
            book(4, [2], at(1, 9, 30), .confirmed),
            book(5, [4], at(1, 13), .pending),
            book(6, [0, 1], at(1, 15, 30), .pending),
            book(7, [5], at(2, 10), .pending),
        ]
        for i in 1...24 {
            list.append(book(i % 7, [i % 7], at(-i, 9 + (i % 4) * 2), i % 9 == 0 ? .noShow : .done, i % 9 == 0 ? .open : (i % 7 == 3 ? .fiado : .paid)))
        }
        list.append(book(7, [2], at(-120, 10), .done, .paid))
        d.appointments = list
        d.expenses = [Expense(date: at(-3, 12), amount: 86.9, note: "Esmaltes"), Expense(date: at(-10, 12), amount: 45, note: "Algodão e lixas")]
        return d
    }
}
