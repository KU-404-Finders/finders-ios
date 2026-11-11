import SwiftUI

/// Full-screen photo shown over a post: tap anywhere (or the close button) to shrink it back,
/// pinch to look closer. Used as an overlay so it grows out of the page instead of sliding up.
struct PhotoViewer: View {
    let url: URL
    let onClose: () -> Void
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit()
                        .scaleEffect(min(4, max(1, zoom * pinch)))
                        .gesture(MagnifyGesture()
                            .updating($pinch) { value, state, _ in state = value.magnification }
                            .onEnded { value in zoom = min(4, max(1, zoom * value.magnification)) })
                } else if phase.error != nil {
                    Text("사진을 불러오지 못했습니다.").finderFont(14).foregroundStyle(.white.opacity(0.8))
                } else {
                    ProgressView().tint(.white)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onClose)
        .overlay(alignment: .topTrailing) {
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(.white.opacity(0.18), in: Circle())
            }.buttonStyle(.plain).padding(.trailing, 12).padding(.top, 4).accessibilityLabel("사진 닫기")
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
    }
}
