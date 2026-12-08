import Foundation
import UserNotifications
import ActivityKit
import StoreKit
import UIKit

enum Reminders {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func tomorrow(_ data: AppData, now: Date = Date(), calendar: Calendar = .current) -> [Appointment] {
        guard let t = calendar.date(byAdding: .day, value: 1, to: now) else { return [] }
        return Scheduling.day(t, in: data, calendar: calendar).filter { $0.status == .pending || $0.status == .confirmed }
    }

    static let nights = 14

    struct Night: Equatable { var fire: DateComponents; var clients: [Appointment] }

    static func plan(_ data: AppData, now: Date = Date(), calendar: Calendar = .current) -> [Night] {
        guard data.settings.nightlyConfirm else { return [] }
        return (0..<nights).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else { return nil }
            var when = calendar.dateComponents([.year, .month, .day], from: day)
            when.hour = data.settings.nightlyHour
            when.minute = 0
            guard let fire = calendar.date(from: when), fire > now else { return nil }
            let clients = tomorrow(data, now: day, calendar: calendar)
            return clients.isEmpty ? nil : Night(fire: when, clients: clients)
        }
    }

    static func reschedule(_ data: AppData) {
        guard !Launch.uiTesting else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (0..<nights).map { "nightly-\($0)" })
        for (i, night) in plan(data).enumerated() { add(night, id: "nightly-\(i)", to: center) }
    }

    private static func add(_ night: Night, id: String, to center: UNUserNotificationCenter) {
        let list = night.clients
        let content = UNMutableNotificationContent()
        content.title = L.f("notify.tomorrow %lld", list.count)
        content.body = list.prefix(4).map { "\(L.time($0.start)) \($0.clientName)" }.joined(separator: " · ")
        content.sound = .default
        content.userInfo = ["open": "confirm"]
        center.add(UNNotificationRequest(identifier: id, content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: night.fire, repeats: false)))
    }
}

final class NotificationRouter: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published var openConfirm = false

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let confirm = response.notification.request.content.userInfo["open"] as? String == "confirm"
        DispatchQueue.main.async {
            if confirm { self.openConfirm = true }
            completionHandler()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

enum LiveCard {
    static func sync(_ data: AppData, pro: Bool, now: Date = Date()) {
        guard !Launch.uiTesting, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let next = data.settings.liveActivity && pro ? Scheduling.next(in: data, now: now) : nil
        let remaining = Scheduling.day(now, in: data).filter { ($0.status == .pending || $0.status == .confirmed) && $0.end > now }.count
        Task {
            let running = Activity<NextClientAttributes>.activities
            guard let a = next else {
                for act in running { await act.end(nil, dismissalPolicy: .immediate) }
                return
            }
            let state = NextClientAttributes.ContentState(clientName: a.clientName, service: a.title, start: a.start, end: a.end, remainingToday: remaining)
            let content = ActivityContent(state: state, staleDate: a.end)
            if let act = running.first {
                await act.update(content)
                for extra in running.dropFirst() { await extra.end(nil, dismissalPolicy: .immediate) }
            } else {
                _ = try? Activity.request(attributes: NextClientAttributes(businessName: data.settings.businessName), content: content)
            }
        }
    }
}

enum Milestones {
    static let steps = [100, 500, 1000]
    static func pending(_ data: AppData) -> Int? {
        let done = Money.completedCount(data)
        return steps.last { done >= $0 && !data.milestonesShown.contains($0) }
    }
}

enum Review {
    @MainActor static func askIfDue(_ store: Store) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard !Launch.uiTesting, store.data.confirmRoundsDone >= 3, store.data.reviewAskedVersion != version,
              let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else { return }
        store.data.reviewAskedVersion = version
        AppStore.requestReview(in: scene)
    }
}
