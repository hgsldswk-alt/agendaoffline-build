import Foundation

enum Scheduling {
    struct Slot: Hashable, Identifiable {
        var start: Date
        var end: Date
        var id: Date { start }
        var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
    }

    static func overlaps(_ aStart: Date, _ aEnd: Date, _ bStart: Date, _ bEnd: Date) -> Bool {
        aStart < bEnd && bStart < aEnd
    }

    static func conflicts(in data: AppData, start: Date, minutes: Int, ignoring id: UUID? = nil) -> [Appointment] {
        let end = start.addingTimeInterval(TimeInterval(minutes * 60))
        return data.appointments
            .filter { $0.id != id && $0.status.blocksTime && overlaps(start, end, $0.start, $0.end) }
            .sorted { $0.start < $1.start }
    }

    static func workDay(for date: Date, settings: Settings, calendar: Calendar = .current) -> WorkDay {
        let index = calendar.component(.weekday, from: date) - 1
        return settings.week.indices.contains(index) ? settings.week[index] : WorkDay()
    }

    static func date(_ day: Date, minute: Int, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: day).addingTimeInterval(TimeInterval(minute * 60))
    }

    static func gaps(on day: Date, data: AppData, minLength: Int = 30, now: Date? = nil, calendar: Calendar = .current) -> [Slot] {
        let wd = workDay(for: day, settings: data.settings, calendar: calendar)
        guard wd.open, wd.endMinute > wd.startMinute else { return [] }
        var busy: [(Date, Date)] = data.appointments
            .filter { $0.status.blocksTime && calendar.isDate($0.start, inSameDayAs: day) }
            .map { ($0.start, $0.end) }
        if let bs = data.settings.breakStart, let be = data.settings.breakEnd, be > bs {
            busy.append((date(day, minute: bs, calendar: calendar), date(day, minute: be, calendar: calendar)))
        }
        busy.sort { $0.0 < $1.0 }
        var cursor = date(day, minute: wd.startMinute, calendar: calendar)
        let close = date(day, minute: wd.endMinute, calendar: calendar)
        if let now, now > cursor { cursor = roundUp(now, step: data.settings.slotStep, calendar: calendar) }
        var result: [Slot] = []
        for (s, e) in busy {
            if s > cursor { append(&result, cursor, min(s, close), minLength) }
            if e > cursor { cursor = e }
            if cursor >= close { break }
        }
        if cursor < close { append(&result, cursor, close, minLength) }
        return result
    }

    static func startTimes(on day: Date, minutes: Int, data: AppData, now: Date? = nil, calendar: Calendar = .current) -> [Date] {
        let step = max(5, data.settings.slotStep)
        return gaps(on: day, data: data, minLength: minutes, now: now, calendar: calendar).flatMap { gap -> [Date] in
            var out: [Date] = []
            var t = gap.start
            while t.addingTimeInterval(TimeInterval(minutes * 60)) <= gap.end {
                out.append(t)
                t = t.addingTimeInterval(TimeInterval(step * 60))
            }
            return out
        }
    }

    static func roundUp(_ date: Date, step: Int, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: date)
        let minutes = Int(ceil(date.timeIntervalSince(start) / 60))
        let s = max(5, step)
        return start.addingTimeInterval(TimeInterval(((minutes + s - 1) / s) * s * 60))
    }

    private static func append(_ list: inout [Slot], _ s: Date, _ e: Date, _ minLength: Int) {
        if e.timeIntervalSince(s) >= TimeInterval(minLength * 60) { list.append(Slot(start: s, end: e)) }
    }

    static func next(in data: AppData, now: Date = Date(), calendar: Calendar = .current) -> Appointment? {
        data.appointments
            .filter { $0.status == .pending || $0.status == .confirmed }
            .filter { $0.end > now && calendar.isDate($0.start, inSameDayAs: now) }
            .min { $0.start < $1.start }
    }

    static func day(_ day: Date, in data: AppData, calendar: Calendar = .current) -> [Appointment] {
        data.appointments.filter { calendar.isDate($0.start, inSameDayAs: day) }.sorted { $0.start < $1.start }
    }
}

enum Money {
    struct Summary: Equatable { var income: Double; var expenses: Double; var owed: Double; var count: Int
        var profit: Double { income - expenses } }

    static func summary(_ data: AppData, from: Date, to: Date) -> Summary {
        let done = data.appointments.filter { $0.start >= from && $0.start < to && $0.status == .done }
        let income = done.filter { $0.payment == .paid }.reduce(0) { $0 + $1.price }
        let owed = done.filter { $0.payment == .fiado }.reduce(0) { $0 + $1.price }
        let spent = data.expenses.filter { $0.date >= from && $0.date < to }.reduce(0) { $0 + $1.amount }
        return Summary(income: income, expenses: spent, owed: owed, count: done.count)
    }

    static func month(_ data: AppData, of date: Date = Date(), calendar: Calendar = .current) -> Summary {
        let iv = calendar.dateInterval(of: .month, for: date)!
        return summary(data, from: iv.start, to: iv.end)
    }

    static func owed(by client: UUID, in data: AppData) -> Double {
        data.appointments.filter { $0.clientID == client && $0.status == .done && $0.payment == .fiado }.reduce(0) { $0 + $1.price }
    }

    static func lastVisit(of client: UUID, in data: AppData, now: Date = Date()) -> Date? {
        data.appointments.filter { $0.clientID == client && $0.status == .done && $0.start <= now }.map(\.start).max()
    }

    static func comeback(_ data: AppData, now: Date = Date()) -> [Client] {
        data.clients.filter { c in
            guard let last = lastVisit(of: c.id, in: data, now: now) else { return false }
            return now.timeIntervalSince(last) >= 90 * 86400
        }
    }

    static func birthdaysToday(_ data: AppData, now: Date = Date(), calendar: Calendar = .current) -> [Client] {
        let t = calendar.dateComponents([.month, .day], from: now)
        return data.clients.filter { c in
            guard let b = c.birthday else { return false }
            let d = calendar.dateComponents([.month, .day], from: b)
            return d.month == t.month && d.day == t.day
        }
    }

    static func completedCount(_ data: AppData) -> Int { data.appointments.filter { $0.status == .done }.count }
}
