import Foundation

struct CampusCoordinate: Hashable, Sendable {
    let latitude: Double
    let longitude: Double
}

struct CampusPin: Identifiable, Hashable, Sendable {
    let id: String
    let latitude: Double
    let longitude: Double

    var coordinate: CampusCoordinate {
        CampusCoordinate(latitude: latitude, longitude: longitude)
    }
}

struct CampusBuilding: Identifiable, Sendable {
    let id: Int
    let name: String
    let levels: Int
    let undergroundLevels: Int
    let rings: [[CampusCoordinate]]

    /// Landmarks remain visible on the map but have no indoor floor picker.
    var isOutdoor: Bool { [33, 34, 36].contains(id) }

    var floors: [Int] {
        let basement = undergroundLevels > 0 ? Array(-undergroundLevels ... -1) : []
        return basement + Array(1 ... max(levels, 1))
    }

    var center: CampusCoordinate {
        let vertices = Array((rings.first ?? []).dropLast())
        guard !vertices.isEmpty else {
            return CampusCoordinate(latitude: 37.5417, longitude: 127.0767)
        }
        // Bounding-box centers are stable for concave buildings and closed rings.
        return CampusCoordinate(
            latitude: ((vertices.map(\.latitude).min() ?? 0) + (vertices.map(\.latitude).max() ?? 0)) / 2,
            longitude: ((vertices.map(\.longitude).min() ?? 0) + (vertices.map(\.longitude).max() ?? 0)) / 2
        )
    }
}

struct CampusPath: Sendable {
    let coordinates: [CampusCoordinate]
    let highway: String
    let isClosed: Bool
}

/// Rendering and outdoor selection share the same expanded campus outline.
struct CampusMapGeometry: Sendable {
    let points: [CampusCoordinate]
    let outerBoundary: [CampusCoordinate]

    init(boundary: [[CampusCoordinate]], buildings: [CampusBuilding], paths: [CampusPath]) {
        points = boundary.flatMap { $0 } + buildings.flatMap { $0.rings.first ?? [] } + paths.flatMap(\.coordinates)
        outerBoundary = Self.expandedHull(points)
    }

    func contains(_ coordinate: CampusCoordinate) -> Bool {
        guard outerBoundary.count >= 3 else { return false }
        // Match Android's 0.8 m edge tolerance for projection rounding and perimeter taps.
        return CampusStore.contains(coordinate, ring: outerBoundary)
            || CampusStore.distanceToRingMeters(coordinate, ring: outerBoundary) <= 0.8
    }

    private static func expandedHull(_ coordinates: [CampusCoordinate]) -> [CampusCoordinate] {
        let points = Array(Set(coordinates)).sorted { $0.longitude == $1.longitude ? $0.latitude < $1.latitude : $0.longitude < $1.longitude }
        guard points.count >= 3 else { return points }
        func cross(_ o: CampusCoordinate, _ a: CampusCoordinate, _ b: CampusCoordinate) -> Double {
            (a.longitude - o.longitude) * (b.latitude - o.latitude) - (a.latitude - o.latitude) * (b.longitude - o.longitude)
        }
        var lower: [CampusCoordinate] = [], upper: [CampusCoordinate] = []
        for point in points {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower.last!, point) <= 0 { lower.removeLast() }
            lower.append(point)
        }
        for point in points.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper.last!, point) <= 0 { upper.removeLast() }
            upper.append(point)
        }
        let hull = Array(lower.dropLast() + upper.dropLast())
        let lng = hull.map(\.longitude).reduce(0, +) / Double(hull.count)
        let lat = hull.map(\.latitude).reduce(0, +) / Double(hull.count)
        return hull.map { CampusCoordinate(latitude: lat + ($0.latitude - lat) * 1.04, longitude: lng + ($0.longitude - lng) * 1.04) }
    }
}

/// Immutable, bundled campus geometry. No API key or network request is needed.
final class CampusStore: @unchecked Sendable {
    static let shared = CampusStore()

    let buildings: [CampusBuilding]
    let paths: [CampusPath]
    let boundary: [[CampusCoordinate]]
    let mapGeometry: CampusMapGeometry
    let loadingError: String?

    init(bundle: Bundle = .main) {
        do {
            let buildingFile: BuildingFile = try Self.read("konkuk_buildings_full_coordinates", bundle: bundle)
            let pathFile: PathFile = try Self.read("konkuk_path_coordinate", bundle: bundle)
            let boundaryFile: BoundaryFile = try Self.read("konkuk_campus_boundary", bundle: bundle)

            buildings = buildingFile.buildings.map { building in
                CampusBuilding(
                    id: building.id,
                    name: building.name,
                    levels: max(1, building.levels),
                    undergroundLevels: max(0, building.undergroundLevels),
                    rings: building.coordinate.map(Self.coordinates)
                )
            }.sorted { $0.id < $1.id }
            paths = pathFile.paths.compactMap { path in
                let coordinates = Self.coordinates(path.coordinate)
                guard coordinates.count > 1 else { return nil }
                return CampusPath(coordinates: coordinates, highway: path.highway ?? "footway", isClosed: path.closed ?? false)
            }
            boundary = boundaryFile.features.first?.geometry.coordinates.map(Self.coordinates) ?? []
            loadingError = nil
        } catch {
            buildings = []
            paths = []
            boundary = []
            loadingError = "캠퍼스 지도 데이터를 불러오지 못했어요. 앱에 Campus 리소스가 포함되어 있는지 확인해 주세요."
        }
        mapGeometry = CampusMapGeometry(boundary: boundary, buildings: buildings, paths: paths)
    }

    func building(named name: String?) -> CampusBuilding? {
        guard let name else { return nil }
        return buildings.first { $0.name == name }
    }

    static func floorLabel(_ floor: Int) -> String {
        floor < 0 ? "지하 \(-floor)층" : "\(floor)층"
    }

    /// Ray casting excludes polygon holes and includes the campus perimeter.
    func contains(_ coordinate: CampusCoordinate) -> Bool {
        guard let outer = boundary.first else { return false }
        return Self.contains(coordinate, ring: outer)
            && !boundary.dropFirst().contains { Self.contains(coordinate, ring: $0) }
    }

    /// Same meter-based boundary tolerance as Android GeoUtils.
    func containsOrNearBoundary(_ coordinate: CampusCoordinate, toleranceMeters: Double = 8) -> Bool {
        contains(coordinate) || Self.distanceToRingMeters(coordinate, ring: boundary.first ?? []) <= toleranceMeters
    }

    static func distanceToRingMeters(_ point: CampusCoordinate, ring: [CampusCoordinate]) -> Double {
        guard ring.count >= 2 else { return .infinity }
        let latScale = 111_320.0
        let lngScale = latScale * cos(point.latitude * .pi / 180)
        let px = point.longitude * lngScale, py = point.latitude * latScale
        var previous = ring.last!
        var result = Double.infinity
        for current in ring {
            let ax = previous.longitude * lngScale, ay = previous.latitude * latScale
            let dx = current.longitude * lngScale - ax, dy = current.latitude * latScale - ay
            let length = dx * dx + dy * dy
            let t = length <= 1e-9 ? 0 : min(1, max(0, ((px - ax) * dx + (py - ay) * dy) / length))
            result = min(result, hypot(px - ax - t * dx, py - ay - t * dy))
            previous = current
        }
        return result
    }

    static func contains(_ point: CampusCoordinate, ring: [CampusCoordinate]) -> Bool {
        guard ring.count >= 3 else { return false }
        var inside = false
        var previous = ring[ring.count - 1]
        for current in ring {
            let dx = current.longitude - previous.longitude
            let dy = current.latitude - previous.latitude
            let cross = (point.longitude - previous.longitude) * dy - (point.latitude - previous.latitude) * dx
            if abs(cross) < 1e-13,
               point.longitude >= min(current.longitude, previous.longitude) - 1e-10,
               point.longitude <= max(current.longitude, previous.longitude) + 1e-10,
               point.latitude >= min(current.latitude, previous.latitude) - 1e-10,
               point.latitude <= max(current.latitude, previous.latitude) + 1e-10 {
                return true
            }
            if (current.latitude > point.latitude) != (previous.latitude > point.latitude) {
                let longitude = dx * (point.latitude - previous.latitude) / dy + previous.longitude
                if point.longitude < longitude { inside.toggle() }
            }
            previous = current
        }
        return inside
    }

    private static func coordinates(_ pairs: [[Double]]) -> [CampusCoordinate] {
        pairs.compactMap { pair in
            guard pair.count >= 2 else { return nil }
            return CampusCoordinate(latitude: pair[1], longitude: pair[0])
        }
    }

    private static func read<T: Decodable>(_ name: String, bundle: Bundle) throws -> T {
        guard let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "Campus")
            ?? bundle.url(forResource: name, withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }
}

private struct BuildingFile: Decodable {
    let buildings: [BuildingRecord]
}

private struct BuildingRecord: Decodable {
    let id: Int
    let name: String
    let levels: Int
    let undergroundLevels: Int
    let coordinate: [[[Double]]]

    enum CodingKeys: String, CodingKey {
        case id, name, coordinate
        case levels = "building:levels"
        case undergroundLevels = "building:levels:underground"
    }
}

private struct PathFile: Decodable {
    let paths: [PathRecord]
}

private struct PathRecord: Decodable {
    let coordinate: [[Double]]
    let highway: String?
    let closed: Bool?
}

private struct BoundaryFile: Decodable {
    let features: [BoundaryFeature]
}

private struct BoundaryFeature: Decodable {
    let geometry: BoundaryGeometry
}

private struct BoundaryGeometry: Decodable {
    let coordinates: [[[Double]]]
}
