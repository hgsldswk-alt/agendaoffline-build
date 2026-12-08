import SwiftUI

enum AgendaMode: String, CaseIterable, Identifiable { case day, week, month; var id: String { rawValue } }

struct AgendaScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var purchases: Purchases
    @EnvironmentObject var router: NotificationRouter
    @Binding var showPaywall: Bool
    @Binding var incoming: Incoming?
    @State private var mode: AgendaMode = .day
    @State private var day = Calendar.current.startOfDay(for: Clock.now)
    @State private var booking: BookingDraft?
    @State private var opened: Appointment?
    @State private var showSlots = Launch.has("-slots")
    @State private var showConfirm = Launch.has("-confirm")
    @State private var pasteMessage: String?

    private var settings: Settings { store.data.settings }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("", selection: $mode) {
                        ForEach(AgendaMode.allCases) { Text(L.t("mode.\($0.rawValue)")).tag($0) }
                    }
                    .pickerStyle(.segmented).accessibilityIdentifier("agenda.mode")
                    if !purchases.hasPro && !Launch.screenshots {
                        Button { showPaywall = true } label: {
                            Text(L.f("quota.free %lld %lld", Gate.appointmentsThisMonth(store.data), AppData.freeMonthlyAppointments))
                                .font(.footnote.weight(.semibold)).foregroundStyle(Color.brand)
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Color.butter, in: Capsule())
                        }
                        .accessibilityIdentifier("agenda.quota")
                    }
                    switch mode {
                    case .day: dayView
                    case .week: WeekList(day: $day, mode: $mode, opened: $opened)
                    case .month: MonthGrid(day: $day, mode: $mode)
                    }
                }
                .padding()
            }
            .background(Color.cream.ignoresSafeArea())
            .navigationTitle(L.t("tab.agenda"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button { showConfirm = true } label: { Label(L.t("confirm.open"), systemImage: "checklist") }
                        Button { pasteRequest() } label: { Label(L.t("request.paste"), systemImage: "doc.on.clipboard") }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityIdentifier("agenda.more")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showSlots = true } label: { Label(L.t("slots.send"), systemImage: "photo.badge.arrow.down") }
                        .accessibilityIdentifier("agenda.slots")
                    Button { newBooking(start: nil) } label: { Image(systemName: "plus.circle.fill").font(.title3) }
                        .accessibilityIdentifier("agenda.add")
                }
            }
            .sheet(item: $booking) { BookingSheet(draft: $0, showPaywall: $showPaywall) }
            .sheet(item: $opened) { AppointmentSheet(appointmentID: $0.id) }
            .sheet(isPresented: $showSlots) { SlotsImageSheet(showPaywall: $showPaywall) }
            .sheet(isPresented: $showConfirm) { ConfirmRoundSheet() }
            .onReceive(router.$openConfirm) { open in
                guard open else { return }
                showConfirm = true
                DispatchQueue.main.async { router.openConfirm = false }
            }
            .alert(pasteMessage ?? "", isPresented: Binding(get: { pasteMessage != nil }, set: { if !$0 { pasteMessage = nil } })) {
                Button(L.t("common.ok")) {}
            }
        }
    }


    @ViewBuilder private var dayView: some View {
        DayStrip(day: $day)
        let list = Scheduling.day(day, in: store.data)
        let active = list.filter { $0.status != .cancelled }
        let isToday = Calendar.current.isDate(day, inSameDayAs: Clock.now)
        if isToday, let next = Scheduling.next(in: store.data, now: Clock.now) {
            NextCard(appointment: next).onTapGesture { opened = next }
        }
        if active.isEmpty {
            StateBanner(symbol: "chair.lounge", text: L.t("empty.day"), tint: .muted,
                        button: L.t("slots.send"), buttonID: "empty.slots", action: { showSlots = true })
                .surface()
        } else if isToday, active.allSatisfy({ !$0.status.blocksTime || $0.status == .done }) {
            let total = active.filter { $0.payment == .paid }.reduce(0) { $0 + $1.price }
            Label(L.f("day.done %@", L.money(total, symbol: settings.currencySymbol)), systemImage: "star.fill")
                .font(.headline).foregroundStyle(Color.ok).frame(maxWidth: .infinity).surface()
                .accessibilityIdentifier("day.done")
        }
        Timeline(day: day, list: list, onOpen: { opened = $0 }, onGap: { newBooking(start: $0) })
    }

    private func newBooking(start: Date?) {
        guard Gate.canAddAppointment(store.data, on: start ?? day, pro: purchases.hasPro) else { showPaywall = true; return }
        booking = BookingDraft(day: start ?? day, start: start)
    }

    private func pasteRequest() {
        let text = UIPasteboard.general.string ?? ""
        if let found = RootView.parse(text) { incoming = found } else { pasteMessage = L.t("request.none") }
    }
}

struct DayStrip: View {
    @Binding var day: Date
    var body: some View {
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: Clock.now))!
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(0..<15, id: \.self) { i in
                    let d = cal.date(byAdding: .day, value: i, to: start)!
                    let sel = cal.isDate(d, inSameDayAs: day)
                    Button { day = d } label: {
                        VStack(spacing: 2) {
                            Text(d.formatted(.dateTime.weekday(.abbreviated))).font(.caption)
                            Text(d.formatted(.dateTime.day())).font(.headline)
                        }
                        .frame(width: 46, height: 56)
                        .background(sel ? Color.brand : .white, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(sel ? .white : (cal.isDate(d, inSameDayAs: Clock.now) ? Color.brand : Color.ink))
                    }
                    .accessibilityIdentifier("strip.\(i)")
                }
            }
        }
    }
}

struct NextCard: View {
    var appointment: Appointment
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            let mins = Int(appointment.start.timeIntervalSince(Launch.screenshots ? Clock.now : ctx.date) / 60)
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.t(mins <= 0 ? "next.now" : "next.title")).font(.caption.weight(.bold)).foregroundStyle(Color.blush)
                    Text(appointment.clientName).font(.title2.bold()).foregroundStyle(.white)
                    Text("\(L.time(appointment.start)) · \(appointment.title)").foregroundStyle(.white.opacity(0.9))
                }
                Spacer()
                if mins > 0 {
                    VStack {
                        Text(mins >= 60 ? "\(mins / 60)h\(String(format: "%02d", mins % 60))" : "\(mins)").font(.title.bold().monospacedDigit())
                        Text(mins >= 60 ? "" : "min").font(.caption)
                    }.foregroundStyle(Color.butter)
                }
            }
            .padding(18)
            .background(LinearGradient(colors: [.brand, Color(hex: 0x7A1F14)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("next.card")
        }
    }
}

struct Timeline: View {
    @EnvironmentObject var store: Store
    var day: Date
    var list: [Appointment]
    var onOpen: (Appointment) -> Void
    var onGap: (Date) -> Void

    private enum Row: Identifiable {
        case booking(Appointment), gap(Scheduling.Slot)
        var id: String { switch self { case .booking(let a): a.id.uuidString; case .gap(let g): "gap\(g.start.timeIntervalSince1970)" } }
        var start: Date { switch self { case .booking(let a): a.start; case .gap(let g): g.start } }
    }

    var body: some View {
        let now = Calendar.current.isDate(day, inSameDayAs: Clock.now) ? Clock.now : nil
        let gaps = Scheduling.gaps(on: day, data: store.data, minLength: 30, now: now)
        let rows = (list.map { Row.booking($0) } + gaps.map { Row.gap($0) }).sorted { $0.start < $1.start }
        VStack(spacing: 10) {
            ForEach(rows) { row in
                switch row {
                case .booking(let a): BookingRow(a: a).onTapGesture { onOpen(a) }
                case .gap(let g):
                    Button { onGap(g.start) } label: {
                        HStack {
                            Text("\(L.time(g.start))–\(L.time(g.end))").font(.callout.monospacedDigit())
                            Text(L.t("gap.free")).font(.callout)
                            Spacer()
                            Image(systemName: "plus")
                        }
                        .foregroundStyle(Color.muted)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 16).strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])).foregroundStyle(Color.muted.opacity(0.6)))
                    }
                    .accessibilityIdentifier("gap.row")
                }
            }
        }
    }
}

struct BookingRow: View {
    @EnvironmentObject var store: Store
    var a: Appointment
    var body: some View {
        let crossed = a.status == .noShow || a.status == .cancelled
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(L.time(a.start)).font(.callout.bold().monospacedDigit())
                Text(L.time(a.end)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }.frame(width: 58, alignment: .trailing)
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4)
            VStack(alignment: .leading, spacing: 4) {
                Text(a.clientName).font(.headline).strikethrough(crossed)
                Text(a.title).font(.subheadline).foregroundStyle(.secondary).strikethrough(crossed)
                HStack(spacing: 6) {
                    Chip(text: L.t(a.status.key), color: a.status.color)
                    if a.payment == .paid { Chip(text: L.t("pay.paid"), color: .ok) }
                    if a.payment == .fiado { Chip(text: L.t("pay.fiado"), color: .wait) }
                    if a.squeezedIn { Chip(text: L.t("booking.squeeze"), color: .danger) }
                    if a.reminderSentAt != nil && a.status == .pending { Chip(text: L.t("confirm.sent"), color: .teal) }
                }
            }
            Spacer()
            Text(L.money(a.price, symbol: store.data.settings.currencySymbol)).font(.callout.weight(.semibold))
        }
        .opacity(crossed ? 0.55 : 1)
        .surface()
        .accessibilityIdentifier("booking.row")
    }
    private var color: Color {
        let first = a.serviceIDs.first.flatMap { id in store.data.services.first { $0.id == id } }
        return Color.service(first?.color ?? 0)
    }
}

struct WeekList: View {
    @EnvironmentObject var store: Store
    @Binding var day: Date
    @Binding var mode: AgendaMode
    @Binding var opened: Appointment?
    var body: some View {
        let cal = Calendar.current
        let start = cal.dateInterval(of: .weekOfYear, for: day)?.start ?? day
        VStack(spacing: 12) {
            ForEach(0..<7, id: \.self) { i in
                let d = cal.date(byAdding: .day, value: i, to: start)!
                let list = Scheduling.day(d, in: store.data).filter { $0.status != .cancelled }
                VStack(alignment: .leading, spacing: 8) {
                    Button { day = d; mode = .day } label: {
                        HStack {
                            Text(L.day(d)).font(.headline).foregroundStyle(cal.isDate(d, inSameDayAs: Clock.now) ? Color.brand : Color.ink)
                            Spacer()
                            Text(L.f("week.count %lld", list.count)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    ForEach(list) { a in
                        HStack { Text(L.time(a.start)).monospacedDigit().foregroundStyle(.secondary); Text(a.clientName); Spacer(); Circle().fill(a.status.color).frame(width: 8) }
                            .font(.subheadline).contentShape(Rectangle()).onTapGesture { opened = a }
                    }
                }.surface()
            }
        }
    }
}

struct MonthGrid: View {
    @EnvironmentObject var store: Store
    @Binding var day: Date
    @Binding var mode: AgendaMode
    var body: some View {
        let cal = Calendar.current
        let month = cal.dateInterval(of: .month, for: day)!
        let lead = (cal.component(.weekday, from: month.start) - cal.firstWeekday + 7) % 7
        let count = cal.range(of: .day, in: .month, for: day)!.count
        VStack(spacing: 10) {
            HStack {
                Button { day = cal.date(byAdding: .month, value: -1, to: day)! } label: { Image(systemName: "chevron.left") }
                Spacer()
                Text(day.formatted(.dateTime.month(.wide).year())).font(.headline)
                Spacer()
                Button { day = cal.date(byAdding: .month, value: 1, to: day)! } label: { Image(systemName: "chevron.right") }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(0..<(lead + count), id: \.self) { i in
                    if i < lead { Color.clear.frame(height: 48) } else {
                        let d = cal.date(byAdding: .day, value: i - lead, to: month.start)!
                        let n = Scheduling.day(d, in: store.data).filter { $0.status.blocksTime }.count
                        Button { day = d; mode = .day } label: {
                            VStack(spacing: 3) {
                                Text("\(i - lead + 1)").font(.callout.weight(cal.isDate(d, inSameDayAs: Clock.now) ? .bold : .regular))
                                Text(n > 0 ? "\(n)" : " ").font(.caption.bold()).foregroundStyle(.white)
                                    .frame(minWidth: 18).background(n > 0 ? Color.brand : .clear, in: Capsule())
                            }
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(.white, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .foregroundStyle(cal.isDate(d, inSameDayAs: Clock.now) ? Color.brand : Color.ink)
                    }
                }
            }
        }.surface()
    }
}
