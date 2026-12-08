import SwiftUI
import PhotosUI
import CoreImage.CIFilterBuiltins

struct ImageStyle: Identifiable {
    var id: Int
    var key: String
    var bg: [Color]
    var fg: Color
    var accent: Color
    var symbol: String
    static let slots: [ImageStyle] = [
        .init(id: 0, key: "style.clean", bg: [.white, .cream], fg: .ink, accent: .brand, symbol: "sparkle"),
        .init(id: 1, key: "style.rose", bg: [Color(hex: 0xE84A7F), Color(hex: 0xF7A1BE)], fg: .white, accent: .white, symbol: "heart.fill"),
        .init(id: 2, key: "style.teal", bg: [Color(hex: 0x00C2C7), Color(hex: 0x7FE3E5)], fg: .white, accent: .white, symbol: "drop.fill"),
        .init(id: 3, key: "style.night", bg: [Color(hex: 0x2B2B2B), Color(hex: 0x4A3A44)], fg: .white, accent: Color(hex: 0xF7A1BE), symbol: "moon.stars.fill"),
        .init(id: 4, key: "style.photo", bg: [.black.opacity(0.35), .black.opacity(0.55)], fg: .white, accent: .white, symbol: "camera.fill"),
        .init(id: 5, key: "style.christmas", bg: [Color(hex: 0xB3122E), Color(hex: 0x1E6B3A)], fg: .white, accent: Color(hex: 0xFFD66B), symbol: "snowflake"),
        .init(id: 6, key: "style.carnival", bg: [Color(hex: 0x7B2FF7), Color(hex: 0xF7B32F)], fg: .white, accent: Color(hex: 0x00E0C6), symbol: "theatermasks.fill"),
    ]
    static let tables: [ImageStyle] = [
        .init(id: 0, key: "style.clean", bg: [.white, .cream], fg: .ink, accent: .brand, symbol: "list.bullet"),
        .init(id: 1, key: "style.rose", bg: [Color(hex: 0xFFF0F5), Color(hex: 0xF7C6D8)], fg: .ink, accent: .brand, symbol: "heart.fill"),
        .init(id: 2, key: "style.night", bg: [Color(hex: 0x2B2B2B), Color(hex: 0x3B3036)], fg: .white, accent: Color(hex: 0xF7A1BE), symbol: "moon.fill"),
        .init(id: 3, key: "style.teal", bg: [Color(hex: 0xE6FAFA), Color(hex: 0xB6EEF0)], fg: .ink, accent: Color(hex: 0x008C90), symbol: "leaf.fill"),
    ]
}

enum ImageKind: String, CaseIterable, Identifiable { case slots, table, link; var id: String { rawValue } }

struct SlotsImageSheet: View {
    @Binding var showPaywall: Bool
    @EnvironmentObject var store: Store
    @EnvironmentObject var purchases: Purchases
    @Environment(\.dismiss) private var dismiss
    @State private var kind: ImageKind = Launch.has("-table") ? .table : .slots
    @State private var days = 3
    @State private var style = 0
    @State private var title = ""
    @State private var photo: PhotosPickerItem?
    @State private var background: UIImage?
    @State private var withQR = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("", selection: $kind) { ForEach(ImageKind.allCases) { Text(L.t("image.\($0.rawValue)")).tag($0) } }
                        .pickerStyle(.segmented).accessibilityIdentifier("image.kind")
                    if kind == .link { linkPanel } else { imagePanel }
                }
                .padding()
            }
            .background(Color.cream.ignoresSafeArea())
            .navigationTitle(L.t("slots.send"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L.t("common.close")) { dismiss() }.accessibilityIdentifier("image.close") } }
            .onChange(of: photo) { _, item in
                Task { if let item, let raw = try? await item.loadTransferable(type: Data.self) { background = UIImage(data: raw) } }
            }
            .onChange(of: kind) { _, _ in style = 0 }
        }
    }

    private var styles: [ImageStyle] { kind == .slots ? ImageStyle.slots : ImageStyle.tables }

    @ViewBuilder private var imagePanel: some View {
        if kind == .slots {
            Picker("", selection: $days) {
                Text(L.t("slots.today")).tag(1); Text(L.t("slots.3days")).tag(3); Text(L.t("slots.week")).tag(7)
            }.pickerStyle(.segmented)
        }
        card.frame(maxWidth: 320).shadow(color: .black.opacity(0.12), radius: 12, y: 6).accessibilityIdentifier("image.preview")
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(styles) { s in
                    Button { if Gate.canUseImageStyle(s.id, pro: purchases.hasPro) { style = s.id } else { showPaywall = true } } label: {
                        ZStack(alignment: .topTrailing) {
                            LinearGradient(colors: s.bg, startPoint: .top, endPoint: .bottom).frame(width: 54, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(Image(systemName: s.symbol).foregroundStyle(s.accent))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(style == s.id ? Color.brand : Color.muted.opacity(0.3), lineWidth: style == s.id ? 3 : 1))
                            if !Gate.canUseImageStyle(s.id, pro: purchases.hasPro) { Image(systemName: "lock.fill").font(.caption2).padding(4) }
                        }
                    }
                    .accessibilityIdentifier("style.\(s.id)")
                }
            }
        }
        if kind == .slots && style == 4 {
            PhotosPicker(selection: $photo, matching: .images) { Label(L.t("image.photo"), systemImage: "photo") }
        }
        TextField(L.t(kind == .slots ? "image.title.slots" : "image.title.table"), text: $title).textFieldStyle(.roundedBorder)
        if kind == .table { Toggle(L.t("image.qr"), isOn: $withQR) }
        ShareButton(items: { [render(), caption] }, label: L.t("image.share"), id: "image.share", prominent: true)
        if kind == .slots {
            Button { WhatsApp.open(Templates.whatsappURL(phone: "", text: caption)) } label: { Label(L.t("image.astext"), systemImage: "text.bubble") }
                .font(.footnote)
        } else {
            ShareButton(items: { [Codes.tableCode(store.data.services, header: L.t("table.header"))] }, label: L.t("table.code"), symbol: "doc.on.doc", id: "table.code")
                .font(.footnote)
        }
    }

    private var linkPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(L.t("link.title"), systemImage: "link").font(.headline)
            Text(L.t("link.explain")).font(.callout).foregroundStyle(.secondary)
            if store.data.services.isEmpty { Text(L.t("booking.noservices")).foregroundStyle(Color.danger) }
            ShareButton(items: { [URL(string: Codes.bookingLink(data: store.data, now: Clock.now))!] }, label: L.t("link.share"), symbol: "link", id: "link.share", prominent: true)
                .disabled(store.data.services.isEmpty)
            Button { UIPasteboard.general.string = Codes.bookingLink(data: store.data, now: Clock.now) } label: { Label(L.t("link.copy"), systemImage: "doc.on.doc") }
            Text(L.t("link.weekly")).font(.caption).foregroundStyle(.secondary)
        }.surface()
    }

    private var caption: String {
        if kind == .table { return L.t("table.caption") + "\n#manicure #unhas #tabeladeprecos" }
        let text = Templates.fill(Templates.text(.freeSlots, settings: store.data.settings), values: [.slots: Templates.slotsText(store.data, days: days, now: Clock.now), .pix: store.data.settings.pixKey])
        return text + "\n#agendaaberta #horarioslivres #manicure"
    }

    @ViewBuilder private var card: some View {
        let s = styles[min(style, styles.count - 1)]
        if kind == .slots { SlotsCard(data: store.data, days: days, style: s, title: title, background: style == 4 ? background : nil) }
        else { TableCard(data: store.data, style: s, title: title, qr: withQR ? Codes.tableCode(store.data.services, header: L.t("table.header")) : nil) }
    }

    @MainActor private func render() -> UIImage {
        let r = ImageRenderer(content: card.frame(width: 360))
        r.scale = 3
        return r.uiImage ?? UIImage()
    }
}

struct SlotsCard: View {
    var data: AppData
    var days: Int
    var style: ImageStyle
    var title: String
    var background: UIImage?
    var now = Clock.now

    var body: some View {
        let cal = Calendar.current
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: style.symbol).foregroundStyle(style.accent)
                Text(title.isEmpty ? L.t("image.title.slots") : title).font(.title2.bold())
            }
            if !data.settings.businessName.isEmpty { Text(data.settings.businessName).font(.subheadline).opacity(0.85) }
            let rows: [(Date, [Scheduling.Slot])] = (0..<days).compactMap { i in
                let d = cal.date(byAdding: .day, value: i, to: cal.startOfDay(for: now))!
                let g = Scheduling.gaps(on: d, data: data, minLength: 30, now: now)
                return g.isEmpty ? nil : (d, g)
            }
            if rows.isEmpty { Text(L.t("image.full")).font(.headline) }
            ForEach(rows, id: \.0) { d, gaps in
                VStack(alignment: .leading, spacing: 6) {
                    Text(L.day(d)).font(.headline).foregroundStyle(style.accent)
                    FlowChips(items: gaps.map { "\(L.time($0.start))–\(L.time($0.end))" }, fg: style.fg)
                }
            }
            if !data.settings.pixKey.isEmpty { Text("Pix: \(data.settings.pixKey)").font(.caption).opacity(0.85) }
            if data.settings.showAppName { Text("Agenda Offline").font(.caption).opacity(0.6).frame(maxWidth: .infinity, alignment: .trailing) }
        }
        .foregroundStyle(style.fg)
        .padding(22)
        .background {
            ZStack {
                if let background { Image(uiImage: background).resizable().scaledToFill() }
                LinearGradient(colors: style.bg, startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct FlowChips: View {
    var items: [String]
    var fg: Color
    var body: some View {
        let rows = stride(from: 0, to: items.count, by: 2).map { Array(items[$0..<min($0 + 2, items.count)]) }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: 6) {
                    ForEach(rows[r], id: \.self) { t in
                        Text(t).font(.callout.weight(.semibold).monospacedDigit()).lineLimit(1).fixedSize().padding(.horizontal, 10).padding(.vertical, 5)
                            .background(fg.opacity(0.14), in: Capsule())
                    }
                }
            }
        }
    }
}

struct TableCard: View {
    var data: AppData
    var style: ImageStyle
    var title: String
    var qr: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.isEmpty ? L.t("image.title.table") : title).font(.title2.bold())
            if !data.settings.businessName.isEmpty { Text(data.settings.businessName).font(.subheadline).opacity(0.85) }
            ForEach(data.services) { s in
                HStack(alignment: .firstTextBaseline) {
                    Text(s.name)
                    Text(String(repeating: "·", count: 30)).lineLimit(1).opacity(0.35)
                    Text(L.money(s.price, symbol: data.settings.currencySymbol)).bold().foregroundStyle(style.accent)
                }.font(.callout)
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.f("table.valid %@", Clock.now.formatted(.dateTime.day().month(.twoDigits).year()))).font(.caption)
                    if !data.settings.pixKey.isEmpty { Text("Pix: \(data.settings.pixKey)").font(.caption) }
                    if data.settings.showAppName { Text("Agenda Offline").font(.caption).opacity(0.6) }
                }
                Spacer()
                if let qr, let img = QR.image(qr) {
                    VStack(spacing: 2) {
                        Image(uiImage: img).interpolation(.none).resizable().frame(width: 74, height: 74).padding(4).background(.white)
                        Text(L.t("image.qr.scan")).font(.system(size: 12))
                    }
                }
            }
        }
        .foregroundStyle(style.fg)
        .padding(22)
        .background(LinearGradient(colors: style.bg, startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

enum QR {
    static func image(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "L"
        guard let out = f.outputImage, let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

enum RecapImage {
    @MainActor static func render(_ data: AppData, year: Int) -> UIImage {
        let cal = Calendar.current
        let start = cal.date(from: DateComponents(year: year, month: 1, day: 1))!
        let end = cal.date(byAdding: .year, value: 1, to: start)!
        let s = Money.summary(data, from: start, to: end)
        let clients = Set(data.appointments.filter { $0.start >= start && $0.start < end && $0.status == .done }.compactMap(\.clientID)).count
        let top = Dictionary(grouping: data.appointments.filter { $0.start >= start && $0.start < end && $0.status == .done }.flatMap(\.serviceNames), by: { $0 })
            .max { $0.value.count < $1.value.count }?.key ?? "—"
        let view = VStack(alignment: .leading, spacing: 14) {
            Text(L.f("recap.title %@", String(year))).font(.title.bold())
            Text(L.f("recap.services %lld", s.count)).font(.title3)
            Text(L.f("recap.clients %lld", clients)).font(.title3)
            Text(L.f("recap.top %@", top)).font(.title3)
            if data.settings.showIncomeOnRecap { Text(L.money(s.income, symbol: data.settings.currencySymbol)).font(.largeTitle.bold()) }
            Text("Agenda Offline").font(.caption).opacity(0.7)
        }
        .foregroundStyle(.white).padding(28).frame(width: 360, alignment: .leading)
        .background(LinearGradient(colors: [.brand, .teal], startPoint: .topLeading, endPoint: .bottomTrailing))
        let r = ImageRenderer(content: view)
        r.scale = 3
        return r.uiImage ?? UIImage()
    }

    @MainActor static func milestone(_ count: Int) -> UIImage {
        let view = VStack(spacing: 12) {
            Text("🎉").font(.system(size: 60))
            Text(L.f("milestone.text %lld", count)).font(.title2.bold()).multilineTextAlignment(.center)
            Text("Agenda Offline").font(.caption).opacity(0.7)
        }
        .foregroundStyle(.white).padding(30).frame(width: 360)
        .background(LinearGradient(colors: [.brand, Color(hex: 0xF7A1BE)], startPoint: .top, endPoint: .bottom))
        let r = ImageRenderer(content: view)
        r.scale = 3
        return r.uiImage ?? UIImage()
    }
}
