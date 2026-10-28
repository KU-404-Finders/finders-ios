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
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @GestureState private var drag: CGSize = .zero
    private var mapPoints: [CampusCoordinate] {
        store.mapGeometry.points
    }
    var body: some View {
        GeometryReader { proxy in
            let projection = AndroidCampusProjection(points: mapPoints, size: proxy.size, zoom: zoom,
                pan: CGSize(width: pan.width + drag.width, height: pan.height + drag.height))
            ZStack(alignment: .bottomTrailing) {
                Color(hex: 0xEEF3EA)
                Canvas { context, _ in drawMap(context, projection: projection) }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 8)
                        .updating($drag) { value, state, _ in state = value.translation }
                        .onEnded { value in
                            pan = projection.clamp(CGSize(width: pan.width + value.translation.width, height: pan.height + value.translation.height))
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
                HStack(spacing: 5) {
                    zoomButton("−") { changeZoom(max(0.75, zoom - 0.25), size: proxy.size) }
                    zoomButton("+") { changeZoom(min(3, zoom + 0.25), size: proxy.size) }
                    zoomButton(String(String(describing: Double(zoom)).prefix(3)) + "x", wide: true) { zoom = 1; pan = .zero }
                }.padding(5).background(.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 12)).padding(14)
                if store.loadingError != nil {
                    Text("지도 데이터를 불러오는 중입니다.").finderFont(14).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.clipped()
                .onChange(of: proxy.size) { _, size in
                    pan = AndroidCampusProjection(points: mapPoints, size: size, zoom: zoom, pan: pan).clamp(pan)
                }
        }
    }
    private func zoomButton(_ text: String, wide: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).finderFont(13, .bold).foregroundStyle(FinderTheme.green)
                .frame(width: wide ? 42 : 34, height: 34)
                .background(Color(hex: 0xF1F5F1), in: Capsule())
                .overlay(Capsule().stroke(.white, lineWidth: 0.5))
        }.buttonStyle(.plain)
    }
    private func changeZoom(_ next: CGFloat, size: CGSize) {
        zoom = next
        pan = AndroidCampusProjection(points: mapPoints, size: size, zoom: next, pan: pan).clamp(pan)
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
