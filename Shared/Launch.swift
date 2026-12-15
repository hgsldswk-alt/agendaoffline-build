import Foundation

enum Launch {
    static let freePeriod = false

    static var arguments: [String] { ProcessInfo.processInfo.arguments }
    static func has(_ flag: String) -> Bool { arguments.contains(flag) }

    static var uiTesting: Bool {
        #if DEBUG
        return has("-ui-testing")
        #else
        return false
        #endif
    }
    static var seed: Bool { uiTesting && has("-seed") }
    static var reset: Bool { uiTesting && has("-reset") }
    static var proForTests: Bool { uiTesting && has("-pro") }
    static var screenshots: Bool { seed && has("-store-shots") }
}

private final class BundleToken {}

enum L {
    static let bundle = Bundle(for: BundleToken.self)
    static func t(_ key: String) -> String { NSLocalizedString(key, bundle: bundle, comment: "") }
    static func f(_ key: String, _ values: CVarArg...) -> String {
        String(format: t(key), locale: Locale.current, arguments: values)
    }
    static func money(_ value: Double, symbol: String = "") -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.locale = Locale.current
        if !symbol.isEmpty { f.currencySymbol = symbol }
        f.maximumFractionDigits = value.rounded() == value ? 0 : 2
        return f.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }
    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
    static func day(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
}

struct Entitlement: Equatable {
    var purchasedPro = false
    var hasPro: Bool { Launch.freePeriod || Launch.proForTests || purchasedPro }
}

enum Gate {
    static func appointmentsThisMonth(_ data: AppData, now: Date = Date(), calendar: Calendar = .current) -> Int {
        data.appointments.filter { calendar.isDate($0.start, equalTo: now, toGranularity: .month) }.count
    }

    static func canAddAppointment(_ data: AppData, on date: Date, pro: Bool, calendar: Calendar = .current) -> Bool {
        pro || appointmentsThisMonth(data, now: date, calendar: calendar) < AppData.freeMonthlyAppointments
    }

    static func canAddClient(_ data: AppData, pro: Bool) -> Bool {
        pro || data.clients.count < AppData.freeClients
    }

    static func canUseImageStyle(_ index: Int, pro: Bool) -> Bool { pro || index == 0 }
}

enum Clock {
    static var now: Date {
        guard Launch.screenshots || Launch.has("-lock-preview") && Launch.uiTesting else { return Date() }
        return Calendar.current.startOfDay(for: Date()).addingTimeInterval(13 * 3600 + 35 * 60)
    }
}
