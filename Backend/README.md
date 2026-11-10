# iOS 전용 로컬 서버

기존 `finders-server-api`의 빌드 결과를 복사해 실행합니다. 서버 소스는 변경하지 않았습니다. DB, Redis, 업로드 파일은 `finders-ios` 이름의 Docker 볼륨에 별도로 저장하므로 기존 Android/로컬 실험 데이터와 섞이지 않습니다.

## 시작

Docker Desktop을 실행한 뒤 `finders-ios/Backend`에서 실행합니다.

```bash
./scripts/start.sh
```

이 컴퓨터에서는 이미 서버와 실제 AI 모델을 실행하고 데모 데이터를 생성했습니다. 다시 실행해도 같은 제목의 데모 게시글과 기존 샘플 채팅을 중복 생성하지 않습니다. 최초 시작은 모델 로딩 때문에 시간이 걸릴 수 있습니다. 앱은 iOS Simulator 설치가 끝난 뒤 사용자가 직접 실행합니다.

| 용도 | 주소 |
| --- | --- |
| iOS Simulator 기본 API | `http://localhost:18081` |
| 서버 상태 | `http://localhost:18081/actuator/health` |
| API 명세 | `http://localhost:18081/swagger-ui/index.html` |
| 채팅 WebSocket | `ws://localhost:18081/ws/chat` |

| 데모 계정 | 비밀번호 | 이름 |
| --- | --- | --- |
| **`admin@konkuk.ac.kr`** | **`aaaa1234`** | 관리자 (이름만, 서버 role은 USER) |
| `finders.admin@konkuk.ac.kr` | `finders-admin-2026` | 로컬 ADMIN 계정(서버 PR #59 부트스트랩, 아래 참고) |
| `ios.demo@konkuk.ac.kr` | `Finders2026` | 김건우 |
| `ios.neighbor@konkuk.ac.kr` | `Finders2026` | 이수민 |

실제 ADMIN 권한 계정은 서버 PR #59(2026-11-09)의 부트스트랩으로 만듭니다. `compose.yml`에 로컬 전용 값이 들어 있고 기본은 꺼져 있으므로, 처음 한 번만 `FINDERS_IOS_ADMIN_BOOTSTRAP=true docker compose -f Backend/compose.yml up -d --force-recreate --no-deps server`로 서버를 올리면 `finders.admin@konkuk.ac.kr`이 생성됩니다(그 뒤에는 변수 없이 올려도 계정은 유지). 기존 DB에는 `finders-server-api/deploy/sql/20261102-admin.sql`을 먼저 적용해야 합니다(2026-11-09 적용). 앱 로그인 화면에서는 `finders.admin`만 입력하면 됩니다.

알림함·알림 설정 API(서버 PR #61)는 `compose.yml`의 `FINDERS_NOTIFICATIONS_ENABLED`로 켜며 로컬 기본값은 켜짐입니다. 스키마는 서버 시작 시 전용 Flyway 이력으로 자동 적용됩니다. 로컬에서는 푸시 발송이 꺼져 있어 알림함 기록만 쌓입니다. 끄려면 `FINDERS_IOS_NOTIFICATIONS=false docker compose -f compose.yml up -d server`로 다시 시작합니다.

위 계정은 이 컴퓨터의 전용 개발 DB에만 존재합니다. 요청한 기본 로그인은 `admin@konkuk.ac.kr` / `aaaa1234`입니다. 이름은 `관리자`이고 서버의 일반 `USER` 계정이며, 이메일 이름을 이유로 운영 관리자 권한을 부여하지 않았습니다. 기존 두 데모 계정과 데이터는 그대로 보존했습니다. 분실 게시글 3개, 습득 게시글 3개, 사진 6장, 대화방 1개와 기본 샘플 메시지 1개를 만들었습니다. Swift 실제 연동 검사 후에는 개발 검증용 메시지도 추가되어 있습니다. 사진은 기존 프로젝트의 `experiments/Image Test`에 있는 실험용 이미지를 사용했습니다. 샘플 게시글의 작성자/내용은 데모용입니다.

요청 계정만 준비하거나 로그인 상태를 검증하려면 아래 명령을 실행합니다. 동일 계정이 있으면 정상 로그인만 검증하고 새로 생성하지 않습니다. 기본 `start.sh`에서도 자동 호출됩니다.

```bash
python3 scripts/seed.py --local-login-only
```

검증 기록은 `.runtime/local-login-verification.json`에 계정 ID·이메일·성공 여부만 남깁니다. JWT 토큰은 기록하지 않습니다.

## 구성과 제한

- 게시글 시각: JVM 시간대를 `Asia/Seoul`로 설정하여 timezone 없는 게시글 날짜와 iOS 표시 기준을 맞춥니다. 채팅 시각은 기존 `Instant` 형식을 유지합니다.
- Spring Boot: 기존 `finder-app/build/libs/finder-app-0.0.1-SNAPSHOT.jar`를 `.runtime/server.jar`로 복사합니다. 원본 서버 및 Android 디렉터리에는 쓰지 않습니다.
- PostgreSQL 17 + pgvector, Redis: iOS 전용 네트워크/볼륨이며 호스트 포트를 공개하지 않습니다.
- GLiNER2 + DINOv2: 이미 이 컴퓨터에 캐시된 `finders-ai-service:ghcr-check-20261008` 모델 포함 이미지를 사용합니다. 실제 모델을 사용하며 더미 AI 응답은 없습니다. 이 이미지는 `linux/amd64`여서 Apple Silicon에서 Docker의 에뮬레이션으로 실행됩니다. CPU 작업 중에는 추천이 잠시 `CALCULATING`일 수 있습니다.
- 모든 컨테이너는 `pull_policy: never`입니다. 대용량 모델을 자동 다운로드하지 않습니다. 다른 컴퓨터로 옮길 때에는 Compose에 기재된 이미지, 서버 JAR와 데모 사진을 먼저 준비해야 합니다. 다른 호환 모델 포함 이미지가 있으면 `FINDERS_IOS_AI_IMAGE`, `FINDERS_IOS_AI_PLATFORM` 환경 변수로 바꿀 수 있습니다.
- 이메일 SMTP는 연결하지 않았습니다. 따라서 실제 이메일 인증 발송/신규 가입 흐름은 이 설정만으로 사용할 수 없습니다. 데모 계정은 전용 Redis에 임시 인증 코드를 넣은 다음 **기존 회원가입 API와 BCrypt**를 통해 만들었습니다. 서버에 인증 우회 코드를 추가하지 않았습니다.
- 기본 바인딩은 `127.0.0.1:18081`입니다. iOS Simulator는 Mac의 localhost에 접속할 수 있습니다. 실물 iPhone에서 확인하려면 같은 Wi-Fi의 Mac IP를 앱 서버 주소로 사용하고, 서버 시작 전 아래 두 환경 변수도 Mac IP에 맞게 지정해야 합니다. 실물 기기용 Xcode 서명도 별도 설정해야 합니다. 이미 저장된 게시글 사진 URL은 기존 localhost 주소를 유지하므로 기기 테스트용 사진은 변경된 주소로 새로 업로드해야 합니다.

```bash
export FINDERS_IOS_BIND_ADDRESS=0.0.0.0
export FINDERS_IOS_PUBLIC_URL=http://192.168.0.10:18081 # 실제 Mac IP로 변경
./scripts/start.sh
```

Compose와 스크립트의 포트를 함께 변경하려면 `export FINDERS_IOS_PORT=18082`와 `export FINDERS_IOS_PUBLIC_URL=http://localhost:18082`를 함께 지정합니다. 앱의 서버 주소도 맞춰 주세요.

## 상태 확인·중지

```bash
./scripts/status.sh
python3 scripts/verify.py
./scripts/stop.sh
```

`stop.sh`는 데이터 볼륨을 보존합니다. 재시작은 `start.sh`입니다. 필요할 때 `docker compose -f compose.yml logs --tail=100 server ai`로 로그를 확인할 수 있습니다.

`verify.py`는 실제 API에 로그인해 프로필, 목록, 상세, 사진, 양방향 추천 결과와 인증 STOMP 연결을 검사하고 `.runtime/verification.json`에 결과를 저장합니다. 토큰과 비밀번호는 검증 파일에 기록하지 않습니다. `seed.py`에서 샘플 채팅을 WebSocket으로 전송하고 REST 대화 내역에서 저장 여부도 확인합니다.

## 서버 소스를 변경한 뒤 새로 빌드해야 할 때

일반 시작은 현재 복사된 JAR를 사용합니다. 기존 서버 프로젝트에 새 JAR가 있다면 다음과 같이 다시 복사하고 적용합니다.

```bash
./scripts/prepare-server.sh
docker compose -f compose.yml up -d --force-recreate server
```

기존 서버 디렉터리에 빌드 산출물을 만들지 않으려면 다음 스크립트를 사용합니다.

```bash
./scripts/build-server.sh
docker compose -f compose.yml up -d --force-recreate server
```

`build-server.sh`는 서버 소스를 `.runtime/server-source`에 복사하고 JDK 21/Gradle로 빌드합니다. 이 스크립트의 Gradle 캐시도 기본적으로 `.runtime/gradle-home`에 저장되며, 첫 실행에는 Gradle/Java 의존성 다운로드가 필요할 수 있습니다. 이번 검증에는 기존 최신 JAR를 사용했고 별도 재빌드는 실행하지 않았습니다.

## 2026-10-08 검증 결과

- 네 컨테이너 모두 healthy, 서버 health `UP`.
- GLiNER2 `fastino/gliner2-multi-v1`, 정규화 `gliner-campus-v3` 실제 ready.
- DINOv2 `facebook/dinov2-base`, 768차원 실제 ready.
- 데모 게시글 6개 모두 텍스트와 이미지 특징 추출 `READY`.
- 분실/습득 상세 및 6장 이미지 HTTP 접근 성공.
- 양방향 에어팟 추천 `COMPLETED`, 위치·텍스트·이미지 조합 점수 약 0.7631.
- 기존 데모 두 계정 가입/로그인, STOMP 메시지 전송, REST 채팅 내역 조회 및 재접속 성공.
- 요청 계정 `admin@konkuk.ac.kr` / `aaaa1234`를 일반 가입 API로 생성한 뒤 로그인 및 프로필 조회 성공. 재실행에서도 동일 user ID 3을 확인했고 DB role은 `USER`입니다.
- Simulator 앱 실행은 하지 않았습니다.
