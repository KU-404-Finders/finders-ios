# iOS 배포 안내 (실기기 → TestFlight → App Store)

iOS 개발 경험이 없는 사람을 기준으로 썼습니다. 순서대로 따라가면 됩니다. 2026-10-28 기준 Xcode 27.0으로 확인했습니다.

## 0. 현재 프로젝트가 이미 갖춘 것

| 항목 | 상태 |
| --- | --- |
| 서버 주소 | Debug 빌드는 `http://localhost:18081`(로컬 Docker), Release 빌드는 `https://finders.hyungyu.dev`(Android와 동일 운영 서버). `Finders/Services/APIClient.swift`의 `#if DEBUG` 분기 |
| Info.plist | Debug용 `Finders/Info.plist`(localhost HTTP 예외 포함), Release용 `Finders/Info-Release.plist`(예외 없음, 암호화 면제 선언 포함) |
| 프라이버시 매니페스트 | `Finders/Resources/PrivacyInfo.xcprivacy`. UserDefaults 사용 사유(CA92.1)와 수집 데이터(이메일·이름·사진·게시글) 선언 |
| 앱 아이콘·런치 화면 | `Assets.xcassets`에 1024px 아이콘과 런치 배경색 |
| 버전 | `MARKETING_VERSION = 1.0`, `CURRENT_PROJECT_VERSION = 1` (`Scripts/generate_project.py`) |
| 번들 ID | `kr.ac.konkuk.finders.app` (2026-11-07 변경: `kr.ac.konkuk.finders.ios`는 다른 Apple 팀이 보유해 등록 불가) |
| 기기 | iPhone + iPad(`TARGETED_DEVICE_FAMILY = "1,2"`), iOS 17.0 이상 |

프로젝트 파일(`Finders.xcodeproj`)은 `python3 Scripts/generate_project.py`가 매번 다시 만듭니다. Xcode 안에서 바꾼 설정은 다음 생성 때 사라지므로, **번들 ID·버전·팀 같은 값은 반드시 `Scripts/generate_project.py`에서 바꿉니다.**

## 1. 준비물

1. **Apple ID**. 실기기 테스트만 하려면 무료 Apple ID로 충분합니다(앱이 7일마다 만료되고 TestFlight 불가).
2. **Apple Developer Program**(연 $99, developer.apple.com/programs). TestFlight 배포와 App Store 출시에 필수입니다. 가입 승인까지 보통 1~2일 걸립니다.
3. **Xcode**가 설치된 Mac(이 컴퓨터에 27.0이 있습니다). 터미널에서 `xcodebuild`를 쓰려면 한 번만 실행합니다.

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

4. **번들 ID 결정**. 전 세계에서 유일해야 하고 한 번 올리면 바꿀 수 없습니다. 예: `dev.hyungyu.finders`. `Scripts/generate_project.py`의 `PRODUCT_BUNDLE_IDENTIFIER`와 `Scripts/run-simulator.sh` 맨 끝의 `simctl launch` 번들 ID 두 곳을 같은 값으로 바꾸고 프로젝트를 다시 생성합니다.

```bash
cd finders-ios
python3 Scripts/generate_project.py
```

## 2. Xcode에서 서명 설정

1. Xcode → Settings → Accounts → `+` → Apple ID 로그인.
2. `Finders.xcodeproj`를 열고 왼쪽 파일 목록 맨 위 **Finders**(파란 아이콘) 클릭 → 가운데 **TARGETS → Finders** → **Signing & Capabilities** 탭.
3. **Automatically manage signing** 체크, **Team**에서 본인(또는 팀) 선택. 빨간 오류가 사라지면 됩니다.
4. 팀을 고정하려면 `Scripts/generate_project.py`의 `CODE_SIGN_STYLE = Automatic;` 옆에 `DEVELOPMENT_TEAM = 팀ID;`를 추가합니다. 팀 ID는 developer.apple.com → Membership에서 확인합니다. 이렇게 해 두면 프로젝트를 다시 생성해도 설정이 유지됩니다.

## 3. 실제 iPhone에서 실행

1. iPhone에서 **설정 → 개인정보 보호 및 보안 → 개발자 모드** 켜기(재부팅 필요). iOS 16 이상은 이 메뉴가 Xcode에 한 번 연결된 뒤에야 나타납니다.
2. USB로 Mac에 연결하고 iPhone에서 "이 컴퓨터를 신뢰" 허용.
3. Xcode 상단 기기 선택에서 본인 iPhone 선택 → `⌘R`.
4. 처음 한 번 iPhone에서 **설정 → 일반 → VPN 및 기기 관리 → 개발자 앱 → 신뢰**.
5. 기본 Scheme은 Debug라 로컬 서버(`localhost:18081`)를 바라봅니다. 실기기는 Mac의 localhost에 접근할 수 없으므로 **운영 서버로 테스트하려면 Release 구성으로 실행**합니다: Xcode 메뉴 Product → Scheme → Edit Scheme → Run → Build Configuration → **Release**. 운영 서버(`finders.hyungyu.dev`)에는 로컬 데모 계정이 없으니 실제 건국대 이메일로 가입하거나 운영 계정으로 로그인해야 합니다.

## 4. 소스 저장소 올리기

`finders-ios`는 이미 로컬 Git 저장소이고 첫 커밋이 되어 있습니다. GitHub에 올리려면(팀 조직에 만들 경우):

```bash
gh repo create KU-404-Finders/finders-ios --private --source=. --push
```

`.gitignore`가 `.build/`, `Backend/.runtime/`(서버 JAR 96MB·DB 백업), Xcode 사용자 파일을 제외합니다. 서버 JAR, 모델, 비밀값은 올리지 않습니다.

## 5. App Store Connect에 앱 등록

1. appstoreconnect.apple.com → **나의 앱** → `+` → **신규 앱**.
2. 플랫폼 iOS, 이름 **찾을건대**(App Store에서 유일해야 함. 겹치면 "찾을건대 - 건국대 분실물" 같이), 기본 언어 한국어, 번들 ID는 1단계에서 정한 값(먼저 developer.apple.com → Identifiers에 등록해야 목록에 나옵니다), SKU는 임의 문자열(예: `finders-ios-1`).
3. **앱 정보 → 개인정보 보호 정책 URL**이 필수입니다. 아직 없다면 `experiments/finders-landing` 랜딩 페이지에 정책 페이지를 하나 추가해 그 주소를 넣습니다.

## 6. TestFlight로 팀원에게 배포

1. Xcode 상단 기기 선택을 **Any iOS Device (arm64)** 로 바꿉니다.
2. 메뉴 **Product → Archive**. 빌드가 끝나면 Organizer 창이 열립니다. (Archive는 자동으로 Release 구성을 씁니다. 운영 서버 주소가 들어갑니다.)
3. **Distribute App → App Store Connect → Upload** → 기본값으로 Next → Upload.
4. 10~30분 뒤 App Store Connect → 해당 앱 → **TestFlight** 탭에 빌드가 나타납니다. "규정 준수 누락" 경고는 `ITSAppUsesNonExemptEncryption = false`가 들어 있어 뜨지 않습니다.
5. **내부 테스팅**: 그룹을 만들고 App Store Connect 사용자(팀원 최대 100명)를 추가하면 심사 없이 바로 설치 링크가 갑니다. 팀원은 iPhone에 **TestFlight** 앱을 설치하고 초대 메일의 링크를 엽니다.
6. **외부 테스팅**(최대 1만 명, 이메일만 있으면 됨)은 첫 빌드에 한해 간단한 베타 심사(보통 하루 이내)를 거칩니다.

다시 올릴 때마다 `Scripts/generate_project.py`의 `CURRENT_PROJECT_VERSION`을 1씩 올려야 합니다(같은 번호는 업로드가 거부됨). 사용자에게 보이는 버전을 바꾸려면 `MARKETING_VERSION`을 올립니다.

터미널로 같은 작업을 하려면:

```bash
python3 Scripts/generate_project.py && xcodebuild -project Finders.xcodeproj -scheme Finders -configuration Release -destination 'generic/platform=iOS' -archivePath .build/Finders.xcarchive archive
```

```bash
xcodebuild -exportArchive -archivePath .build/Finders.xcarchive -exportOptionsPlist Scripts/ExportOptions.plist -exportPath .build/export -allowProvisioningUpdates
```

`Scripts/ExportOptions.plist`는 `method = app-store-connect`, `teamID = 팀ID`, `uploadSymbols = true` 세 키만 있으면 됩니다. 처음에는 Xcode GUI로 하는 쪽이 오류 메시지를 보기 쉽습니다.

## 7. App Store 심사 제출

App Store Connect → 앱 → **App Store** 탭 → 버전 1.0에서 아래를 채우고 **심사 제출**합니다.

- **스크린샷**: 6.9형 iPhone(iPhone 18 Pro Max 시뮬레이터로 찍으면 됨) 최소 1장. iPad를 지원하도록 설정되어 있으므로 13형 iPad 스크린샷도 필요합니다. iPad를 뺄 거면 `generate_project.py`의 `TARGETED_DEVICE_FAMILY`를 `"1"`로 바꿉니다.
- **설명, 키워드, 지원 URL, 개인정보 보호 정책 URL, 연령 등급**(설문에 답하면 자동 계산, 보통 4+).
- **앱 개인정보 보호**: 수집 데이터 설문. `PrivacyInfo.xcprivacy`와 같게 이메일·이름·사진·사용자 콘텐츠를 "앱 기능" 목적, 사용자 연결됨으로 답합니다.
- **심사 정보 → 로그인 정보**: 운영 서버에서 실제로 로그인되는 **테스트 계정의 이메일/비밀번호**를 반드시 넣습니다. 가입에 건국대 이메일 인증이 필요하므로 심사관은 직접 가입할 수 없습니다. 운영 DB에 심사용 계정을 미리 만들어 두세요.
- **빌드**: TestFlight에 올린 빌드를 선택.

심사는 보통 1~3일 걸립니다. 거절되면 Resolution Center에 사유가 오고, 수정 후 같은 버전으로 다시 제출할 수 있습니다.

## 8. 심사에서 걸릴 가능성이 높은 항목 (제출 전에 결정 필요)

이 앱은 사용자가 글·사진·채팅을 올리는 **사용자 생성 콘텐츠(UGC) 앱**이라 Apple 가이드라인 1.2가 적용됩니다.

1. **신고·차단은 2026-11-04부터 실제 서버 API(PR #52)를 호출합니다.** 운영 DB에 `deploy/sql/20261027-reports-blocks.sql`이 적용되어 있어야 합니다. 심사관이 신고·차단을 눌렀을 때 완료 안내가 뜨고 차단한 작성자의 글이 사라지는지 제출 전에 운영 서버로 확인하세요.
2. **"관리자 페이지"**는 Android와 같이 `role == "ADMIN"` 계정에만 보이도록 바꿨습니다. 서버 `/users/me`가 role을 보내지 않는 동안은 아무에게도 보이지 않으므로 심사에 노출되지 않습니다.
3. **회원 탈퇴(가이드라인 5.1.1(v))**: 서버 PR #64(2026-11-18)부터 글·댓글을 쓴 계정과 정지 계정도 탈퇴됩니다(게시글·댓글 삭제, 채팅·신고 기록은 탈퇴한 사용자로 보존). 운영 서버에 이 버전이 배포됐는지 제출 전에 확인하세요.
4. **개인정보 처리방침 링크와 문의처**는 2026-11-18 마이페이지 `지원` 묶음에 추가했습니다(`SupportLinks`). 이용약관 링크와 가입 전 동의 화면은 2026-11-21에 추가했습니다(`SupportLinks.terms`). 분실물 예방 알림이 위치 권한(`항상`)을 쓰므로 처리방침에 "기기 안에서만 위치를 사용하고 서버로 보내지 않는다"는 내용이 있어야 하고, 심사 메모에 이 기능을 켜는 방법을 적어야 합니다. WeatherKit은 App ID의 App Capabilities와 App Services 두 탭 모두에서 켜야 날씨가 조회됩니다.
5. **로그인 없이 볼 수 있는 화면이 없습니다.** 로그인 강제 자체는 허용되지만, 심사관이 쓸 테스트 계정이 반드시 있어야 합니다.

## 9. 운영 서버 쪽에서 확인할 것

- 이번에 병합된 서버 PR #49(게시물별 채팅)는 **기존 DB에 `deploy/sql/20261024-post-chat.sql`을 먼저 적용한 뒤 새 서버를 올려야** 합니다. 운영 서버(`finders.hyungyu.dev`)에 이 SQL이 적용되었는지 확인하세요. 적용 전이면 채팅방 생성이 실패합니다.
- Release 빌드는 HTTPS만 사용하므로 운영 서버 인증서가 유효해야 합니다(2026-10-28 확인: 정상).
- 채팅 WebSocket은 `wss://finders.hyungyu.dev/ws/chat`입니다. 서버의 `CHAT_ALLOWED_ORIGINS`는 Origin 헤더가 없는 네이티브 앱을 허용하므로 추가 설정은 없습니다.
- 신고·차단(PR #52)은 `deploy/sql/20261027-reports-blocks.sql`, 비밀번호 재설정(PR #51)은 운영 SMTP 설정이 있어야 동작합니다. 채팅 푸시(PR #53·#54)는 `FINDERS_PUSH_ENABLED`와 Firebase 서비스 계정 키가 없으면 발송하지 않으며, iOS 기기 등록에는 `deploy/sql/20261104-ios-push-platform.sql`이 필요합니다.

## 10. 푸시 알림을 실기기에서 받으려면

앱 쪽 코드(Firebase SDK, 알림 권한, 알림 탭 → 화면 이동, 기기 등록 관리자)는 들어 있지만 실제 수신까지는 아래가 더 필요합니다. 모두 외부 계정과 서버 작업이라 이 저장소만으로는 끝나지 않습니다.

1. **유료 Apple Developer Program**(연 99 USD). 무료 Personal Team은 Push Notifications capability를 쓸 수 없어 `aps-environment` 엔타이틀먼트가 있는 빌드를 서명하지 못합니다.
2. developer.apple.com → Certificates, Identifiers & Profiles → **Keys**에서 APNs 키(.p8)를 만들고, Firebase 콘솔 → 프로젝트 설정 → Cloud Messaging → **Apple 앱 구성**에 업로드합니다.
3. Firebase 콘솔에 iOS 앱(번들 ID `kr.ac.konkuk.finders.app`)을 추가하고 `GoogleService-Info.plist`를 받아 `Finders/Resources/`에 둡니다. 2026-11-07부터 저장소에 포함되어 있으며, Firebase 프로젝트나 번들 ID가 바뀌면 교체합니다.
4. 프로젝트는 기본으로 `Finders/Finders.entitlements`(aps-environment)를 포함해 생성됩니다(2026-11-07부터). `aps-environment`는 Xcode가 App Store 아카이브에서 `production`으로 바꿉니다. 무료 Personal Team처럼 Push Notifications capability가 없는 팀에서 빌드해야 하면 엔타이틀먼트 없이 다시 생성합니다.

```bash
FINDERS_PUSH_ENTITLEMENTS=0 python3 Scripts/generate_project.py
```

5. 앱은 FCM에 설치 ID(FID) 방식으로 등록해야 서버의 `setFid` 발송이 도달합니다(`Info.plist`·`Info-Release.plist`의 `FirebaseMessagingInstallationIdEnabled = YES`, 2026-11-08). 이 키가 빠지면 등록은 200이어도 서버 로그에 `채팅 푸시 발송 실패 code=UNREGISTERED`가 남고 기기 행이 삭제됩니다. 서버는 PR #54(2026-11-04)부터 `platform: IOS`를 받고 iOS에 APNs alert를 보냅니다. 기존 운영 DB에는 `deploy/sql/20261104-ios-push-platform.sql`을 먼저 적용해야 IOS 기기 행을 저장할 수 있습니다. 앱은 로그인 시 Firebase 설치 ID를 `PUT /api/v1/users/me/push-devices`로 등록하고 로그아웃·탈퇴 전에 해제합니다(`Finders/Services/PushDeviceRegistrar.swift`).
6. 운영 서버는 `FINDERS_PUSH_ENABLED=true`와 Firebase 서비스 계정 키가 있어야 발송합니다(서버 `docs/push-notifications.md`).

시뮬레이터 확인은 유료 계정 없이 가능합니다. 서버가 iOS에 보내는 형식(`aps.alert` + `type`/`roomId` data)은 그대로 표시되고 탭하면 채팅방이 열립니다. `content-available`만 있는 data 메시지도 앱이 로컬 알림으로 바꿔 표시합니다.

```bash
xcrun simctl push <SIMULATOR_UDID> kr.ac.konkuk.finders.app payload.json
```

## 11. 이 프로젝트에 없는 것

Sign in with Apple, 위젯, 앱 내 결제는 없습니다.
