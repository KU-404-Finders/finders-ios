import Foundation

/// Explicitly selected preview data. Never used as a fallback for network failures.
enum DemoContent {
    static let user = UserProfile(id: -1, email: "preview@konkuk.ac.kr", name: "건국이", foundItemCount: 0, lostItemCount: 0)
    static let items: [FinderItem] = [
        FinderItem(id: -101, type: .found, title: "도서관에서 에어팟을 주웠어요", kind: "전자기기",
            content: "상허기념도서관 2층 열람실 창가에서 발견했어요. 흰색 케이스에 작은 스티커가 붙어 있어요. 특징을 알려 주시면 전달해 드릴게요.",
            createdAt: time(hoursAgo: 1), userId: -2, userName: "도움을 주는 학우", buildingName: "상허기념도서관", floor: 2,
            associatedBuildingNames: ["상허기념도서관"]),
        FinderItem(id: -102, type: .lost, title: "갈색 반지갑을 찾고 있어요", kind: "지갑/카드",
            content: "학생회관에서 수업을 듣고 나오면서 잃어버렸어요. 안에 학생증과 교통카드가 들어 있어요. 보신 분은 댓글 부탁드려요.",
            createdAt: time(hoursAgo: 2), userId: -3, userName: "지갑 찾는 학우",
            indoorSpots: [IndoorSpot(buildingName: "학생회관", floor: 1)]),
        FinderItem(id: -103, type: .found, title: "공학관 앞 검은 우산 보관 중", kind: "우산",
            content: "공학관 1층 입구에서 검은 장우산을 발견했어요. 손잡이에 이니셜이 있어요. 주인에게 돌아갔으면 좋겠어요.",
            createdAt: time(hoursAgo: 3), userId: -4, userName: "우산 지킴이", buildingName: "공학관", floor: 1,
            associatedBuildingNames: ["공학관"]),
        FinderItem(id: -104, type: .lost, title: "호수 산책길에서 학생증 분실", kind: "지갑/카드",
            content: "일감호 주변을 산책하고 학생증을 잃어버린 걸 알았어요. 연두색 카드 홀더에 들어 있습니다.",
            createdAt: time(hoursAgo: 5), userId: -5, userName: "산책하던 학우",
            latitude: 37.5403, longitude: 127.0767,
            outdoorPoints: [OutdoorPoint(latitude: 37.5403, longitude: 127.0767)]),
        FinderItem(id: -105, type: .found, title: "파란 에코백, 주인을 찾았어요", kind: "가방/파우치",
            content: "댓글과 채팅 덕분에 무사히 주인에게 전달했어요. 함께 찾아 주신 분들 고맙습니다.",
            itemStatus: .returned, createdAt: time(hoursAgo: 18), userId: -6, userName: "마음 따뜻한 학우",
            buildingName: "경영관", floor: 1, associatedBuildingNames: ["경영관"]),
        FinderItem(id: -106, type: .found, title: "인문학관에서 발견한 책 한 권", kind: "책/문구/서류",
            content: "강의실 책상 서랍에 책이 남아 있었어요. 제목과 이름을 알려 주시면 찾아 드릴게요.",
            createdAt: time(hoursAgo: 22), userId: -7, userName: "책 읽는 학우", buildingName: "인문학관", floor: 3,
            associatedBuildingNames: ["인문학관"])
    ]
    private static func time(hoursAgo: Int) -> String {
        ISO8601DateFormatter().string(from: Date().addingTimeInterval(-Double(hoursAgo * 3600)))
    }
}
