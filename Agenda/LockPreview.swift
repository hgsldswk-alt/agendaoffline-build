import SwiftUI

struct LockPreview: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let now = Clock.now
        let next = Scheduling.next(in: store.data, now: now)
        let tomorrow = Reminders.tomorrow(store.data, now: now)
        ZStack {
            LinearGradient(colors: [Color(hex: 0x3B2440), Color(hex: 0xE84A7F), Color(hex: 0xF7C6D8)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 14) {
                Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.9)).padding(.top, 40)
                Text(now.formatted(date: .omitted, time: .shortened)).font(.system(size: 86, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Spacer()
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Image(systemName: "bell.fill"); Text("Agenda").bold(); Spacer(); Text("20:00").font(.caption) }.font(.caption)
                    Text(L.f("notify.tomorrow %lld", tomorrow.count)).font(.headline)
                    Text(tomorrow.prefix(3).map { "\(L.time($0.start)) \($0.clientName)" }.joined(separator: " · ")).font(.subheadline).lineLimit(1)
                }
                .padding(14).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
                if let n = next {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L.t("next.title")).font(.caption.bold()).foregroundStyle(Color.brand)
                            Text(n.clientName).font(.title3.bold())
                            Text("\(L.time(n.start)) · \(n.title)").font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text("25:00").font(.title2.bold().monospacedDigit())
                            Text(L.f("widget.left %lld", 2)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(16).background(Color.cream, in: RoundedRectangle(cornerRadius: 22))
                    .foregroundStyle(Color.ink)
                }
            }
            .padding(.horizontal, 14).padding(.bottom, 30)
        }
        .accessibilityIdentifier("lock.preview")
    }
}
