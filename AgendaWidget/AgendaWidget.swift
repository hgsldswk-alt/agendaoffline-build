import SwiftUI
import WidgetKit
import ActivityKit

struct AgendaEntry: TimelineEntry {
    let date: Date
    let data: AppData
    let isPro: Bool
}

enum WidgetShared {
    static var isPro: Bool {
        Launch.freePeriod || (UserDefaults(suiteName: Bundle.main.object(forInfoDictionaryKey: "AgendaAppGroup") as? String ?? "")?.bool(forKey: "pro") ?? false)
    }
}

struct AgendaProvider: TimelineProvider {
    func placeholder(in context: Context) -> AgendaEntry { AgendaEntry(date: Date(), data: Seed.make(), isPro: true) }

    func getSnapshot(in context: Context, completion: @escaping (AgendaEntry) -> Void) {
        let d = Store.load()
        completion(AgendaEntry(date: Date(), data: d.appointments.isEmpty && context.isPreview ? Seed.make() : d, isPro: context.isPreview || WidgetShared.isPro))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AgendaEntry>) -> Void) {
        let data = Store.load(), pro = WidgetShared.isPro, now = Date()
        var times = [now]
        times += Scheduling.day(now, in: data).map(\.end).filter { $0 > now }
        if let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) { times.append(midnight) }
        completion(Timeline(entries: times.map { AgendaEntry(date: $0, data: data, isPro: pro) }, policy: .atEnd))
    }
}

struct AgendaWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AgendaEntry

    private var next: Appointment? { Scheduling.next(in: entry.data, now: entry.date) }
    private var left: Int {
        Scheduling.day(entry.date, in: entry.data).filter { ($0.status == .pending || $0.status == .confirmed) && $0.end > entry.date }.count
    }

    var body: some View {
        Group {
            if !entry.isPro {
                VStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                    Text(L.t("widget.locked")).font(.caption).multilineTextAlignment(.center)
                }
            } else {
                switch family {
                case .accessoryRectangular: rectangular
                case .accessoryCircular: circular
                case .accessoryInline: Text(next.map { "\(L.time($0.start)) \($0.clientName)" } ?? L.t("widget.free"))
                case .systemMedium: medium
                default: small
                }
            }
        }
        .containerBackground(for: .widget) { Color(red: 1, green: 0.97, blue: 0.95) }
        .widgetURL(URL(string: "agendaoffline://today"))
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.f("widget.left %lld", left)).font(.caption.bold()).foregroundStyle(Color(red: 0.91, green: 0.29, blue: 0.5))
            if let n = next {
                Text(L.time(n.start)).font(.title2.bold().monospacedDigit())
                Text(n.clientName).font(.headline).lineLimit(1)
                Text(n.title).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            } else {
                Spacer()
                Text(L.t("widget.free")).font(.headline)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var medium: some View {
        let list = Scheduling.day(entry.date, in: entry.data).filter { ($0.status == .pending || $0.status == .confirmed) && $0.end > entry.date }
        return HStack(alignment: .top) {
            small.frame(maxWidth: 120)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(list.dropFirst().prefix(4)) { a in
                    HStack { Text(L.time(a.start)).monospacedDigit().foregroundStyle(.secondary); Text(a.clientName).lineLimit(1) }.font(.caption)
                }
                if list.count <= 1 { Text(L.t("widget.free")).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading) {
            if let n = next {
                Text("\(L.time(n.start)) · \(n.clientName)").font(.headline).lineLimit(1)
                Text(n.title).font(.caption).lineLimit(1)
                Text(L.f("widget.left %lld", left)).font(.caption)
            } else { Text(L.t("widget.free")).font(.headline) }
        }
    }

    private var circular: some View {
        VStack(spacing: 0) { Text("\(left)").font(.title2.bold()); Image(systemName: "person.fill").font(.caption2) }
    }
}

struct AgendaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AgendaToday", provider: AgendaProvider()) { AgendaWidgetView(entry: $0) }
            .configurationDisplayName(L.t("widget.name"))
            .description(L.t("widget.desc"))
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct NextClientLiveActivity: Widget {
    private let rose = Color(red: 0.91, green: 0.29, blue: 0.5)
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NextClientAttributes.self) { context in
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(context.state.start > Date() ? L.t("next.title") : L.t("next.now")).font(.caption.bold()).foregroundStyle(rose)
                    Text(context.state.clientName).font(.title3.bold())
                    Text("\(L.time(context.state.start)) · \(context.state.service)").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    if context.state.start > Date() {
                        Text(timerInterval: Date()...context.state.start, countsDown: true).font(.title2.bold().monospacedDigit()).multilineTextAlignment(.trailing).frame(width: 90)
                    } else {
                        Text(timerInterval: context.state.start...context.state.end, countsDown: true).font(.title3.monospacedDigit()).multilineTextAlignment(.trailing).frame(width: 90)
                    }
                    Text(L.f("widget.left %lld", context.state.remainingToday)).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding()
            .activityBackgroundTint(Color(red: 1, green: 0.97, blue: 0.95))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Text(L.time(context.state.start)).font(.title3.bold()).foregroundStyle(rose) }
                DynamicIslandExpandedRegion(.trailing) { Text(L.f("widget.left %lld", context.state.remainingToday)).font(.caption) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading) { Text(context.state.clientName).font(.headline); Text(context.state.service).font(.caption) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: "person.fill").foregroundStyle(rose)
            } compactTrailing: {
                Text(L.time(context.state.start)).font(.caption.monospacedDigit())
            } minimal: {
                Image(systemName: "calendar").foregroundStyle(rose)
            }
        }
    }
}

@main
struct AgendaWidgetBundle: WidgetBundle {
    var body: some Widget {
        AgendaWidget()
        NextClientLiveActivity()
    }
}
