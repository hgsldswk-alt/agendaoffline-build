import Foundation

enum Codes {
    static let site = "https://hgsldswk-alt.github.io/agendaoffline-support/"

    static func pack<T: Encodable>(_ value: T) -> String {
        let raw = (try? JSONEncoder().encode(value)) ?? Data()
        return raw.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func unpack<T: Decodable>(_ text: String, as: T.Type) -> T? {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        guard let raw = Data(base64Encoded: s) else { return nil }
        return try? JSONDecoder().decode(T.self, from: raw)
    }

    static func token(after mark: String, in text: String) -> String? {
        guard let r = text.range(of: mark) else { return nil }
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        let tail = text[r.upperBound...].prefix { allowed.contains($0) }
        return tail.isEmpty ? nil : String(tail)
    }

    struct TableItem: Codable, Equatable { var n: String; var p: Double; var m: Int }
    static let tableMark = "AGT1:"
    static let tableHeaders = ["Agenda Offline · Tabela", "Agenda Offline · Price list", "Agenda Offline · Tabla"]

    static func tableCode(_ services: [Service], header: String) -> String {
        let items = services.map { TableItem(n: $0.name, p: $0.price, m: $0.minutes) }
        return "\(header)\n" + services.map { "• \($0.name) — \(L.money($0.price)) · \($0.minutes) min" }.joined(separator: "\n")
            + "\n\n\(tableMark)\(pack(items))"
    }

    static func decodeTable(_ text: String) -> [Service]? {
        guard let t = token(after: tableMark, in: text), let items = unpack(t, as: [TableItem].self), !items.isEmpty else { return nil }
        return items.prefix(60).map { Service(name: String($0.n.prefix(60)), price: max(0, $0.p), minutes: min(max(5, $0.m), 600)) }
    }

    struct LinkPayload: Codable, Equatable {
        var b: String
        var s: [TableItem]
        var t: [Int]
        var l: String
        var w: String = ""       // owner's WhatsApp, digits with country code ("" = client picks the chat)
    }
    struct Request: Codable, Equatable {
        var n: String
        var s: [Int]
        var t: Int
        var sv: [String]
        var m: Int
        var p: Double
        var startDate: Date { Date(timeIntervalSince1970: TimeInterval(t * 60)) }
    }
    static let requestMark = "AGD1:"

    static let maxLinkTimes = 240

    static func bookingLink(data: AppData, days: Int = 7, now: Date = Date(), calendar: Calendar = .current) -> String {
        let shortest = data.services.map(\.minutes).min() ?? 30
        var times: [Int] = []
        for i in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: i, to: calendar.startOfDay(for: now)) else { continue }
            let dayTimes = Scheduling.startTimes(on: day, minutes: shortest, data: data, now: now, calendar: calendar)
                .map { Int($0.timeIntervalSince1970 / 60) }
            if times.count + dayTimes.count > maxLinkTimes { break }
            times += dayTimes
        }
        let lang = Locale.current.language.languageCode?.identifier ?? "en"
        let payload = LinkPayload(b: data.settings.businessName, s: data.services.map { TableItem(n: $0.name, p: $0.price, m: $0.minutes) },
                                  t: times, l: lang, w: Phone.normalized(data.settings.whatsapp ?? "") ?? "")
        return site + "b.html#" + pack(payload)
    }

    static func decodeRequest(_ text: String) -> Request? {
        guard let t = token(after: requestMark, in: text), let r = unpack(t, as: Request.self) else { return nil }
        guard r.m > 0, r.m <= 600, !r.n.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return r
    }

    static func requestText(_ r: Request) -> String { "\(requestMark)\(pack(r))" }
}

enum Templates {
    static let tokens: [(keys: [String], field: Field)] = [
        (["{nome}", "{name}", "{nombre}"], .name),
        (["{dia}", "{day}", "{día}"], .day),
        (["{hora}", "{time}"], .time),
        (["{serviço}", "{servico}", "{service}", "{servicio}"], .service),
        (["{valor}", "{price}", "{precio}"], .price),
        (["{horarios}", "{horários}", "{slots}"], .slots),
        (["{pix}"], .pix),
    ]
    enum Field { case name, day, time, service, price, slots, pix }

    static func text(_ kind: TemplateKind, settings: Settings) -> String {
        if let custom = settings.templates[kind], !custom.isEmpty { return custom }
        return L.t("template.\(kind.rawValue).default")
    }

    static func fill(_ template: String, values: [Field: String]) -> String {
        var out = template
        for (keys, field) in tokens {
            for k in keys { out = out.replacingOccurrences(of: k, with: values[field] ?? "") }
        }
        return out
    }

    static func values(for a: Appointment, settings: Settings) -> [Field: String] {
        [.name: a.clientName.split(separator: " ").first.map(String.init) ?? a.clientName,
         .day: L.day(a.start), .time: L.time(a.start), .service: a.title,
         .price: L.money(a.price, symbol: settings.currencySymbol), .pix: settings.pixKey]
    }

    static func whatsappURL(phone: String, text: String, region: String? = Phone.deviceRegion) -> URL? {
        let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))) ?? ""
        let digits = Phone.normalized(phone, region: region) ?? ""
        return URL(string: "https://wa.me/\(digits)?text=\(encoded)")
    }

    static func slotsText(_ data: AppData, days: Int = 3, now: Date = Date(), calendar: Calendar = .current) -> String {
        var lines: [String] = []
        for i in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: i, to: calendar.startOfDay(for: now)) else { continue }
            let gaps = Scheduling.gaps(on: day, data: data, minLength: 30, now: now, calendar: calendar)
            guard !gaps.isEmpty else { continue }
            lines.append("\(L.day(day)): " + gaps.map { "\(L.time($0.start))–\(L.time($0.end))" }.joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }
}

enum Presets {
    static func services(for industry: Industry) -> [Service] {
        let rows: [(String, Double, Int)]
        switch industry {
        case .nails: rows = [("preset.mao", 35, 45), ("preset.pe", 40, 50), ("preset.pemao", 70, 90), ("preset.gel", 150, 150), ("preset.manutencao", 100, 90), ("preset.banhogel", 120, 120), ("preset.esmaltgel", 60, 60)]
        case .lashes: rows = [("preset.fiofio", 150, 120), ("preset.volume", 200, 150), ("preset.manutlash", 90, 75), ("preset.lifting", 120, 60)]
        case .brows: rows = [("preset.design", 40, 30), ("preset.henna", 55, 45), ("preset.brow", 120, 60)]
        case .hair: rows = [("preset.corte", 60, 45), ("preset.escova", 50, 45), ("preset.coloracao", 150, 120), ("preset.hidratacao", 70, 60)]
        case .aesthetics: rows = [("preset.limpeza", 120, 75), ("preset.massagem", 100, 60), ("preset.drenagem", 110, 60)]
        case .other: rows = [("preset.atendimento", 80, 60)]
        }
        return rows.enumerated().map { i, r in Service(name: L.t(r.0), price: r.1, minutes: r.2, color: i % 6) }
    }
}

enum Phone {
    static let countryCodes = ["BR": "55", "MX": "52", "ES": "34", "PT": "351", "CO": "57", "CL": "56", "PE": "51",
                               "US": "1", "CA": "1", "GB": "44"]
    static var deviceRegion: String? { Locale.current.region?.identifier }
    static var knowsRegion: Bool { deviceRegion.map { countryCodes[$0] != nil } ?? false }

    static func normalized(_ phone: String, region: String? = deviceRegion) -> String? {
        var digits = phone.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }
        let trimmed = phone.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("+") || trimmed.hasPrefix("00") {
            if trimmed.hasPrefix("00") { digits.removeFirst(2) }
            return digits
        }
        guard let region, let code = countryCodes[region] else { return digits }
        if digits.hasPrefix(code) && digits.count > localMax(region) { return digits }
        while digits.hasPrefix("0") { digits.removeFirst() }
        return code + digits
    }

    private static func localMax(_ region: String) -> Int {
        switch region {
        case "BR": 11
        case "MX", "AR", "CO", "US", "CA", "GB": 10
        default: 9
        }
    }
}
