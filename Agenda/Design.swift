import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    static let brand = Color(hex: 0x440800)
    static let blush = Color(hex: 0xFCCED4)
    static let butter = Color(hex: 0xF9F0BE)
    static let teal = Color(hex: 0x00C2C7)
    static let cream = Color(hex: 0xFFF7F2)
    static let ink = Color(hex: 0x2B2B2B)
    static let ok = Color(hex: 0x34C759)
    static let wait = Color(hex: 0xFF9500)
    static let danger = Color(hex: 0xFF3B30)
    static let muted = Color(hex: 0x8E8E93)
    static let servicePalette: [Color] = [.brand, .teal, Color(hex: 0x9B6BDF), Color(hex: 0xF2A93B), Color(hex: 0x4A90E2), Color(hex: 0x5BBF73)]
    static func service(_ i: Int) -> Color { servicePalette[((i % 6) + 6) % 6] }
}

struct CardSurface: ViewModifier {
    var fill: Color = .white
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
    }
}

extension View {
    func surface(_ fill: Color = .white) -> some View { modifier(CardSurface(fill: fill)) }
}

struct StateBanner: View {
    var symbol: String
    var text: String
    var tint: Color
    var button: String? = nil
    var buttonID: String? = nil
    var action: (() -> Void)? = nil
    var secondary: String? = nil
    var secondaryAction: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 76, height: 76)
                .background(tint.opacity(0.12), in: Circle())
            Text(text)
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            if let button, let action {
                Button(button, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(.brand)
                    .accessibilityIdentifier(buttonID ?? "")
            }
            if let secondary, let secondaryAction {
                Button(secondary, action: secondaryAction).font(.footnote)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

extension AppointmentStatus {
    var color: Color {
        switch self {
        case .pending: .wait
        case .confirmed: .ok
        case .done: .teal
        case .noShow, .cancelled: .muted
        }
    }
    var key: String { "status.\(rawValue)" }
    var symbol: String {
        switch self {
        case .pending: "clock"
        case .confirmed: "checkmark.circle.fill"
        case .done: "checkmark.seal.fill"
        case .noShow: "person.fill.xmark"
        case .cancelled: "xmark.circle"
        }
    }
}

struct Chip: View {
    var text: String
    var color: Color
    var body: some View {
        Text(text).font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule()).foregroundStyle(color)
    }
}

struct ShareButton: View {
    var items: () -> [Any]
    var label: String
    var symbol = "square.and.arrow.up"
    var id: String
    var prominent = false
    @State private var payload: SharePayload?

    var body: some View {
        Group {
            if prominent {
                Button { payload = SharePayload(items: items()) } label: { Label(label, systemImage: symbol).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).tint(.brand)
            } else {
                Button { payload = SharePayload(items: items()) } label: { Label(label, systemImage: symbol) }
            }
        }
        .accessibilityIdentifier(id)
        .sheet(item: $payload) { p in ShareSheetHost(items: p.items) }
    }
}

struct SharePayload: Identifiable { let id = UUID(); var items: [Any] }

struct ShareSheetHost: View {
    var items: [Any]
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        if Launch.uiTesting {
            VStack(spacing: 16) {
                Text(L.t("share.ready")).font(.headline).accessibilityIdentifier("share.requested")
                Button(L.t("common.close")) { dismiss() }.accessibilityIdentifier("share.close")
            }
            .presentationDetents([.medium])
        } else {
            ActivitySheet(items: items)
        }
    }
}

struct ActivitySheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

enum WhatsApp {
    @MainActor static var lastOpened: String = ""
    @MainActor static func open(_ url: URL?) {
        guard let url else { return }
        lastOpened = url.absoluteString
        if Launch.uiTesting { return }
        UIApplication.shared.open(url)
    }
}
