import SwiftUI

// A direct rendering port of Android CampusMapCanvas.kt using the same three JSON files.
struct CampusMapView: View {
    @Binding var selectedBuilding: String?
    var pins: [CampusPin] = []
    var connectPins = false
    var highlightedBuildings: Set<String> = []
    var showPinNumbers = true
    var onPointSelected: ((CampusCoordinate) -> Void)? = nil
    var buildingTapToleranceMeters: Double = 0.8

    private let store = CampusStore.shared
    private static let zoomRange: ClosedRange<CGFloat> = 0.75...4
    private static let osmCopyright = URL(string: "https://www.openstreetmap.org/copyright")!
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @GestureState private var drag: CGSize = .zero
    @State private var pinch: CGFloat = 1
    @State private var pinchAnchor: UnitPoint = .center
    private var mapPoints: [CampusCoordinate] {
        store.mapGeometry.points
    }
    private func clampZoom(_ value: CGFloat) -> CGFloat { min(max(value, Self.zoomRange.lowerBound), Self.zoomRange.upperBound) }

    /// Projection for the current gesture state. A pinch zooms around the fingers' start point so the
    /// map does not jump; the committed zoom/pan is re-derived from the same math in `commitPinch`.
    private func projection(size: CGSize, pinch: CGFloat, drag: CGSize) -> AndroidCampusProjection {
        let target = clampZoom(zoom * pinch)
        guard target != zoom else {
            return AndroidCampusProjection(points: mapPoints, size: size, zoom: zoom,
                                           pan: CGSize(width: pan.width + drag.width, height: pan.height + drag.height))
        }
        let base = AndroidCampusProjection(points: mapPoints, size: size, zoom: zoom, pan: pan)
        let anchor = CGPoint(x: pinchAnchor.x * size.width, y: pinchAnchor.y * size.height)
        let ratio = target / zoom
        let origin = CGPoint(x: anchor.x - (anchor.x - base.origin.x) * ratio, y: anchor.y - (anchor.y - base.origin.y) * ratio)
        let scaled = AndroidCampusProjection(points: mapPoints, size: size, zoom: target, pan: .zero)
        let nextPan = CGSize(width: origin.x - (size.width - scaled.content.width) / 2 + drag.width,
                             height: origin.y - (size.height - scaled.content.height) / 2 + drag.height)
        return AndroidCampusProjection(points: mapPoints, size: size, zoom: target, pan: nextPan)
    }
    private func commitPinch(_ magnification: CGFloat, size: CGSize) {
        let result = projection(size: size, pinch: magnification, drag: .zero)
        zoom = clampZoom(zoom * magnification)
        pan = result.clamp(CGSize(width: result.origin.x - (size.width - result.content.width) / 2,
                                  height: result.origin.y - (size.height - result.content.height) / 2))
    }

    var body: some View {
        GeometryReader { proxy in
            let projection = projection(size: proxy.size, pinch: pinch, drag: drag)
            ZStack(alignment: .bottomTrailing) {
                Color(hex: 0xEEF3EA)
                Canvas { context, _ in drawMap(context, projection: projection) }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 6)
                        .updating($drag) { value, state, _ in state = value.translation }
                        .onEnded { value in
                            // Stop exactly where the finger lifts; no momentum or settling animation.
                            var transaction = Transaction(); transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                pan = projection.clamp(CGSize(width: pan.width + value.translation.width, height: pan.height + value.translation.height))
                            }
                        })
                    .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                        let point = projection.coordinate(tap.location)
                        guard store.mapGeometry.contains(point) else { return }
                        if let onPointSelected {
                            onPointSelected(point)
                        } else if let building = store.buildings.first(where: {
                            CampusStore.contains(point, ring: $0.rings.first ?? []) || CampusStore.distanceToRingMeters(point, ring: $0.rings.first ?? []) <= buildingTapToleranceMeters
                        }) {
                            selectedBuilding = building.name
                        }
                    })
                    .accessibilityLabel("캠퍼스 지도")
                // Pinch arrives through UIKit so an enclosing ScrollView cannot steal the second finger.
                MapPinchBridge(mapSize: proxy.size, onChanged: { scale, anchor in
                    let size = proxy.size
                    pinchAnchor = UnitPoint(x: size.width > 0 ? anchor.x / size.width : 0.5, y: size.height > 0 ? anchor.y / size.height : 0.5)
                    pinch = scale
                }, onEnded: { scale in
                    commitPinch(scale, size: proxy.size)
                    pinch = 1
                }).frame(width: 0, height: 0).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).allowsHitTesting(false)
                HStack(spacing: 4) {
                    zoomButton(symbol: "minus", label: "축소") { changeZoom(zoom / 1.3, size: proxy.size) }
                    zoomButton(symbol: "plus", label: "확대") { changeZoom(zoom * 1.3, size: proxy.size) }
                    Button { withAnimation(.easeOut(duration: 0.25)) { zoom = 1; pan = .zero } } label: {
                        Text(String(format: "%.1fx", Double(clampZoom(zoom * pinch))))
                            .finderFont(12, .bold).foregroundStyle(FinderTheme.green).monospacedDigit()
                            .frame(width: 46, height: 36).background(Color(hex: 0xF1F5F1), in: Capsule())
                    }.buttonStyle(.plain).accessibilityLabel("배율 초기화")
                }.padding(5).background(.white.opacity(0.94), in: RoundedRectangle(cornerRadius: 14))
                    .shadow(color: .black.opacity(0.08), radius: 4, y: 2).padding(12)
                // ODbL credit, shown on every map (Resources/Campus/ATTRIBUTION.txt). Opens the
                // OpenStreetMap copyright page in the browser.
                Link(destination: Self.osmCopyright) {
                    Text("© OpenStreetMap").finderFont(10).foregroundStyle(Color(hex: 0x5C665C))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))
                }.accessibilityLabel("지도 데이터 출처: OpenStreetMap 기여자")
                    .padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                if store.loadingError != nil {
                    Text("지도 데이터를 불러오는 중입니다.").finderFont(14).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.clipped()
                .onChange(of: proxy.size) { _, size in
                    pan = AndroidCampusProjection(points: mapPoints, size: size, zoom: zoom, pan: pan).clamp(pan)
                }
        }
    }
    private func zoomButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .bold)).foregroundStyle(FinderTheme.green)
                .frame(width: 36, height: 36)
                .background(Color(hex: 0xF1F5F1), in: Circle())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
    /// Button zoom keeps the viewport center fixed, like a pinch centered on screen.
    private func changeZoom(_ next: CGFloat, size: CGSize) {
        let target = clampZoom(next)
        guard target != zoom else { return }
        pinchAnchor = .center
        withAnimation(.easeOut(duration: 0.22)) { commitPinch(target / zoom, size: size) }
    }
    private func drawMap(_ context: GraphicsContext, projection: AndroidCampusProjection) {
        for road in store.paths {
            let width: CGFloat = ["residential", "service"].contains(road.highway) ? 1 : (road.highway == "pedestrian" ? 1.2 : 0.8)
            context.stroke(projection.path(road.coordinates, closed: road.isClosed), with: .color(Color(hex: 0xC9D3CA)), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        context.stroke(projection.path(store.mapGeometry.outerBoundary), with: .color(Color(hex: 0x2E442F)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        for building in store.buildings {
            let selected = building.name == selectedBuilding || highlightedBuildings.contains(building.name)
            let lake = building.name == "일감호"
            let fill = Color(hex: selected ? 0x5FAF69 : (lake ? 0xAED7EC : 0xC4D09A))
            let stroke = selected ? FinderTheme.green : (lake ? Color(hex: 0xAED7EC).opacity(0.8) : Color(hex: 0x849362))
            let ring = building.rings.first ?? []
            let path = projection.path(ring)
            context.fill(path, with: .color(fill))
            context.stroke(path, with: .color(stroke), lineWidth: selected ? 1.8 : 0.8)
            if zoom >= 1.15 || lake {
                let center = CampusCoordinate(latitude: ring.map(\.latitude).reduce(0, +) / Double(max(1, ring.count)), longitude: ring.map(\.longitude).reduce(0, +) / Double(max(1, ring.count)))
                drawLabel(building.name, lake: lake, point: projection.point(center), context: context)
            }
        }
        if connectPins && pins.count >= 2 {
            context.stroke(projection.path(pins.map(\.coordinate), closed: false), with: .color(Color(hex: 0xCB4050)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
        }
        for (index, pin) in pins.enumerated() {
            let point = projection.point(pin.coordinate)
            context.fill(Path(ellipseIn: CGRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16)), with: .color(FinderTheme.danger))
            context.fill(Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)), with: .color(.white))
            if showPinNumbers {
                context.draw(Text("\(index + 1)").font(.finder(11, .bold)).foregroundColor(Color(hex: 0xCB4050)), at: CGPoint(x: point.x, y: point.y - 17))
            }
        }
    }
    private func drawLabel(_ name: String, lake: Bool, point: CGPoint, context: GraphicsContext) {
        let chars = Array(name)
        let chunk = chars.count <= 8 ? 4 : 5
        let lines: [String] = chars.count <= 5 || zoom >= 2 ? [name] : stride(from: 0, to: chars.count, by: chunk).map { String(chars[$0..<min($0 + chunk, chars.count)]) }
        let size: CGFloat = zoom >= 1.75 ? 11.5 : (zoom >= 1.15 ? 10.5 : 9.5)
        for (index, line) in lines.enumerated() {
            let center = CGPoint(x: point.x, y: point.y + (CGFloat(index) - CGFloat(lines.count - 1) / 2) * size * 1.08)
            let outline = Text(line).font(.finder(size, .bold)).foregroundColor(.white)
            for delta in [CGSize(width: -0.8, height: 0), CGSize(width: 0.8, height: 0), CGSize(width: 0, height: -0.8), CGSize(width: 0, height: 0.8)] {
                context.draw(outline, at: CGPoint(x: center.x + delta.width, y: center.y + delta.height))
            }
            context.draw(Text(line).font(.finder(size, .bold)).foregroundColor(Color(hex: lake ? 0x4E8296 : 0x3C4A30)), at: center)
        }
    }
}

private struct AndroidCampusProjection {
    let size: CGSize
    let content: CGSize
    let minLongitude: Double
    let maxLatitude: Double
    let scale: Double
    let origin: CGPoint
    init(points: [CampusCoordinate], size: CGSize, zoom: CGFloat, pan: CGSize) {
        self.size = size
        minLongitude = points.map(\.longitude).min() ?? 127.0727
        maxLatitude = points.map(\.latitude).max() ?? 37.545
        let width = max(1e-9, (points.map(\.longitude).max() ?? minLongitude + 0.01) - minLongitude)
        let height = max(1e-9, maxLatitude - (points.map(\.latitude).min() ?? maxLatitude - 0.01))
        scale = min(max(1, size.width - 16) / width, max(1, size.height - 16) / height) * zoom
        content = CGSize(width: width * scale, height: height * scale)
        func bounded(_ value: CGFloat, content: CGFloat, viewport: CGFloat) -> CGFloat {
            guard content > viewport - 16 else { return 0 }
            let limit = (content - viewport) / 2 + 8
            return min(max(value, -limit), limit)
        }
        origin = CGPoint(x: (size.width - content.width) / 2 + bounded(pan.width, content: content.width, viewport: size.width),
                         y: (size.height - content.height) / 2 + bounded(pan.height, content: content.height, viewport: size.height))
    }
    func clamp(_ pan: CGSize) -> CGSize {
        func bound(_ value: CGFloat, content: CGFloat, viewport: CGFloat) -> CGFloat {
            guard content > viewport - 16 else { return 0 }
            let limit = (content - viewport) / 2 + 8
            return min(max(value, -limit), limit)
        }
        return CGSize(width: bound(pan.width, content: content.width, viewport: size.width), height: bound(pan.height, content: content.height, viewport: size.height))
    }
    func point(_ coordinate: CampusCoordinate) -> CGPoint {
        CGPoint(x: origin.x + (coordinate.longitude - minLongitude) * scale, y: origin.y + (maxLatitude - coordinate.latitude) * scale)
    }
    func coordinate(_ point: CGPoint) -> CampusCoordinate {
        CampusCoordinate(latitude: maxLatitude - (point.y - origin.y) / scale, longitude: minLongitude + (point.x - origin.x) / scale)
    }
    func path(_ points: [CampusCoordinate], closed: Bool = true) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: point(first))
        for coordinate in points.dropFirst() { path.addLine(to: point(coordinate)) }
        if closed { path.closeSubpath() }
        return path
    }
}
