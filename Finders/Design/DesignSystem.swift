import SwiftUI

// Values and component geometry from Android AppBars.kt, PostCards.kt and Type.kt.
enum FinderTheme {
    static let green = Color(hex: 0x1B6425)
    static let loginGreen = Color(hex: 0x4A6741)
    static let mint = Color(hex: 0xE4F6E5)
    static let lime = Color(hex: 0xCFF6D6)
    static let canvas = Color(hex: 0xF4F4F4)
    static let card = Color.white
    static let ink = Color.black
    static let orange = Color(hex: 0xB3261E)
    static let textGray = Color(hex: 0x8A8A8A)
    static let danger = Color(hex: 0xFF5D7A)
    /// Found posts: blue text on a sky-blue field (badge and chat avatar). Lost posts keep the pink pair.
    static let blue = Color(hex: 0x1565C0)
    static let sky = Color(hex: 0xE3F2FD)
    static let pink = Color(hex: 0xFFECEF)
    static let categories = ["전체", "전자기기", "지갑/카드", "의류/패션잡화", "가방/파우치", "책/문구/서류", "텀블러/컵", "우산", "열쇠/키링", "기타"]
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

extension Font {
    static func finder(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "Bold"
        case .semibold: name = "SemiBold"
        case .medium: name = "Medium"
        case .light, .thin, .ultraLight: name = "Light"
        default: name = "Regular"
        }
        return .custom("Pretendard-" + name, size: size)
    }
}

extension View {
    func finderFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View { font(.finder(size, weight)) }
    func finderCard() -> some View {
        padding(16).background(Color.white, in: RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
    }
}

struct FinderPrimaryButton: ButtonStyle {
    var secondary = false
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.finderFont(14, .bold).frame(maxWidth: .infinity).frame(height: 45)
            .foregroundStyle(secondary ? FinderTheme.green : .white)
            .background(isEnabled ? (secondary ? FinderTheme.mint : FinderTheme.green) : Color(hex: 0xD9D9D9), in: RoundedRectangle(cornerRadius: 8))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Screen name centred on the green top bars; each screen lays its buttons over it.
struct FinderTopBarTitle: View {
    let title: String
    var body: some View {
        Text(title).finderFont(18, .bold).foregroundStyle(.white).lineLimit(1).accessibilityAddTraits(.isHeader)
    }
}

struct SectionHeading: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).finderFont(16, .bold)
            if let subtitle { Text(subtitle).finderFont(12).foregroundStyle(Color.gray) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// Pull to refresh whose work survives the redraw it causes. SwiftUI cancels the task of a plain
    /// `.refreshable` as soon as the action changes view state (setting a loading flag is enough), so
    /// the request finished but its result was dropped and the list stayed as it was: in 1.0.1 a new
    /// post only appeared after leaving the board and coming back. The work therefore runs in its own
    /// task; the refresh indicator still waits for it to finish.
    func finderRefreshable(_ action: @escaping @MainActor () async -> Void) -> some View {
        refreshable { await Task { @MainActor in await action() }.value }
    }
}

struct FinderEmptyState: View {
    let symbol: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 8) {
            if !title.isEmpty { Text(title).finderFont(15, .medium) }
            if !message.isEmpty { Text(message).finderFont(13).foregroundStyle(.gray) }
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(24)
    }
}

struct ErrorNotice: View {
    let message: String
    var retry: (() -> Void)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message).finderFont(13).foregroundStyle(Color(hex: 0xB3261E))
            if let retry { Button("다시 시도", action: retry).finderFont(13) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ItemArtwork: View {
    @EnvironmentObject private var session: AppSession
    let item: FinderItem
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                item.imageUrl == nil ? FinderTheme.canvas : Color(hex: 0xE7E7E7)
                if let url = session.client.imageURL(item.imageUrl) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else { Text("IMG").finderFont(11, .bold).foregroundStyle(FinderTheme.textGray) }
                    }
                }
            }.frame(width: proxy.size.width, height: proxy.size.height).clipped()
        }.accessibilityLabel("게시글 사진")
    }
}

struct PostTypeBadge: View {
    let type: ItemType
    var body: some View {
        Text(type == .found ? "습득" : "분실").finderFont(11, .bold)
            .foregroundStyle(type == .found ? FinderTheme.blue : FinderTheme.danger)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(type == .found ? FinderTheme.sky : FinderTheme.pink, in: RoundedRectangle(cornerRadius: 5))
    }
}

struct PostStatusBadge: View {
    let resolved: Bool
    var body: some View {
        Text(resolved ? "해결됨" : "미해결").finderFont(11, .bold)
            .foregroundStyle(resolved ? Color(hex: 0x777777) : FinderTheme.green)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(resolved ? Color(hex: 0xEDEDED) : FinderTheme.mint, in: RoundedRectangle(cornerRadius: 5))
    }
}

struct ItemCard: View {
    let item: FinderItem
    var showStatus = true
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    PostTypeBadge(type: item.type)
                    if showStatus { PostStatusBadge(resolved: item.isReturned) }
                    Spacer(minLength: 2)
                    Text(item.createdAt.finderDate).finderFont(12).foregroundStyle(FinderTheme.textGray)
                }
                Text(item.title).finderFont(14, .bold).foregroundStyle(.black).padding(.top, 10)
                Text("◇ \(item.kind)").finderFont(12).foregroundStyle(FinderTheme.textGray).padding(.top, 8)
            }.frame(maxWidth: .infinity, alignment: .leading)
            ItemArtwork(item: item).frame(width: 58, height: 58).clipShape(RoundedRectangle(cornerRadius: 10))
        }.padding(16).background(Color.white, in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
            .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}

/// 44pt circular icon button: the minimum comfortable touch target for bars and toolbars.
struct FinderIconButton: View {
    let systemName: String
    let label: String
    var size: CGFloat = 20
    var weight: Font.Weight = .medium
    var tint: Color = FinderTheme.ink
    var fill: Color = .clear
    var diameter: CGFloat = 44
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemName).font(.system(size: size, weight: weight)).foregroundStyle(tint)
                .frame(width: diameter, height: diameter).background(fill, in: Circle()).contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}

/// Shared navigation bar: chevron back with a full 44pt target, title/subtitle, optional trailing actions.
struct FinderNavBar<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var background: Color = .white
    var onBack: (() -> Void)? = nil
    /// When set, the title and subtitle act as one button (the chat room opens its post).
    var onTitleTap: (() -> Void)? = nil
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.dismiss) private var dismiss

    init(title: String, subtitle: String? = nil, background: Color = .white, onBack: (() -> Void)? = nil,
         onTitleTap: (() -> Void)? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title; self.subtitle = subtitle; self.background = background; self.onBack = onBack
        self.onTitleTap = onTitleTap; self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 4) {
            FinderIconButton(systemName: "chevron.left", label: "뒤로가기", size: 19, weight: .semibold) {
                if let onBack { onBack() } else { dismiss() }
            }
            if let onTitleTap {
                Button(action: onTitleTap) {
                    titleBlock.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            } else {
                titleBlock
                Spacer(minLength: 8)
            }
            trailing()
        }.padding(.horizontal, 8).frame(height: 56).background(background)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.06)).frame(height: 0.5) }
    }
}

extension FinderNavBar {
    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).finderFont(subtitle == nil ? 20 : 17, .bold).foregroundStyle(Color(hex: 0x1E1E1E)).lineLimit(1)
            if let subtitle { Text(subtitle).finderFont(12).foregroundStyle(FinderTheme.textGray).lineLimit(1) }
        }
    }
}

extension FinderNavBar where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, background: Color = .white, onBack: (() -> Void)? = nil) {
        self.init(title: title, subtitle: subtitle, background: background, onBack: onBack) { EmptyView() }
    }
}

/// Kept for call sites that predate FinderNavBar.
struct AndroidBackBar: View {
    let title: String
    var background: Color = .white
    var onBack: (() -> Void)? = nil
    var body: some View { FinderNavBar(title: title, background: background, onBack: onBack) }
}

/// Circular avatar with a brand gradient and a symbol, used for chat rooms and comments.
/// `fill`/`symbolColor` replace the gradient with a flat pair (post-type chat avatars).
struct FinderAvatar: View {
    let systemName: String
    var diameter: CGFloat = 52
    var muted = false
    var fill: Color? = nil
    var symbolColor: Color? = nil
    var body: some View {
        ZStack {
            Circle().fill(background)
            Image(systemName: systemName).font(.system(size: diameter * 0.42, weight: .semibold))
                .foregroundStyle(symbolColor ?? (muted ? FinderTheme.textGray : .white))
        }.frame(width: diameter, height: diameter).accessibilityHidden(true)
    }
    private var background: AnyShapeStyle {
        if let fill { return AnyShapeStyle(fill) }
        if muted { return AnyShapeStyle(Color(hex: 0xECEFEC)) }
        return AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x2E8A3C), FinderTheme.green], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

/// iOS Settings look for 마이페이지 and 알림 설정: grouped canvas, tile icons, one-line rows.
enum SettingsStyle {
    static let canvas = Color(hex: 0xF2F2F7)
    static let secondary = Color(hex: 0x8E8E93)
    /// Corner radius of an inset-grouped section, for custom cards placed between sections:
    /// iOS 26 rounded the groups far more than earlier versions.
    static var groupRadius: CGFloat {
        if #available(iOS 26.0, *) { return 24 }
        return 10
    }
}

/// White symbol on a rounded colour tile, like the icons in the Settings app.
struct SettingsIcon: View {
    let systemName: String
    let color: Color
    var body: some View {
        Image(systemName: systemName).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 30, height: 30).background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Row label: tile icon, title, then an optional grey value before the chevron.
struct SettingsRow: View {
    let icon: String
    let color: Color
    let title: String
    var value: String? = nil
    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(systemName: icon, color: color)
            Text(title).finderFont(16).foregroundStyle(FinderTheme.ink).lineLimit(1)
            Spacer(minLength: 8)
            if let value { Text(value).finderFont(15).foregroundStyle(SettingsStyle.secondary).lineLimit(1) }
        }
    }
}

extension String {
    var finderDate: String { String(prefix(10)) }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
