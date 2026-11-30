# Android → iOS 기능 이전 현황

기준: 2026-10-08의 `finders-android`, `finders-server-api`, `finders-ios`. `finders-android-develop`와 `finders-server-api-main`은 기준으로 사용하지 않았습니다. 기존 Android의 화면과 서버 계약을 확인하고 SwiftUI·URLSession으로 새 클라이언트를 구성했습니다. 이후 요청에 따라 처음 제안한 별도 디자인 대신 Android의 화면 구성·문구·색상·폰트·원본 이미지에 맞춰 재구성했습니다. Kotlin 코드를 그대로 실행하는 방식은 아닙니다.

아래의 **구현**은 소스와 API 연결이 존재한다는 뜻입니다. 현재 Android 재현 버전은 iPhone 18 Pro / iOS 27.0 Simulator에서 요청 계정 로그인과 Keychain 저장을 확인했습니다. 첫 디자인의 서버 설정·홈·미리보기는 제거했습니다. 사진 선택·키보드·전체 사용자 흐름 검증과 픽셀 단위 동일성은 별도 확인이 필요합니다. 서버 검증을 iOS UI 검증으로 간주하지 않습니다.

## 로컬 로그인

`admin@konkuk.ac.kr` / `aaaa1234`로 iOS 전용 서버에 로그인할 수 있습니다(일반 USER). 2026-11-09부터 로컬 ADMIN 계정 `finders.admin@konkuk.ac.kr`도 있습니다(`Backend/README.md`). 기존 가입 API와 로컬 Redis의 임시 인증 코드를 사용해 생성했고 실제 로그인·프로필 조회와 재실행의 동일 ID를 확인했습니다. 서버 역할은 `USER`입니다. Android의 관리자 메뉴 자체도 `showAdminMenu = true`와 로컬 샘플 신고 데이터를 사용하므로 새 서버 권한을 만들지 않았습니다.

## 기능 비교

| 기능 | 현재 Android의 실제 구현 | iOS 이전 상태 | 서버·검증 관련 사항 |
| --- | --- | --- | --- |
| 로그인 / 세션 | 이메일·비밀번호 로그인, 토큰 저장과 재발급 | 원본 로그인 화면·이메일 아이디 + 고정 학교 도메인·비밀번호 보기·Keychain 저장·세션 복원·만료 전 REST 토큰 갱신 구현 | 실제 데모 계정 로그인·프로필 응답 확인. 서버의 만료 JWT 응답은 403이므로 401 재시도만으로 처리하지 않음 |
| 건국대 이메일 회원가입 | 이메일 전송 API → 인증 코드 포함 가입 API, 이름·비밀번호 입력 화면 | 원본 이름·비밀번호·이메일·코드·가입 완료 단계와 API 연결 구현 | 학교 메일 도메인/이름/비밀번호 규칙을 기존 서버가 검사. 로컬 Docker에는 SMTP가 없어 실제 이메일 발송은 사용할 수 없음 |
| 시작 화면 / 주요 이동 | 로그인 후 습득물 캠퍼스맵, 분실물·습득물·채팅·마이페이지 4개 탭 | 동일 시작 화면·탭 순서·탭 문구·선택 표시 구현 | 첫 디자인의 별도 홈 화면 제거. Android `MainNavGraph.kt`, `AppBottomBar.kt` 기준 |
| 상단 바 | 초록 바 가운데 제목(`습득물 캠퍼스맵`·`분실물 게시판`·`마이페이지`), 왼쪽 마이페이지/홈 아이콘, 오른쪽 검색 | 2026-11-10 가운데 제목은 `분실물 게시판`·`습득물 게시판`·`마이페이지`(`FinderTopBarTitle`). 왼쪽은 게시판에서 마이페이지 버튼, 마이페이지에서 습득물 게시판으로 가는 홈 버튼. 오른쪽에 알림함 종(`InboxBellLink`)과 검색. 아이콘 뒤 반투명 원 없음. 습득물 화면의 이름은 `습득물 게시판` | 사용자 요청으로 iOS만 변경 |
| 분실물 분류 필터 | 분실물 게시판 상단에 `전체 분실물 게시물` 제목, 필터 없음 | 2026-11-10 머리줄 왼쪽은 `전체 분실물`(습득물 게시판은 `전체 습득물`, 건물 선택 시 `{건물} 습득물`), 오른쪽에 `필터` 버튼, 아래에 구분선. 두 게시판 카드에서는 항상 같은 값인 `미해결` 뱃지를 뺌(검색 결과에는 유지). 메뉴에서 전체 또는 작성 화면의 9개 분류를 고르면 그 분류만 표시(`ItemCategory.matches`, 자유 입력 분류는 `canonical`로 묶고 나머지는 기타) | 사용자 요청으로 iOS만 추가. 서버 조회는 그대로이고 받은 목록을 앱에서 거름 |
| 채팅방 나가기 | 화면 없음(2026-11-10 기준, 서버 API만 존재) | 2026-11-10 채팅 목록에서 방을 왼쪽으로 밀어 `나가기`, 채팅방 우상단 `⋯` → `채팅방 나가기`. 확인 창 뒤 `DELETE /api/v1/chat/rooms/{roomId}/membership` 호출, 목록에서 제거 | iOS 선행 구현. 내 목록에서만 숨겨지고 대화는 보존되며, 상대가 새 메시지를 보내면 다시 나타남(서버 docs/chat-stomp.md) |
| 채팅방에서 차단·게시글 이동 | 채팅방 화면에 차단 메뉴와 게시글 이동 없음(2026-11-11 기준) | 2026-11-11 채팅방 `⋯` 메뉴에 `게시글 보기`·`사용자 차단`·`채팅방 나가기`. 상단 제목이나 오른쪽 게시글 종류 아이콘을 누르면 그 게시글 상세로 이동(게시글 상세에서 들어온 방이면 뒤로 가기). 차단은 `POST /api/v1/users/{userId}/block`에 상대 회원 ID를 보내고 방을 닫음 | iOS 선행 구현. 차단하면 서버가 양쪽 목록에서 방을 숨기고 메시지 전송을 거절. 게시글이 삭제됐으면 안내만 표시 |
| 게시글 사진 크게 보기 | 상세 화면의 사진은 고정 크기로만 표시 | 2026-11-11 사진을 누르면 화면 전체에 크게 표시(`PhotoViewer`), 다시 누르거나 닫기 버튼으로 축소. 두 손가락으로 4배까지 확대 | 사용자 요청으로 iOS만 추가 |
| 하단 탭 바 | 흰 배경의 고정 바, 선택 탭에 연두색 캡슐 | 2026-11-10 시스템 `TabView` 탭 바. iOS 26 이상에서는 떠 있는 리퀴드 글래스 바로 그려지고 내용이 그 아래로 스크롤됨. 탭 순서·문구·채팅 미읽음 배지는 동일 | 사용자 요청으로 iOS만 변경. iOS 17~18에서는 기본 탭 바 모양 |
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
| 채팅 읽음 / 게시물별 방 / 목록 미리보기 | Android PR #6(2026-10-27 병합): 읽음 처리 API·읽음 토픽 구독, 내 메시지에 `읽음`/`안읽음` 표시, 목록 제목은 `postTitle`, 미리보기는 `lastMessage`, 시각은 `lastMessageAt ?: createdAt` | 동일하게 구현. 방 생성 시 게시물 종류·ID를 함께 보내 게시물별 방을 만들고, 목록은 게시물 제목·마지막 메시지·기기 시간대 HH:mm을 표시 | 서버 PR #49(2026-10-27 병합) 계약. 이전 방은 `postTitle`이 null이라 상대 이름(`otherUserName`)으로 표시. 채팅 시각은 UTC이므로 iOS는 기기 시간대로 변환(Android는 UTC 시각을 그대로 표시) |
| 로그아웃 / 회원 탈퇴 | 실제 로그아웃·회원 탈퇴 API와 확인 창 | 프로필 확인 창·API 호출·로컬 자격 증명 제거 구현 | 탈퇴는 기존 서버 동작을 따르며 확인 후 호출하도록 구성 |
| 개발 서버 설정 / 미리보기 | Android Retrofit 기본 서버 설정 | Android에 없는 서버 설정·디자인 미리보기·데모 로그인 버튼 UI 제거 | 기본 API 주소는 `http://localhost:18081`. 서비스 계층의 서버별 Keychain 구분 유지. 네트워크 실패를 예시 데이터로 대체하지 않음 |
| 게시글 신고 / 사용자 차단 | 상세 상단 `⋮` 메뉴 → 신고 사유 5개 선택 다이얼로그 / 차단 확인 다이얼로그. PR #8(2026-11-04)은 API 연동을 명시했으나 `PostDetailScreen.kt`의 콜백은 아직 `println`과 완료 창만 실행 | 2026-11-04 서버 API 연결(`ItemDetailView.swift`, `APIClient.report/block`). 사유는 서버 `ReportReason` 코드로 전송, 성공 응답 뒤에만 완료 창 표시, 차단 완료 시 상세를 닫고 게시판 재조회. 실패 메시지는 다이얼로그 안에 표시 | 서버 PR #52(2026-11-02): `POST /reports`, `POST/DELETE /users/{id}/block`, `GET /users/me/blocks`. 차단한 작성자의 글은 서버가 목록·상세(404)에서 숨기고 채팅을 403으로 막음. 운영 DB에는 `deploy/sql/20261027-reports-blocks.sql` 필요 |
| 관리자 신고 관리 | PR #8: `showAdminMenu = userViewModel.me?.role == "ADMIN"`. PR #9(2026-11-09)에서 샘플 데이터 제거, 빈 목록 | 2026-11-04 `UserProfile.isAdmin`(role 또는 PR #59의 `admin`)일 때만 카드 표시. 2026-11-09 `AdminViews.swift`를 서버 PR #59 `/api/v1/admin/**`에 연결: 대시보드, 신고 목록(RECEIVED/DISMISSED/ACTION_TAKEN 필터, `items`+`hasNext` 페이지), 신고 상세·처리(PATCH, 메모), 회원 검색·이용 제한(PATCH suspension), 게시글 관리(DELETE). 모델 `AdminModels.swift`, 계약 테스트 추가. 2026-11-10 관리자 작업 이력(`AdminAuditLogView`, `/admin/audit-logs`) 추가 — Android `fix/chat-ui-moderation-review`의 `AdminAuditLogScreen`과 같은 항목(동작·대상·메모·시각), 동작·대상은 한글 라벨 | iOS가 Android보다 앞섬(Android는 아직 API 미연결). 운영 DB에 `deploy/sql/20261102-admin.sql`과 `ADMIN_BOOTSTRAP_*`로 만든 관리자 계정이 있어야 함 |
| 차단 목록 / 차단 해제 | `ModerationApiService`에 `blockedUsers`·`unblock`만 있고 화면 없음(2026-11-10 기준) | 2026-11-10 마이페이지 → `차단한 사용자`(`BlockedUsersView`): 목록(50개 단위 페이지)·확인 후 해제. 이름은 차단 시 기기에 저장(`BlockedUserNames`), 없으면 `사용자 #ID` | 서버 `BlockResponse`가 `blockedUserId`·`createdAt`만 반환. 이름을 내려 주면 기기 저장 없이 표시 가능 |
| 알림함 / 알림 설정 | 화면·API 연결 없음(2026-11-10 기준, 서버 PR #61은 백엔드만 구현) | 2026-11-10 분실물·습득물·마이페이지 상단 바의 돋보기 왼쪽 종 아이콘(`InboxBellLink`, 미읽음 채팅방 수 배지) → `알림함`(`NotificationInboxView`): 채팅방별로 묶인 미읽음 행, 행을 누르면 읽음 처리 후 채팅방 이동, 밀어서 읽음·삭제, `모두 읽음`, `전체 삭제`, 커서 페이지. 서버에 삭제 API가 없어 삭제는 계정별로 기기에 기록(`InboxDeletions`)하고 목록에서 걸러냄. 2026-11-21 서버 PR #63의 댓글 알림 행(`type=COMMENT`, `postType`·`postId`·`commentId`)은 누르면 읽음 처리 후 해당 게시글 상세로 이동(삭제된 글이면 안내만 표시). 마이페이지 → `알림 설정`(`NotificationSettingsView`): 채팅·댓글·유사 게시글 알림 스위치와 유사도 기준만, 아이콘 없는 글자 행. 저장 버튼 없이 바뀐 필드만 PATCH | iOS 선행 구현. 서버가 `FINDERS_NOTIFICATIONS_ENABLED=true`일 때만 API가 존재하며, 꺼진 서버에서는 배지 없이 "지원하지 않습니다" 안내만 표시. 서버의 방해 금지 시간 설정은 화면에 두지 않음 |
| 분실물 예방 알림 | 없음 | 2026-11-18 마이페이지 → `분실물 예방 알림`(`LeaveReminderSettingsView`): 수업을 듣는 건물(최대 20곳)과 방문 판단 기준(5·10·15·30·60분)을 고르면, 그 시간 이상 머문 건물을 떠날 때 "소지품 챙기셨나요?" 로컬 알림을 보냄. 챙길 물건마다 `항상 받기`/`비 올 때 받기`/`받지 않기`. 비 여부는 **건물에 들어갈 때** WeatherKit으로 캠퍼스 중심 좌표의 현재 강수(또는 현재 시간대 강수 확률 50% 이상)를 조회해 기기에 적어 두고, 그 건물을 떠날 때 알림에 사용(나올 때 비가 그쳐 우산을 두고 오는 경우를 잡기 위함, 2026-11-21 변경). 2026-11-30부터는 들어갈 때 비가 오지 않았으면 나올 때 한 번 더 조회해, 둘 중 한 번이라도 비가 왔으면 비 올 때 물건을 알림에 넣음. 조회에 실패하면 비 올 때 물건은 빼고 알림. 감지 원은 건물 외곽선 범위의 중심에서 가장 먼 모서리까지의 거리 + 40m(최소 50m, 최대 250m; 2026-11-21에 최소 100m에서 낮춤 → 캠퍼스 건물은 54~124m). 건물 감지는 `LeaveReminderMonitor`(영역 감지가 가능하면 `CLLocationManager`, 아니면 `CLMonitor`). 설정·체류 기록은 기기에만 저장, 위치는 서버로 보내지 않음 | iOS만 추가, 서버 변경 없음. App ID에 WeatherKit 기능이 켜져 있어야 날씨가 조회됨(`Finders.entitlements`). 위치 권한 `항상`이어야 앱을 닫은 상태에서도 감지. iOS 27 시뮬레이터는 건물 감지 등록 자체가 실패해 실제 이탈 감지는 실기기에서만 확인 가능 — 시뮬레이터에서는 `-FindersLeaveReminderSimulate <건물ID> -FindersLeaveReminderDwellSeconds 5` 실행 인자로 알림 경로를 확인 |
| 가입 시 약관 동의 | 없음(2026-11-21 기준) | 2026-11-21 회원가입 첫 화면에 `약관에 동의해주세요`: 전체 동의, [필수] 이용약관, [필수] 개인정보 처리방침(각각 `보기` 링크), 부적절한 게시글·괴롭힘 불허 안내. 둘 다 체크해야 `동의하고 계속하기`가 켜지고 그 뒤 이름 → 비밀번호 → 이메일 → 인증번호 순서. 마이페이지 `지원`에 `이용약관` 행 추가(`SupportLinks.terms`) | App Review 1.2 대응. 동의 여부는 서버에 저장하지 않고 가입 진행 조건으로만 사용 |
| 개인정보 처리방침·문의 | 없음 | 2026-11-18 마이페이지 `지원` 묶음에 개인정보 처리방침 링크와 문의하기(메일) 추가(`SupportLinks`). 2026-11-21 문의 메일 주소는 문의하기 행에서 빼고 마이페이지 맨 아래 버전 표시 위에 `이메일: …`로 표시 | App Review 5.1.1(i), 1.2, 1.5 대응 |
| 마이페이지 구성 | 프로필 카드, 작성 게시물 카드, 설정·관리자 카드가 세로로 나열 | 2026-11-10 상단에 이름·이메일과 `내가 작성한 게시물` 두 카드만 두고, 아래는 iOS 설정 앱 형태의 묶음 목록(알림 설정 / 표시 / 개인정보 보호 / 관리 / 로그아웃 / 탈퇴하기 / 앱 버전) | 항목이 늘어 카드 나열을 설정 목록으로 바꿈. 문구와 동작은 그대로 |
| 비밀번호 재설정 | PR #8: 로그인 화면 "비밀번호를 잊으셨나요?" → 이메일 → 인증번호(60초 재전송 제한) → 새 비밀번호·확인 → 로그인으로 복귀(`PasswordResetScreens.kt`, `PasswordResetViewModel.kt`) | 2026-11-04 동일 흐름 구현(`PasswordResetView.swift`, `PasswordResetRules`). 429 `Retry-After` 쿨다운, 필드별 오류(`errors` 맵), confirm 400/500/503 시 "처음부터 다시 진행" 안내 | 서버 PR #51: `POST /auth/password-reset/request|verify|confirm`, 토큰 없이 호출. 로컬 Backend는 SMTP가 없어 인증번호 메일 없음 |
| 푸시 알림 수신 / 딥링크 | PR #7·#8: FCM 수신 → 알림 채널 표시, 같은 방·게시글 알림 갱신, 탭 시 채팅방·게시글 상세 이동, 로그아웃 상태면 로그인 뒤 이동, Android 13 알림 권한 1회 요청(`FindersFirebaseMessagingService.kt`, `FindersNotificationHelper.kt`, `NotificationTarget.kt`, `MainActivity.kt`) | 2026-11-04 구현: Firebase SDK(SPM), `FindersAppDelegate.swift`(APNs 등록·alert 표시·data 메시지 → 로컬 알림), `NotificationTarget.swift`(동일 파싱 규칙·슬롯 태그), `NotificationRouter`·`MainTabView` 딥링크(채팅 탭+방, 게시판 탭+상세, 로그인 후 이동), 메인 첫 진입 시 권한 1회 요청. 2026-11-08: 알림 도착 시(`willPresent`·data 메시지) `ChatUnreadStore.notificationArrived()`로 채팅 탭 배지·열린 목록 갱신, 미읽음 합계를 앱 아이콘 배지(`setBadgeCount`)에 반영, 로그아웃 시 0 | 서버 PR #53(Android data 메시지)·PR #54(iOS: 같은 data + `aps.alert` 제목·본문·기본 사운드, `apns-push-type=alert`). 실수신에는 `GoogleService-Info.plist`, 유료 팀의 Push capability·APNs 키가 필요 — `DEPLOYMENT_KR.md` 10절 |
| 푸시 기기 등록 | PR #7·#8: `PushDeviceManager.kt`가 토큰을 저장하고 로그인 후 등록·로그아웃 전 해제. `SERVER_SYNC_ENABLED = false`, 요청 본문은 `fcmToken`(서버 계약은 `installationId`) | 2026-11-04 `PushDeviceRegistrar.swift`: Firebase 설치 ID를 저장, 로그인 후 등록·로그아웃/탈퇴 전 4초 제한 해제. 2026-11-08: `FirebaseMessagingInstallationIdEnabled = YES`로 FCM에 FID 방식 등록, `Messaging.register` → `messaging(_:didReceiveRegistration:)`가 준 FID만 서버에 전송(이전 버전이 저장한 단순 Installations ID는 폐기, `didUnregister` 시 로컬 삭제). 원인: 서버 `setFid` 발송에 FCM이 `UNREGISTERED`로 답해 기기 행이 삭제됨. 서버 계약대로 `{platform:"IOS", installationId}` 전송, `serverSyncEnabled = true` | 서버 PR #54가 `IOS`를 허용. 기존 DB에는 `deploy/sql/20261104-ios-push-platform.sql` 필요. Android는 서버 계약과 필드명이 달라(fcmToken) 켜기 전에 맞춰야 함 |
| 채팅 읽음 처리 보강 | PR #7: 화면이 보일 때만 읽음 전송, 상대가 보낸 마지막 메시지 기준, 확정 위치 이하 재전송 금지, 1초·2초 재시도 3회, 재접속 시 읽음 상태 재조회, 읽음이 된 메시지는 되돌리지 않음 | 2026-11-04 `ChatClient.swift`에 동일 규칙 적용. 화면을 벗어나면 연결을 끊으므로 가시성 조건은 연결 생명주기로 대신함 | 서버 `GET/PATCH /chat/rooms/{id}/read` 계약 그대로 |

채팅 목록·채팅방의 아바타와 종류 칩은 2026-11-08부터 게시물 종류별 색입니다(습득물: 하늘색 배경·파란 체크, 분실물: 핑크 배경·핑크 돋보기, 이전 일반 방: 회색 말풍선). 게시판·상세의 `습득` 배지도 같은 하늘색·파란 글씨로 바꿨고 Android 원본(녹색)과 의도적으로 다릅니다. 채팅 목록 제목은 게시물 제목이고, 제목이 없는 이전 방은 서버 PR #56(2026-11-06)의 `otherUserName`(상대 이름)을 씁니다. 둘 다 없을 때만 `채팅방 #{ID}`입니다. 같은 응답의 `unreadMessageCount`로 방별 배지와 채팅 탭 배지를 표시하고, 푸시 딥링크는 `GET /api/v1/chat/rooms/{roomId}` 단건 조회로 방을 엽니다. Android(develop)는 2026-11-07 기준 아직 이 필드를 쓰지 않습니다.

채팅 푸시의 수신자 확인(서버 PR #67, 2026-11-28): FCM data의 `recipientUserId`를 로그인 토큰의 `user_id`와 비교합니다. 앱이 켜져 있을 때는 로그아웃 상태이거나 ID가 다르면 알림을 띄우지 않고, 그런 알림을 눌러도 채팅방을 열지 않습니다. 앱이 백그라운드이거나 종료된 상태에서는 iOS가 앱 코드 없이 APNs 알림을 표시하므로 도착 순간에는 막을 수 없고, 앱이 다시 앞으로 나올 때와 로그인·로그아웃 때 다른 계정 앞으로 온 알림을 알림 센터에서 지웁니다. `recipientUserId`가 없는 댓글·유사 게시글 푸시는 비교하지 않습니다.

## 원본 디자인과 자산

- 로그인 로고: 2026-11-23부터 iOS는 글자 로고 `img_finders_wordmark.png`(927×240, 투명 배경)를 너비 230pt로 표시합니다. Android `res/drawable/img_lost_and_found_ku.png`(학교 캐릭터 포함)는 사용 허락을 받지 않아 iOS 번들에서 뺐고, 앱 아이콘도 캐릭터 없는 글자 아이콘으로 바꿨습니다.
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

## 2026-11-04 추가 검증

- 서버 `main` 7425218(PR #51~#54)로 빌드한 JAR와 `deploy/sql/20261104-ios-push-platform.sql`을 적용한 iOS 전용 Backend에서 통합 테스트 통과: IOS 푸시 기기 등록(중복 등록 포함)·해제, 신고(중복 시 첫 접수 반환, `/reports/me` 포함), 차단 시 목록·상세(404) 숨김과 해제 후 복구, 비밀번호 재설정 요청 수락·잘못된 코드 거부. 계약 테스트(알림 대상 파싱, 신고 사유 코드, 재설정 입력 규칙, 기기 등록 요청 본문, 429 `Retry-After`, 필드 오류) 통과.
- Firebase SDK 13.x(SPM) 포함 시뮬레이터 빌드 성공(`ONLY_ACTIVE_ARCH=YES`로 패키지 아키텍처 불일치 해결). `GoogleService-Info.plist`가 없어 Firebase는 초기화되지 않으며 나머지 기능은 그대로 동작.
- iPhone 18 Pro / iOS 27.0 Simulator: 로그인 화면 "비밀번호를 잊으셨나요?" → 이메일 → 인증번호 단계(재전송 60초 카운트다운) → 잘못된 코드에 서버 메시지 표시. 로그인 후 첫 메인 화면에서 알림 권한 요청 → 허용. `xcrun simctl push`로 보낸 서버 형식 payload(`aps.alert` + `type=CHAT`, `roomId`)가 포그라운드 배너와 알림 센터에 표시됨. `-FindersNotificationTarget CHAT:3`로 실행 시 해당 채팅방이, `COMMENT:FOUND:1`로 실행 시 습득물 상세가 바로 열림(알림 탭과 같은 경로). 상세 `⋮` → 게시글 신고(허위 정보) → 서버 접수 후 "신고 완료", `/reports/me`에 기록 확인. `⋮` → 사용자 차단 → "차단 완료" → 확인 시 상세가 닫히고 게시판에서 해당 작성자의 글이 사라짐(검증 후 API로 차단 해제).
- 시뮬레이터 알림 배너·알림 센터 항목을 직접 탭하는 조작은 시뮬레이터 입력 지연으로 안정적으로 재현하지 못해 Debug 실행 인자로 같은 경로를 확인했다. 실기기 APNs 수신, 서버 → Firebase → 기기 발송, Android 기기와의 동시 발송은 미검증.

## 사용자 실행으로 확인할 항목

실행 중인 Simulator에서 사진 선택부터 게시글 등록까지의 전체 UI 흐름, 긴 글·작은 화면·큰 글자, 키보드와 하단 버튼, 지도 드래그와 실내 층 선택, 네트워크 단절과 채팅 재접속을 추가 확인할 수 있습니다. 현재 실제 기기 서명, App Store 배포, APNs, 운영 SMTP 연결은 이번 이전 범위에 포함되지 않았습니다.

## 비교 근거

- Android API: `finders-android/app/src/main/java/com/ku/lostandfound/network/`의 Auth/Signup/FoundItem/LostItem/User/Chat 서비스.
- Android 화면: `ui/post/screen/PostWriteScreen.kt`, `PostDetailScreen.kt`, `ui/profile/screen/ProfileScreen.kt`, `ui/search/screen/SearchScreen.kt`.
- Android 신고 콜백 현황 근거: `PostDetailScreen.kt`의 신고 콜백에 `나중에 여기서 신고 API 호출` 주석 및 `println`(2026-11-04 develop 1244a7d 기준에도 동일).
- 알림·기기 등록 근거: `notification/` 패키지 4개 파일, `MainActivity.kt`, `network/PushDeviceApiService.kt`; 서버 `docs/push-notifications.md`, `docs/report-block.md`, `docs/android-password-reset.md`.
- 관리자 샘플 근거: `ui/navigation/MainNavGraph.kt`의 `mutableStateOf(sampleAdminReports)` 및 `ui/admin/screen/AdminReportListScreen.kt`의 정적 목록.
- 서버 계약: `finders-server-api/finder-app/src/main/java/com/finders/app/`의 controller, `finder-common` 요청·응답 DTO.
- iOS: `Finders/Services/APIClient.swift`, `ChatClient.swift`, `KeychainTokenStore.swift`, `Finders/Models/FinderModels.swift`, `Finders/Views/`, `Finders/Campus/`.
- 재실행 가능한 검사: `Tests/run-contract-tests.sh`, `Tests/run-integration-smoke.sh`(Swift 계약 및 실제 로컬 API 연동), `Backend/scripts/verify.py`(서버 상태·HTTP 데이터).
- 서버 실행 증거: `Backend/.runtime/verification.json`, `Backend/.runtime/seed-result.json`.
