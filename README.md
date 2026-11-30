# 찾을건대 iOS

현재 `finders-android` 화면을 기준으로 다시 작성한 SwiftUI 프로젝트입니다. 기존 Android와 서버 소스는 수정하지 않았고 모든 iOS 작업은 이 폴더에 있습니다.

## 실행

1. `Finders.xcodeproj`를 Xcode에서 엽니다.
2. Scheme **Finders**, 설치된 iPhone Simulator를 선택하고 ⌘R로 실행합니다.
3. 로그인 아이디에 **admin**, 비밀번호에 **aaaa1234**를 입력합니다. `@konkuk.ac.kr`은 입력란 오른쪽에 고정되며 요청 시 한 번만 붙습니다.

실제 로그인 계정은 `admin@konkuk.ac.kr`입니다. 이 계정은 iOS 전용 로컬 DB의 일반 사용자 계정입니다. 관리자 서버 권한을 추가한 것은 아닙니다.

터미널에서는 시뮬레이터를 부팅한 뒤 아래 스크립트로 빌드·설치·실행할 수 있습니다. 선택한 시뮬레이터가 여러 개이거나 아직 부팅하지 않았다면 설치된 기기의 UDID를 전달하세요. `Simulator.app`을 직접 여는 과정은 필요하지 않습니다.

```bash
cd finders-ios
bash Scripts/run-simulator.sh
# 또는: bash Scripts/run-simulator.sh <SIMULATOR_UDID>
# 기기 목록: DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun simctl list devices available
```

시뮬레이터 실행 빌드는 Xcode의 기본 서명을 유지해야 합니다. `CODE_SIGNING_ALLOWED=NO`를 지정하면 로그인 API는 성공해도 Keychain 저장이 `-34018` 오류로 실패할 수 있습니다. 기본 서명으로 다시 빌드한 현재 앱은 **iPhone 18 Pro / iOS 27.0 Simulator에서 `admin` 계정 로그인과 Keychain 저장을 확인**했습니다. Swift 소스 컴파일 경고도 없었습니다.

서버는 `http://localhost:18081`에서 실행합니다. Docker Desktop을 켠 뒤 필요하면 다음 명령으로 재시작하세요.

```bash
cd finders-ios/Backend
./scripts/start.sh
```

앱의 기본 API 주소는 `Finders/Services/APIClient.swift`의 `defaultBaseURL`입니다. 앱 화면에 별도의 개발 서버 설정·예시 로그인·디자인 미리보기 메뉴를 넣지 않았습니다.

## Android 원본 반영

- 초기 화면: **습득물 게시판**(캠퍼스 지도와 목록). 분실물 게시판은 목록 우상단의 필터 버튼으로 분류별로 볼 수 있습니다. 분실물·습득물·마이페이지 상단 바는 가운데에 화면 이름을 두고, 왼쪽에 마이페이지(마이페이지에서는 습득물 게시판) 버튼, 오른쪽에 알림함 종과 검색을 둡니다. 알림함의 삭제는 서버 API가 없어 기기에만 기록됩니다. 하단 탭 바는 시스템 탭 바라서 iOS 26 이상에서 리퀴드 글래스로 표시됩니다.
- 하단 탭: **분실물 / 습득물 / 채팅 / 마이페이지**.
- 분실물 예방 알림(iOS 전용): 마이페이지에서 건물과 방문 판단 기준을 정하면, 그 건물에 머문 뒤 떠날 때 소지품 알림을 기기에서 직접 보냅니다. 비 올 때만 받는 물건은 건물에 들어갈 때와 나올 때 WeatherKit으로 캠퍼스 날씨를 확인해, 둘 중 한 번이라도 비가 왔으면 떠날 때 알립니다. 위치와 설정은 기기 밖으로 나가지 않습니다.
- 로그인: 글자 로고(`img_finders_wordmark`, 너비 230pt), 아이디 + 고정 도메인, 비밀번호, 로그인, 회원가입. 2026-11-23부터 학교 캐릭터 이미지는 쓰지 않습니다.
- 회원가입: 이름 → 비밀번호 → 학교 이메일 → 인증번호 → 완료.
- 게시판: 녹색 상단바, 원본 분실/습득·미해결/해결됨 배지, 오른쪽 58pt 사진, 날짜·제목·종류, 우측 하단 + 버튼. 2026-11-08부터 `습득` 배지는 하늘색 배경·파란 글씨(`FinderTheme.sky`/`blue`)이고 `분실`은 기존 핑크입니다(목록·상세 공통). 채팅 목록·채팅방 아바타도 같은 짝을 씁니다: 습득물 방은 하늘색 원에 파란 체크, 분실물 방은 핑크 원에 핑크 돋보기, 게시글 없는 이전 방은 회색 말풍선.
- 검색: Android와 동일한 별도 검색 화면. 신규 카테고리 칩이나 홈 화면은 제거했습니다.
- 등록·상세·댓글·채팅·마이페이지: Kotlin 화면의 표시 순서, 문구, 색, 여백, 크기를 기준으로 이식했습니다.
- 뒤로가기·채팅·가입완료 PNG 3개와 Pretendard OTF 5개는 원본 파일을 그대로 복사했습니다(Pretendard는 SIL Open Font License 1.1, 저작권·라이선스 표기는 글꼴 파일 안에 들어 있습니다). 앱 아이콘과 로그인 로고는 2026-11-23에 학교 캐릭터를 빼고 "찾을건대" 글자만 남긴 이미지로 바꿨습니다(아이콘은 기존 배경 녹색 `#104828` 단색, 로그인 로고는 같은 녹색 글자·투명 배경). 캠퍼스 지도에는 OpenStreetMap 출처 표기(`© OpenStreetMap`, 저작권 페이지 링크)가 항상 보입니다.
- 초기 버전에서 추가한 슬로건·안내 카드·새로운 홈·마케팅 문구를 제거했습니다.

지도는 `konkuk_buildings_full_coordinates.json`, `konkuk_campus_boundary.json`, `konkuk_path_coordinate.json`을 **원본과 바이트 단위로 동일하게** 사용합니다. `CampusMapCanvas.kt`의 좌표 변환, 건물·길·경계 렌더링, 확대 범위(0.75~3배), `− / + / 배율` 버튼, 색, 라벨 표시 기준과 핀·경로를 옮겼습니다. 새로운 지도 서비스로 대체하지 않았습니다.

## 서버 기능 및 제한

기존 REST API·사진 multipart·Keychain·토큰 갱신·STOMP 채팅 연결을 유지합니다. 게시글과 댓글 CRUD, 해결 처리, 추천 매칭, 프로필 및 채팅은 실제 로컬 서버를 사용합니다.

- 요청 계정은 정상 회원가입 API로 생성했고 로그인 응답을 확인했습니다. `Backend/scripts/seed.py --local-login-only`로 중복 없이 준비할 수 있습니다.
- SMTP가 설정되어 있지 않아 로컬 신규 이메일 발송은 사용할 수 없습니다. 준비된 계정으로 로그인하세요.
- 공개 게시판은 서버가 미해결 게시물만 반환합니다. 해결된 본인 글은 내 게시물에서 확인합니다.
- 신고·차단은 서버 PR #52(2026-11-02)의 실제 API를 호출합니다. 게시글 상세 더보기 메뉴에서 신고 사유 5가지(`POST /api/v1/reports`)와 작성자 차단(`POST /api/v1/users/{userId}/block`)을 보내고, 성공 응답 뒤에만 완료 안내를 띄웁니다. 차단 후에는 서버가 그 작성자의 글을 목록·상세에서 숨기고 채팅을 막으므로 상세 화면을 닫고 게시판을 다시 불러옵니다. 차단 해제는 마이페이지 → **차단한 사용자**에서 합니다(2026-11-10, `GET /api/v1/users/me/blocks`·`DELETE /api/v1/users/{userId}/block`). 서버 차단 목록에는 회원 ID만 있어서 이름은 차단하는 순간 기기에 저장해 두고 보여 주며(`BlockedUserNames`), 다른 기기에서 차단했거나 이전 빌드에서 차단한 사용자는 `사용자 #ID`로 표시됩니다. 관리자 페이지는 Android(PR #8)와 같이 `role == "ADMIN"`(또는 `admin == true`)인 계정에만 보이며, 2026-11-09부터 서버 PR #59의 실제 관리자 API(`/api/v1/admin/**`)를 씁니다. 대시보드(미처리 신고·회원·게시글 수), 신고 목록(상태 필터·페이지)과 상세·처리(신고 반려/게시글 삭제/사용자 이용 제한, 메모 선택), 회원 검색과 이용 제한·해제, 게시글 관리(해결 글 포함, 삭제), 관리자 작업 이력(`GET /api/v1/admin/audit-logs`, 2026-11-10)까지 구현했습니다. 로컬 Backend의 ADMIN 계정은 `Backend/README.md`를 참고하세요(`finders.admin` / `finders-admin-2026`, 운영 계정 아님).
- 채팅방 상단의 제목이나 게시글 종류 아이콘을 누르면 그 게시글로 이동하고, `⋯` 메뉴에서 상대를 차단할 수 있습니다(`POST /api/v1/users/{userId}/block`).
- 채팅방 나가기는 `DELETE /api/v1/chat/rooms/{roomId}/membership`을 호출합니다. 채팅 목록에서 방을 밀거나 채팅방의 더보기 메뉴에서 실행하며, 내 목록에서만 숨겨지고 새 메시지가 오면 다시 나타납니다.
- 알림함과 알림 설정은 서버 PR #61(2026-11-10)의 `GET /api/v1/notifications`, `PATCH /api/v1/notifications/{id}/read`, `PATCH /api/v1/notifications/read-all`, `GET·PATCH /api/v1/users/me/notification-settings`를 호출합니다. 이 API는 서버가 `FINDERS_NOTIFICATIONS_ENABLED=true`로 실행될 때만 존재하므로, 없는 서버에서는 화면에 미지원 안내만 표시합니다. 알림함은 분실물·습득물·마이페이지 상단 바의 돋보기 왼쪽 종 아이콘으로 엽니다. 마이페이지는 상단에 이름과 작성 게시물만 두고 나머지는 iOS 설정 앱 형태의 목록으로 정리했습니다.
- 비밀번호 재설정은 서버 PR #51·Android PR #8 흐름 그대로입니다. 로그인 화면의 "비밀번호를 잊으셨나요?" → 학교 이메일 → 인증번호(60초 재전송 제한, 429 `Retry-After` 반영) → 새 비밀번호(영문+숫자 6~72자) 순서이며 세 요청 모두 로그인 토큰 없이 보냅니다. 로컬 Backend는 SMTP가 없어 인증번호 메일은 오지 않으므로 화면 흐름과 입력 검증까지만 확인할 수 있습니다.
- 푸시 알림은 Android PR #7·#8과 같은 구조로 넣었습니다. Firebase SDK(SPM, `FirebaseMessaging`·`FirebaseInstallations`)를 연결하고, 메인 화면 첫 진입 때 알림 권한을 한 번 요청하며, 알림을 누르면 `type`/`roomId`/`postType`/`postId`로 채팅방 또는 게시글 상세를 엽니다(로그아웃 상태면 로그인 뒤 이동). 같은 채팅방·게시글 알림은 새 알림이 이전 것을 대체합니다. 서버 기기 등록(`PUT /api/v1/users/me/push-devices`, `{"platform":"IOS","installationId":FID}`)은 서버 PR #54(2026-11-04)가 IOS를 받게 되어 켜 두었습니다(`PushDeviceRegistrar.serverSyncEnabled = true`). 서버는 Admin SDK `setFid`로 기기를 지정하므로 앱은 Info.plist의 `FirebaseMessagingInstallationIdEnabled = YES`로 FCM에 **설치 ID(FID) 방식으로 등록**하고, FCM이 등록을 확인해 준 `messaging(_:didReceiveRegistration:)` 콜백의 FID만 서버에 보냅니다(2026-11-08 수정: 그 전에는 토큰 방식으로 등록한 뒤 단순 Installations ID를 보내 FCM이 `UNREGISTERED`로 답했고 서버가 기기 행을 지워 알림이 오지 않았습니다). Firebase 설정이 없는 빌드는 서버를 호출하지 않습니다. 서버는 iOS에 APNs alert(제목·본문·기본 사운드)와 `type`/`roomId` data를 함께 보냅니다. 앱 아이콘 배지는 채팅 탭 배지와 같은 서버 미읽음 합계(`ChatUnreadStore`)를 따르며, 앱이 켜진 상태에서 알림이 오면 배너와 함께 채팅 탭·아이콘 배지와 열려 있는 채팅 목록을 바로 갱신합니다. 앱이 꺼져 있는 동안의 아이콘 숫자는 서버가 `aps.badge`로 보내야 하며, 이 서버 변경(2026-11-08, 받는 사람 전체 미읽음 수)은 아직 서버 저장소에 반영 요청 전입니다.
  - Firebase 프로젝트 `findku-bd2dc`의 iOS 앱(번들 ID `kr.ac.konkuk.finders.app`) 설정 파일 `Finders/Resources/GoogleService-Info.plist`가 저장소에 포함되어 있고 프로젝트 생성 시 번들에 들어갑니다. 파일이 없으면 Firebase를 초기화하지 않고 나머지 기능은 그대로 동작합니다. 번들 ID는 2026-11-07에 `kr.ac.konkuk.finders.ios`에서 바꿨습니다(이전 ID는 다른 Apple 팀이 보유해 등록 불가).
  - 실기기 수신에는 유료 Apple Developer 팀의 Push Notifications capability와 APNs 키가 필요하며, 프로젝트는 기본으로 푸시 엔타이틀먼트를 포함해 생성됩니다(없는 팀은 `FINDERS_PUSH_ENTITLEMENTS=0`). 절차는 `Documentation/DEPLOYMENT_KR.md` 10절. 시뮬레이터에서는 `xcrun simctl push <UDID> kr.ac.konkuk.finders.app payload.json`으로 수신과 화면 이동을 확인할 수 있습니다.
- 채팅 읽음 처리는 Android PR #7과 같이 상대가 보낸 마지막 메시지만 읽음으로 보내고, 이미 보낸 위치 이하로는 다시 보내지 않으며, 실패 시 1초·2초 간격으로 최대 3회 재시도합니다. 재접속 시 `GET /chat/rooms/{id}/read`로 놓친 읽음 위치를 맞춥니다.
- 채팅은 서버 PR #49·Android PR #6(2026-10-27) 계약을 따르고, 서버 PR #56(2026-11-06)의 상대 이름·미읽음 개수·방 단건 조회를 반영했습니다(제목 없는 방은 상대 이름, 목록·채팅 탭 배지, 푸시 딥링크는 단건 조회). 게시물 상세에서 채팅을 시작하면 게시물별 방이 만들어지고, 목록에는 게시물 제목·마지막 메시지·시각이, 내 메시지 옆에는 읽음/안읽음이 표시됩니다. 로컬 Backend DB에는 `finders-server-api/deploy/sql/20261024-post-chat.sql`을 적용했습니다.
- Release 빌드는 Android와 같은 운영 서버 `https://finders.hyungyu.dev`를 사용하고(`APIClient.swift`의 `#if DEBUG`), `Info-Release.plist`에는 localhost HTTP 예외가 없습니다. 배포 절차: `Documentation/DEPLOYMENT_KR.md`.
- 채팅방은 키보드가 올라올 때 메시지 목록을 키보드 위로 올리고, 키보드 애니메이션이 끝난 뒤 한 번 더 최신 메시지로 스크롤합니다(2026-11-09: 긴 대화에서 최신 메시지가 키보드에 가려지던 문제 수정).
- OS의 사진 선택기·키보드·권한 UI는 iOS 시스템 UI입니다. Android 픽셀 스크린샷과의 완전 동일성을 보장하지 않습니다.

서버 상세 안내: [Backend/README.md](Backend/README.md). 기능과 화면 출처: [Documentation/FEATURE_PARITY.md](Documentation/FEATURE_PARITY.md).

## 개발 명령

```bash
cd finders-ios
bash Scripts/build.sh                  # 실기기 대상 컴파일 확인용, 서명 없음
bash Scripts/run-simulator.sh          # 시뮬레이터 빌드·설치·실행, 기본 서명 유지
bash Tests/run-contract-tests.sh        # 모델·API·STOMP 계약 검증
bash Tests/run-integration-smoke.sh     # localhost 실제 서버 검증
python3 Scripts/generate_project.py     # Swift/리소스 추가 후 프로젝트 갱신
xcrun simctl push <UDID> kr.ac.konkuk.finders.app payload.json              # 시뮬레이터에 푸시 주입(aps.alert + type/roomId 등)
xcrun simctl launch <UDID> kr.ac.konkuk.finders.app -FindersNotificationTarget CHAT:3   # Debug 빌드: 알림 탭과 같은 화면 이동(CHAT:방ID, COMMENT:FOUND:글ID, MATCH:LOST:글ID)
```

`Finders.xcodeproj`는 생성기가 만든 파일이며 Firebase SDK를 Swift Package(`firebase-ios-sdk` 13.x)로 참조합니다. 처음 빌드할 때 Xcode가 패키지를 내려받으므로 네트워크가 필요하고 몇 분이 걸립니다.

실행 산출물은 `.build/`, 서버 런타임 파일은 `Backend/.runtime/`입니다. 서버 중지는 `Backend/scripts/stop.sh`이며 데이터는 유지됩니다. 실물 iPhone 연결·Docker 네트워크 안내는 Backend 문서를 참고하세요.

## 회원 탈퇴 (2026-11-18)

- 정지 계정도 로그인에서 이메일·비밀번호 검증 후 탈퇴할 수 있습니다. 서버가 HTTP 403의 `data`에 `suspended: true`와 `withdrawalToken`을 반환하면 정지 안내 → 탈퇴 확인 → 완료를 표시합니다. 일반 로그인 실패는 기존 오류 표시를 유지합니다.
- 임시 토큰은 메모리에만 보관하며 로그인 상태나 Keychain에 저장하지 않습니다. `DELETE /api/v1/auth/withdraw`에서만 명시적으로 사용하고, 취소·새 로그인·서버 변경·실패·완료 때 폐기합니다. 만료 시 다시 로그인하여 본인 확인합니다. 일반 API 호출이나 토큰 재발급에는 쓰지 않습니다.
- 일반 회원의 마이페이지 탈퇴도 유지합니다. 푸시 해제는 서버의 탈퇴 트랜잭션에 맡겨 별도 기기 해제 요청이 탈퇴를 지연하지 않게 합니다. 탈퇴 성공 후 진행 중인 기기 동기화와 로컬 세션을 정리합니다. 실패 시 일반 로그인 자격은 유지합니다.
- 탈퇴 확인 문구는 게시글·댓글 삭제, 채팅·신고 기록 보존, 같은 이메일 재가입 가능 정책을 안내합니다. 재가입은 새로운 회원 ID를 생성하며 이전 계정 복원이 아닙니다.
- 서버의 회원 ID 기반 JWT 변경이 배포되면 기존 사용자는 다시 로그인해야 합니다. iOS는 토큰을 그대로 전달하므로 별도의 JWT 생성·해석 변경은 필요하지 않습니다.
- 검증: `bash Tests/run-contract-tests.sh`에서 정지 응답·전용 토큰의 요청 범위·일반 토큰 미저장·취소·실패·환경 전환·동일 이메일의 새 계정 로그인·일반 탈퇴 회귀를 검증합니다. 실제 정지 계정으로 팝업과 서버 데이터 삭제까지 확인하는 수동 검증은 별도로 필요합니다.
