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

- 초기 화면: **습득물 캠퍼스맵**.
- 하단 탭: **분실물 / 습득물 / 채팅 / 마이페이지**.
- 로그인: 원본 300pt 로고, 아이디 + 고정 도메인, 비밀번호, 로그인, 회원가입.
- 회원가입: 이름 → 비밀번호 → 학교 이메일 → 인증번호 → 완료.
- 게시판: 녹색 상단바, 원본 분실/습득·미해결/해결됨 배지, 오른쪽 58pt 사진, 날짜·제목·종류, 우측 하단 + 버튼.
- 검색: Android와 동일한 별도 검색 화면. 신규 카테고리 칩이나 홈 화면은 제거했습니다.
- 등록·상세·댓글·채팅·마이페이지: Kotlin 화면의 표시 순서, 문구, 색, 여백, 크기를 기준으로 이식했습니다.
- 로고·뒤로가기·채팅·가입완료 PNG 4개와 Pretendard OTF 5개는 원본 파일을 그대로 복사했습니다. 앱 아이콘은 원본 Android 런처 이미지를 Xcode 규격인 1024px로 크기만 맞췄습니다.
- 초기 버전에서 추가한 슬로건·안내 카드·새로운 홈·마케팅 문구를 제거했습니다.

지도는 `konkuk_buildings_full_coordinates.json`, `konkuk_campus_boundary.json`, `konkuk_path_coordinate.json`을 **원본과 바이트 단위로 동일하게** 사용합니다. `CampusMapCanvas.kt`의 좌표 변환, 건물·길·경계 렌더링, 확대 범위(0.75~3배), `− / + / 배율` 버튼, 색, 라벨 표시 기준과 핀·경로를 옮겼습니다. 새로운 지도 서비스로 대체하지 않았습니다.

## 서버 기능 및 제한

기존 REST API·사진 multipart·Keychain·토큰 갱신·STOMP 채팅 연결을 유지합니다. 게시글과 댓글 CRUD, 해결 처리, 추천 매칭, 프로필 및 채팅은 실제 로컬 서버를 사용합니다.

- 요청 계정은 정상 회원가입 API로 생성했고 로그인 응답을 확인했습니다. `Backend/scripts/seed.py --local-login-only`로 중복 없이 준비할 수 있습니다.
- SMTP가 설정되어 있지 않아 로컬 신규 이메일 발송은 사용할 수 없습니다. 준비된 계정으로 로그인하세요.
- 공개 게시판은 서버가 미해결 게시물만 반환합니다. 해결된 본인 글은 내 게시물에서 확인합니다.
- Android의 신고/차단/관리자 처리는 실제 API 없는 샘플 동작이며, iOS도 2026-10-28부터 Android와 동일하게 재현합니다(신고·차단 다이얼로그와 완료 안내, 샘플 신고 3건의 관리자 페이지). 서버 호출은 없습니다. App Store 제출 전 처리 방향은 `Documentation/DEPLOYMENT_KR.md` 8절을 참고하세요.
- 채팅은 서버 PR #49·Android PR #6(2026-10-27) 계약을 따릅니다. 게시물 상세에서 채팅을 시작하면 게시물별 방이 만들어지고, 목록에는 게시물 제목·마지막 메시지·시각이, 내 메시지 옆에는 읽음/안읽음이 표시됩니다. 로컬 Backend DB에는 `finders-server-api/deploy/sql/20261024-post-chat.sql`을 적용했습니다.
- Release 빌드는 Android와 같은 운영 서버 `https://finders.hyungyu.dev`를 사용하고(`APIClient.swift`의 `#if DEBUG`), `Info-Release.plist`에는 localhost HTTP 예외가 없습니다. 배포 절차: `Documentation/DEPLOYMENT_KR.md`.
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
```

실행 산출물은 `.build/`, 서버 런타임 파일은 `Backend/.runtime/`입니다. 서버 중지는 `Backend/scripts/stop.sh`이며 데이터는 유지됩니다. 실물 iPhone 연결·Docker 네트워크 안내는 Backend 문서를 참고하세요.
