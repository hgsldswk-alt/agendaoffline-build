import Foundation

enum Industry: String, Codable, CaseIterable, Identifiable {
    case nails, lashes, brows, hair, aesthetics, other
    var id: String { rawValue }
    var key: String { "industry.\(rawValue)" }
    var symbol: String {
        switch self {
        case .nails: "hand.raised.fingers.spread"
        case .lashes: "eye"
        case .brows: "eyebrow"
        case .hair: "scissors"
        case .aesthetics: "sparkles"
        case .other: "briefcase"
        }
    }
}

struct Service: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var price: Double
    var minutes: Int
    var color: Int = 0
}

struct Client: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var phone: String = ""
    var birthday: Date?
    var notes: String = ""
    var photos: [String] = []
    var createdAt = Date()
}

enum AppointmentStatus: String, Codable, CaseIterable {
    case pending, confirmed, done, noShow, cancelled
    var blocksTime: Bool { self == .pending || self == .confirmed || self == .done }
}

enum PaymentState: String, Codable { case open, paid, fiado }

struct Appointment: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var clientID: UUID?
    var clientName: String
    var serviceIDs: [UUID] = []
    var serviceNames: [String] = []
    var start: Date
    var minutes: Int
    var price: Double
    var status: AppointmentStatus = .pending
    var payment: PaymentState = .open
    var paidMethod: String = ""
    var reminderSentAt: Date?
    var note: String = ""
    var squeezedIn = false
    var end: Date { start.addingTimeInterval(TimeInterval(minutes * 60)) }
    var title: String { serviceNames.joined(separator: " + ") }
}

struct Expense: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var date: Date
    var amount: Double
    var note: String
}

struct WorkDay: Codable, Equatable, Hashable {
    var open = true
    var startMinute = 9 * 60
    var endMinute = 18 * 60
}

enum TemplateKind: String, Codable, CaseIterable, Identifiable {
    case confirm, reminder, birthday, comeback, freeSlots
    var id: String { rawValue }
    var key: String { "template.\(rawValue)" }
}

struct Settings: Codable, Equatable {
    var industry: Industry?
    var businessName = ""
    var week: [WorkDay] = (0..<7).map { WorkDay(open: $0 != 0) }
    var breakStart: Int? = 12 * 60
    var breakEnd: Int? = 13 * 60
    var slotStep = 15
    var templates: [TemplateKind: String] = [:]
    var pixKey = ""
    var whatsapp: String?
    var currencySymbol = ""
    var imageStyle = 0
    var priceStyle = 0
    var showAppName = true
    var showIncomeOnRecap = false
    var nightlyConfirm = true
    var nightlyHour = 20
    var liveActivity = true
    var calendarSync = false
}

struct AppData: Codable, Equatable {
    static let freeMonthlyAppointments = 30
    static let freeClients = 50
    var services: [Service] = []
    var clients: [Client] = []
    var appointments: [Appointment] = []
    var expenses: [Expense] = []
    var settings = Settings()
    var milestonesShown: [Int] = []
    var reviewAskedVersion = ""
    var confirmRoundsDone = 0
}
