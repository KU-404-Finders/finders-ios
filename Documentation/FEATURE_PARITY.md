# Android → iOS 기능 이전 현황

기준: 2026-10-08의 `finders-android`, `finders-server-api`, `finders-ios`. `finders-android-develop`와 `finders-server-api-main`은 기준으로 사용하지 않았습니다. 기존 Android의 화면과 서버 계약을 확인하고 SwiftUI·URLSession으로 새 클라이언트를 구성했습니다. 이후 요청에 따라 처음 제안한 별도 디자인 대신 Android의 화면 구성·문구·색상·폰트·원본 이미지에 맞춰 재구성했습니다. Kotlin 코드를 그대로 실행하는 방식은 아닙니다.

아래의 **구현**은 소스와 API 연결이 존재한다는 뜻입니다. 현재 Android 재현 버전은 iPhone 18 Pro / iOS 27.0 Simulator에서 요청 계정 로그인과 Keychain 저장을 확인했습니다. 첫 디자인의 서버 설정·홈·미리보기는 제거했습니다. 사진 선택·키보드·전체 사용자 흐름 검증과 픽셀 단위 동일성은 별도 확인이 필요합니다. 서버 검증을 iOS UI 검증으로 간주하지 않습니다.

## 로컬 로그인

`admin@konkuk.ac.kr` / `aaaa1234`로 iOS 전용 서버에 로그인할 수 있습니다. 기존 가입 API와 로컬 Redis의 임시 인증 코드를 사용해 생성했고 실제 로그인·프로필 조회와 재실행의 동일 ID를 확인했습니다. 서버 역할은 `USER`입니다. Android의 관리자 메뉴 자체도 `showAdminMenu = true`와 로컬 샘플 신고 데이터를 사용하므로 새 서버 권한을 만들지 않았습니다.

## 기능 비교

| 기능 | 현재 Android의 실제 구현 | iOS 이전 상태 | 서버·검증 관련 사항 |
| --- | --- | --- | --- |
| 로그인 / 세션 | 이메일·비밀번호 로그인, 토큰 저장과 재발급 | 원본 로그인 화면·이메일 아이디 + 고정 학교 도메인·비밀번호 보기·Keychain 저장·세션 복원·만료 전 REST 토큰 갱신 구현 | 실제 데모 계정 로그인·프로필 응답 확인. 서버의 만료 JWT 응답은 403이므로 401 재시도만으로 처리하지 않음 |
| 건국대 이메일 회원가입 | 이메일 전송 API → 인증 코드 포함 가입 API, 이름·비밀번호 입력 화면 | 원본 이름·비밀번호·이메일·코드·가입 완료 단계와 API 연결 구현 | 학교 메일 도메인/이름/비밀번호 규칙을 기존 서버가 검사. 로컬 Docker에는 SMTP가 없어 실제 이메일 발송은 사용할 수 없음 |
| 시작 화면 / 주요 이동 | 로그인 후 습득물 캠퍼스맵, 분실물·습득물·채팅·마이페이지 4개 탭 | 동일 시작 화면·탭 순서·탭 문구·선택 표시 구현 | 첫 디자인의 별도 홈 화면 제거. Android `MainNavGraph.kt`, `AppBottomBar.kt` 기준 |
| 목록 / 검색 / 종류 | 서버 목록 조회 후 클라이언트에서 검색 | 분실·습득 개별 목록, 상단 검색 아이콘과 별도 검색 화면 구현. 첫 디자인의 종류 칩 제거 | 별도 서버 검색 API는 없음. 목록에 담긴 제목·종류·위치 정보 등을 검색. 기존 Android 종류와 실험 데이터의 별칭을 호환 |
| 게시글 완료 상태 | 상세에서 `SEARCHING` → `RETURNED`, 내 글에 완료 글 포함 | 미해결/해결됨 표시 및 작성자 해결 완료 처리 구현 | 공개 목록 API는 `SEARCHING`만 반환함. 공개 목록에서 완료 글 전체를 내려받는 API는 없음 |
| 캠퍼스 지도 | 번들 JSON 기반 캠퍼스 경계·건물·길 표시 및 위치 선택 | SwiftUI Canvas 오프라인 지도 구현 | 기존 건물·경계·길 데이터를 재사용. 건물 목록, 확대·이동, 캠퍼스 경계 검사 포함. 외부 지도 API 키 불필요 |
| 건물별 습득물 | 건물명으로 습득 목록 API 조회 | 지도에서 건물 선택 후 목록 조회 구현 | `GET /found-items?buildingName=...` 재사용. 서버의 실외 귀속 건물 계산 유지 |
| 분실·습득 등록 | 제목·종류·내용·사진·위치를 multipart로 등록 | PhotosPicker, 입력 검증, 업로드, 저장 중 상태 구현 | 분실 사진 선택 사항, 습득 사진 필수. 서버 JPEG/PNG/WEBP 및 최대 10MB 규칙 유지 |
| 위치 입력 | 습득 1곳, 분실 실내 최대 3곳·실외 경로 최대 10점 | 실내 건물·층 및 지도 기반 야외 위치/경로 입력 구현 | 건물별 허용 층, 0층 제외, 캠퍼스 안의 좌표를 검사. 분실 위치 목록은 사용자가 추가한 지점만 전송 |
| 상세 / 수정 / 삭제 | 상세 조회, 작성자 수정·삭제, 사진 교체 | 상세·작성자 메뉴·수정 화면·확인 대화상자 구현 | 기존 `GET/PATCH/DELETE /{type}-items/{id}` 재사용. 권한은 서버가 최종 검사 |
| 댓글 | 목록·등록·수정·삭제 API 연결 | 댓글 CRUD와 작성자 메뉴 구현 | 서버 `authorUserId` 기준. 댓글 서버 검증 실패를 사용자에게 표시 |
| 추천 매칭 | 비동기 추천 상태 및 점수 표시 | 계산 중·완료·실패 구분, 제한된 재조회, 추천 상세 이동 구현 | 실제 GLiNER2 텍스트 속성 + DINOv2 이미지 + 위치 계산. 데모 한 쌍에서 양방향 `COMPLETED` 확인 |
| 유사도 표시 설정 | `DisplayPreferences`에 기기 로컬 설정, 기본 숨김 | 프로필의 로컬 토글과 상세 화면 점수 표시 연결 구현(기본 숨김) | 점수는 서버 응답을 사용. 점수 공개 여부를 서버 계정 정보로 저장하는 API는 없음 |
| 프로필 / 내 글 | 사용자 정보, 내 분실·습득 글, 개수 표시 | 프로필·등록 개수·내 글 목록 및 상세 이동 화면 구현 | 내 글 목록 응답의 `{count, items}` 계약을 그대로 사용. 공개 목록과 달리 완료 글도 조회 가능 |
| 채팅 생성 / 목록 / 내역 / 전송 | 작성자와 방 생성, REST 내역, STOMP 메시지 전송·수신 | 목록·대화 화면, REST·STOMP, 재연결·전송 확인·실패 상태 구현 | 실제 두 계정 사이 WebSocket 전송과 REST 내역 저장 확인 |
| 채팅 읽음 / 게시물별 방 / 목록 미리보기 | Android PR #6(2026-10-27 병합): 읽음 처리 API·읽음 토픽 구독, 내 메시지에 `읽음`/`안읽음` 표시, 목록 제목은 `postTitle`, 미리보기는 `lastMessage`, 시각은 `lastMessageAt ?: createdAt` | 동일하게 구현. 방 생성 시 게시물 종류·ID를 함께 보내 게시물별 방을 만들고, 목록은 게시물 제목·마지막 메시지·기기 시간대 HH:mm을 표시 | 서버 PR #49(2026-10-27 병합) 계약. 이전 방은 `postTitle`이 null이라 `채팅방 #ID`로 표시. 채팅 시각은 UTC이므로 iOS는 기기 시간대로 변환(Android는 UTC 시각을 그대로 표시) |
| 로그아웃 / 회원 탈퇴 | 실제 로그아웃·회원 탈퇴 API와 확인 창 | 프로필 확인 창·API 호출·로컬 자격 증명 제거 구현 | 탈퇴는 기존 서버 동작을 따르며 확인 후 호출하도록 구성 |
| 개발 서버 설정 / 미리보기 | Android Retrofit 기본 서버 설정 | Android에 없는 서버 설정·디자인 미리보기·데모 로그인 버튼 UI 제거 | 기본 API 주소는 `http://localhost:18081`. 서비스 계층의 서버별 Keychain 구분 유지. 네트워크 실패를 예시 데이터로 대체하지 않음 |
| 게시글 신고 / 사용자 차단 | 상세 상단 `⋮` 메뉴 → 신고 사유 5개 선택 다이얼로그 / 차단 확인 다이얼로그 → `println`만 실행하고 "신고 완료"/"차단 완료" 창 표시 | 2026-10-28 동일하게 구현(`ItemDetailView.swift`). 타인 글에서만 메뉴 표시, 사유 선택 전에는 신고하기 비활성 | Android와 똑같이 서버 호출 없음. App Store 심사(UGC 가이드라인 1.2) 전에 실제 API 연동이 필요함 — `DEPLOYMENT_KR.md` 8절 |
| 관리자 신고 관리 | `showAdminMenu = true`로 모든 사용자에게 카드 표시, 관리 메뉴 → 신고 목록(샘플 3건) → 상세에서 반려/삭제/이용 제한을 메모리 상태로만 처리 | 2026-10-28 동일하게 구현(`AdminViews.swift`, `AdminReportStore`). 앱 재시작 시 샘플로 복원 | Android와 같은 샘플 데이터이며 서버 API·관리자 권한 없음. 제출 전 숨김 여부 결정 필요 |

채팅 목록은 Android 원본처럼 `채팅방 #{ID}`, `참여자 {ID} · {ID}`, `채팅방을 열어 메시지를 확인하세요.`를 표시합니다. API가 제공하지 않는 상대방 이름이나 최근 메시지를 만들지 않았습니다.

## 원본 디자인과 자산

- 로그인 로고: Android `res/drawable/img_lost_and_found_ku.png`를 수정 없이 iOS Asset Catalog의 동일 이름으로 복사했습니다. 원본 크기는 499×512, 로그인 표시 영역은 300×300입니다.
- 가입 완료·뒤로가기·채팅 이미지: `img_complete_signup_mark.png`, `img_left_arrow.png`, `img_chat.png` 원본을 동일 이름으로 재사용합니다.
- 폰트: Android `ui/theme/Type.kt`에서 실제 사용하는 Pretendard Light / Regular / Medium / SemiBold / Bold의 OTF 파일을 `Finders/Resources/Fonts`로 그대로 복사하고 `UIAppFonts`에 등록했습니다. PostScript 이름은 `Pretendard-Light` 등 원본 그대로입니다.
- 색상·형태: 로그인 버튼과 입력 포커스는 원본 `#4A6741`, 메인 상단/탭은 `#1B6425`, 탭 선택 영역은 `#E7F3E9`를 기준으로 합니다. `Color.kt`의 사용하지 않는 보라색 템플릿 팔레트를 새 디자인 기준으로 삼지 않았습니다.
- 화면 문구: Android 화면·ViewModel·`NetworkErrorMessage.kt`를 기준으로 옮겼습니다. 클라이언트에서 추가로 검사하는 입력 제한은 원본 Android가 받는 기존 서버 DTO 검증 문구를 사용합니다. 완료 상태는 `미해결` / `해결됨`, 위치 구분은 `외부` / `내부`, 지하층은 `B1층` 형식입니다.
- 지도: 기존 Android 캠퍼스 건물·경계·길 JSON을 재사용합니다. Android UI 구조를 SwiftUI로 구현했으며 Android Compose와 iOS의 네이티브 렌더러가 동일한 것은 아닙니다. 스크린샷의 픽셀 단위 일치를 검증했다고 주장하지 않습니다.

## 기존 기능의 범위에서 특히 구분한 점

- **검색은 현재 받은 목록을 대상으로 합니다.** 별도의 서버 검색 인덱스, 제목·본문 전체 검색 API를 새로 구현하지 않았습니다.
- **추천 점수는 반환 가능성에 대한 확률이 아닙니다.** 위치·텍스트·이미지 기반 유사도이며, 반환하지 않은 항목이나 계산 실패를 높은 점수로 대체하지 않습니다.
- **캠퍼스 지도는 오프라인 데이터입니다.** 실시간 길찾기·GPS 추적·지도 공급자의 실시간 장소 검색은 포함하지 않습니다.
- **채팅은 기존 텍스트 채팅 계약을 사용합니다.** 사진 전송·음성·APNs 푸시 알림을 새로 구현한 것은 아닙니다.
- **사진은 게시글당 한 장입니다.** 촬영 전용 카메라 화면이나 여러 장의 사진 첨부를 새로 추가하지 않았습니다.
- **로컬 데모 계정은 운영 계정이 아닙니다.** 전용 Redis에 임시 코드를 넣은 뒤 기존 가입 API로 생성했으며 서버 인증 우회 코드는 추가하지 않았습니다.

## 검증한 범위

- 전용 Docker의 Spring Boot / PostgreSQL / Redis / AI 컨테이너가 모두 healthy.
- 데모 분실·습득 게시글 각 3개, 사진 6장, 원래 데모 사용자 2명, 채팅방 1개 생성. 요청 로그인 계정 `admin@konkuk.ac.kr` / `aaaa1234`(이름 관리자, 일반 USER)를 별도로 추가했습니다. 기본 메시지 외에 Swift 연동 검증 메시지도 대화 내역에 남아 있습니다.
- 프로필·목록·상세·사진·양방향 매칭·인증 STOMP 연결 실제 API 확인.
- 데모 6개의 `text_status`, `image_status` 모두 `READY`.
- 올바른 서명을 가진 만료 ACCESS JWT가 `GET /users/me`에서 실제 HTTP 403으로 거부됨을 확인하고, iOS REST의 사전 토큰 갱신에 반영.
- 전용 서버의 JVM 시간대를 `Asia/Seoul`로 맞춰 timezone 없는 게시글 `LocalDateTime`과 iOS 표시 기준을 일치시킴. 채팅의 `Instant`는 UTC 오프셋을 포함하므로 별도로 파싱.
- 동일 Swift 모델·APIClient·ChatClient를 사용하는 macOS 실행형 통합 테스트에서 실제 로그인·프로필·목록·상세·내 글·매칭·양쪽 게시글 multipart 등록/수정·댓글 CRUD·완료 처리·삭제·URLSession STOMP 전송 및 읽음 확인 통과. 테스트용 게시글/댓글은 정리했습니다. 이는 Simulator UI 실행과 별개입니다.
- Xcode의 iPhoneOS 대상 전체 앱 컴파일 확인(코드 서명 제외), iPhoneSimulator 대상 기본 서명 빌드 성공. Swift 소스 컴파일 경고 없음.
- iPhone 18 Pro / iOS 27.0 Simulator에서 현재 Android 재현 UI 설치·실행 및 `admin@konkuk.ac.kr` 로그인·Keychain 저장 성공. 시뮬레이터 실행 빌드에서는 `CODE_SIGNING_ALLOWED=NO`를 사용하지 않음. `Scripts/run-simulator.sh`가 기본 서명을 유지한 빌드·설치·실행을 제공.
- 같은 시뮬레이터에서 분실·습득 목록, 지도 확대·배율 초기화·일감호 선택 필터·전체보기, 프로필의 요청 계정 표시, 채팅 목록, 게시글 상세와 추천, 작성 폼과 위치 선택 화면을 확인했습니다. 앱 프로세스를 종료하고 재실행한 뒤 로그인 복원 및 습득물 캠퍼스맵 진입도 확인했습니다.
- 기존 서버 소스와 Android 코드는 수정하지 않음. 새 클라이언트·개발 서버 설정은 `finders-ios` 안에만 작성.

## 2026-10-28 추가 검증

- 서버 `main` 712dde9(PR #49)로 빌드한 JAR와 `deploy/sql/20261024-post-chat.sql`을 적용한 iOS 전용 Backend에서 계약 테스트·통합 테스트(로그인·목록·상세·내 글·매칭·분실/습득 multipart 등록·수정·댓글 CRUD·완료 처리·STOMP 전송·읽음) 통과.
- iPhone 18 Pro / iOS 27.0 Simulator에서 로그인 → 타인 게시글 상세 `⋮` → 게시글 신고(사유 선택 → 신고 완료) → 사용자 차단(차단 완료) → 마이페이지 → 관리자 페이지(미처리 2건) → 신고 관리 → 신고 상세 → 게시글 삭제 처리(처리 완료 표시) 확인.
- 같은 시뮬레이터에서 게시글 상세 채팅 아이콘 → 게시물별 방 생성(DB `post_type=FOUND, post_id=3, post_title=게시글 제목`) → 메시지 전송 → `12:03 안읽음` → 상대 계정이 API로 읽음 처리 → 실시간으로 `읽음`(녹색) 전환 → 채팅 목록에 게시글 제목·마지막 메시지·기기 시간대 시각 표시와 최신 활동순 정렬 확인.
- Release 구성 시뮬레이터 빌드 성공. 번들의 Info.plist에 ATS 예외·로컬 네트워크 문구 없음, `ITSAppUsesNonExemptEncryption=false`, `PrivacyInfo.xcprivacy` 포함, 바이너리에 `https://finders.hyungyu.dev` 포함 확인.
- 실기기 서명, TestFlight 업로드, App Store 심사는 이번에 수행하지 않았습니다. 절차는 `DEPLOYMENT_KR.md`.

## 사용자 실행으로 확인할 항목

실행 중인 Simulator에서 사진 선택부터 게시글 등록까지의 전체 UI 흐름, 긴 글·작은 화면·큰 글자, 키보드와 하단 버튼, 지도 드래그와 실내 층 선택, 네트워크 단절과 채팅 재접속을 추가 확인할 수 있습니다. 현재 실제 기기 서명, App Store 배포, APNs, 운영 SMTP 연결은 이번 이전 범위에 포함되지 않았습니다.

## 비교 근거

- Android API: `finders-android/app/src/main/java/com/ku/lostandfound/network/`의 Auth/Signup/FoundItem/LostItem/User/Chat 서비스.
- Android 화면: `ui/post/screen/PostWriteScreen.kt`, `PostDetailScreen.kt`, `ui/profile/screen/ProfileScreen.kt`, `ui/search/screen/SearchScreen.kt`.
- 신고 미연동 근거: `PostDetailScreen.kt`의 신고 콜백에 `나중에 여기서 신고 API 호출` 주석 및 `println`.
- 관리자 샘플 근거: `ui/navigation/MainNavGraph.kt`의 `mutableStateOf(sampleAdminReports)` 및 `ui/admin/screen/AdminReportListScreen.kt`의 정적 목록.
- 서버 계약: `finders-server-api/finder-app/src/main/java/com/finders/app/`의 controller, `finder-common` 요청·응답 DTO.
- iOS: `Finders/Services/APIClient.swift`, `ChatClient.swift`, `KeychainTokenStore.swift`, `Finders/Models/FinderModels.swift`, `Finders/Views/`, `Finders/Campus/`.
- 재실행 가능한 검사: `Tests/run-contract-tests.sh`, `Tests/run-integration-smoke.sh`(Swift 계약 및 실제 로컬 API 연동), `Backend/scripts/verify.py`(서버 상태·HTTP 데이터).
- 서버 실행 증거: `Backend/.runtime/verification.json`, `Backend/.runtime/seed-result.json`.
