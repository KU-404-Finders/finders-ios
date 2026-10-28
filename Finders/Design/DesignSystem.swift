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

struct FinderMark: View {
    var size: CGFloat = 44
    var body: some View { Image("img_lost_and_found_ku").resizable().scaledToFit().frame(width: size, height: size).accessibilityLabel("찾을건대 로고") }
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
            .foregroundStyle(type == .found ? FinderTheme.green : FinderTheme.danger)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(type == .found ? FinderTheme.mint : Color(hex: 0xFFECEF), in: RoundedRectangle(cornerRadius: 5))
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

struct AndroidBackBar: View {
    let title: String
    var background = FinderTheme.canvas
    var onBack: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HStack(spacing: 8) {
            Button { if let onBack { onBack() } else { dismiss() } } label: {
                Image("img_left_arrow").resizable().scaledToFit().frame(width: 24, height: 24)
            }.accessibilityLabel("뒤로가기")
            Text(title).finderFont(22, .bold).foregroundStyle(Color(hex: 0x1E1E1E))
            Spacer()
        }.padding(.horizontal, 10).frame(height: 56).background(background)
    }
}

extension String {
    var finderDate: String { String(prefix(10)) }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
