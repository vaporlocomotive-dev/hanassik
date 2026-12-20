# Hanassik (하나씩)

[![Check](https://github.com/vaporlocomotive-dev/hanassik/actions/workflows/check.yml/badge.svg)](https://github.com/vaporlocomotive-dev/hanassik/actions/workflows/check.yml) [![License: MIT](https://img.shields.io/badge/License-MIT-2F6B4F.svg)](LICENSE)

하나씩은 IT 헬프데스크 담당자 한 명이 Android 기기에서 요청을 접수하고,
체크리스트로 처리하며, 직원과 IT 자산 및 지원 이력을 관리하는 로컬 우선
Cupertino Flutter MVP 앱입니다.

## 기본 템플릿

새로 설치하면 다음 10가지 템플릿이 제공됩니다. 기존 설치에서는 저장된
템플릿이 유지되며, **템플릿 → 헬프데스크 템플릿 추가**로 빠진 기본 템플릿을
추가할 수 있습니다. 직접 만든 템플릿도 순서 변경·수정하며 사용할 수 있습니다.

- 계정 잠금 · 접근 권한 요청
- 네트워크 · VPN 연결 장애
- 신규 입사자 장비 지급
- 퇴사자 계정 회수 · 자산 반납
- 원격근무 환경 설정
- 원격근무 중 장애 지원
- 원격근무 종료 · 장비 회수
- PC · 주변기기 장애
- 업무 앱 오류
- 공통 서비스 장애 초동 대응

## 직원과 IT 자산

1. **직원·자산 → 직원 등록**에서 사번, 이름, 부서를 입력합니다. 근무 형태는
   출근, 원격, 혼합 중 선택하고 상태를 재직 또는 퇴사로 관리합니다.
2. **IT 자산 → 자산 등록**에서 자산 번호, 장비명 또는 모델명, 일련번호를
   기록합니다. 지급 가능한 장비는 재직 직원에게 지급할 수 있습니다.
3. 지급된 장비를 반납받으면 **회수 접수**로 점검 상태로 변경합니다. 재사용할
   장비는 **점검 완료**로 지급 가능 상태로 돌리고, 폐기할 장비는 **폐기 처리**를
   선택합니다. 각 변경은 해당 자산에 연결된 업무와 함께 기록할 수 있습니다. 자산
   상세 화면에서 시각, 메모, 연결한 티켓이 포함된 변경 이력을 확인할 수 있습니다.
4. 직원 상태를 퇴사로 바꾼 뒤 **회수할 자산**에서 아직 반납되지 않은 장비를
   확인합니다. 직원 또는 자산 상세 화면에서 해당 기록에 연결된 지원 업무를 바로
   시작하고, **관련 업무 보기**로 연결된 업무만 확인할 수 있습니다.

## 업무 처리

1. **템플릿**에서 업무를 시작하고 제목과 티켓 번호, 요청자, 장비, 우선순위,
   메모를 기록합니다. 등록된 직원과 자산을 연결할 수 있으며 우선순위는 낮음,
   보통, 높음, 긴급 중 선택합니다.
2. **진행 업무**에서 업무나 템플릿 제목, 티켓 번호, 요청자, 장비, 메모, 연결한
   직원과 자산, 장애 기록 내용으로 검색합니다. 전체, 진행 중, 대기, 완료 상태를
   선택할 수 있으며 진행 중과 대기 목록에는 우선순위가 높은 업무가 먼저 표시됩니다.
3. 체크리스트를 진행하면서 메모와 첨부파일에 확인 결과를 기록합니다. 응답이나
   승인을 기다릴 때는 **업무 작업 → 대기로 전환**을 선택하고, 처리를 이어갈
   때는 **진행 재개**를 선택합니다.
4. **트러블슈팅 기록 → 기록 추가**에서 증상, 진단, 조치, 결과를 저장합니다.
   항목마다 저장 시각이 기록되며, 업무를 완료한 뒤에도 후속 확인을 추가할 수 있습니다.
5. 모든 단계를 체크하면 업무가 완료되고 종료 시각이 기록됩니다. 완료 목록에서
   체크 상태와 메모, 장애 기록, 첨부파일을 다시 확인할 수 있습니다. 시작할 때 저장한
   체크리스트는 이후 템플릿을 수정해도 유지됩니다.
6. 다른 담당자에게 넘길 때는 **업무 작업 → 인수인계 내용 복사**를 선택합니다.
   티켓 정보, 체크리스트, 메모, 시각이 포함된 장애 기록과 첨부파일 이름이
   클립보드에 복사됩니다. Android에서는 업무 카드의 첨부파일을 눌러 정제된 파일명으로
   별도 저장할 수 있습니다.

## 백업 및 복원

Android 화면 왼쪽 위의 보관함 아이콘에서 **백업 파일 저장**을 선택하면
템플릿, 업무와 장애 기록, 첨부파일, 직원, 자산과 변경 이력을 버전 2 JSON
파일로 저장합니다. **백업 파일에서 가져오기**는 이전 버전 1 파일도 읽으며,
백업에만 있는 항목을 추가합니다. 같은 ID의 기존 업무, 직원, 자산과 해당 자산의
변경 이력은 유지합니다. 기기에서 기본 내용 그대로인 템플릿은 백업에 담긴 수정본으로
복원할 수 있습니다. 서로 다른 기록의 사번이나 자산 번호가 겹치거나 파일명·용량·링크·
저장 예산 검증에 실패하면 가져오기를 중단합니다.

기기에 템플릿과 업무를 각각 최대 100개, 직원을 500명, 자산을 500개, 자산 변경
이력을 6,000건 저장할 수 있습니다. 한 업무에는 장애 기록을 최대 30건 추가하고
파일을 최대 5개 첨부할 수 있습니다. 첨부파일당 한도는 2 MiB, 전체 첨부파일 원본
합계 한도는 20 MiB(base64 인코딩 기준 약 26.67 MiB), 전체 저장소 예산은 Android
34 MiB / 웹 4 MiB, JSON 백업은 최대 64 MiB입니다. 저장 한도에 도달하면 기존
기록을 보존하면서 추가 작업을 중단하거나 용량 안에 들어오는 파일만 선택적으로 반영합니다.

## Requirements

- `mise`
- Android device or emulator for mobile development
- GitHub CLI authentication when publishing with `gh`

## 데이터 및 개인정보

업무 기록, 첨부파일, 직원과 자산 정보는 기기 내 앱 전용 `shared_preferences`에
저장됩니다. Android 자동 백업(`full_backup_content.xml`), 기기 이전 규칙
(`data_extraction_rules.xml`), 평문 트래픽(`usesCleartextTraffic="false"`,
`network_security_config.xml`)은 모두 비활성화되어 있습니다. 다만 앱 저장
데이터와 JSON 백업은 암호화되지 않으므로 메모와 첨부파일에 비밀번호, 인증 코드,
민감한 고객 정보를 입력하지 마세요.

Android 파일 선택기와 백업 가져오기 경로는 앱 전용 picker 캐시 경계 안에서만
읽으며(경계 확인 실패 시 차단), 작업 후 `MainActivity.kt`의 백그라운드 스레드
실행기에서 임시 캐시 파일을 정리합니다. 이미지 첨부파일은 매직 바이트·EXIF 방향·
해상도/프레임 한도를 검증한 뒤 직렬화된 디코드 큐를 통해 제한된 정지 미리보기로만
표시합니다.

Flutter 웹은 브라우저에서 화면을 확인하는 용도입니다. 웹의 업무 데이터는 해당
브라우저의 로컬 저장소에 저장되며(4 MiB 예산), 파일 저장과 백업 메뉴는 Android에서
제공됩니다. 웹 배포 시에는 전용 오리진과 `Content-Security-Policy`,
`frame-ancestors`, `Referrer-Policy`, `Permissions-Policy` 등의 보안 헤더를
호스팅 계층에서 설정하세요.

보안 정책과 취약점 비공개 제보 절차는 [SECURITY.md](SECURITY.md)를 참고하세요.

## 프로젝트 구조

- `lib/models.dart`: 템플릿, 업무, 우선순위, 첨부파일, 장애 기록 모델
- `lib/operations_models.dart`: 직원, 자산, 변경 이력 모델
- `lib/helpdesk_templates.dart`: 헬프데스크 기본 템플릿 10종
- `lib/attachment_guard.dart`, `lib/attachment_fs_io.dart`, `lib/attachment_fs_stub.dart`:
  첨부·백업 파일명 정제, 스트림 용량 제한, 심볼릭 링크/경로 경계 검사, Android picker 캐시 브리지
- `lib/hanassik_store.dart`, `lib/operations_store.dart`: 상태와 로컬 저장, 3키 UTF-8 저장 예산,
  JSON 깊이/항목 제한, 이미지 헤더·EXIF 검사, 복구, 백업 v2
- `lib/home_screen.dart`: Cupertino 앱 셸, 업무 목록, 편집, 체크리스트, 직렬 미리보기 큐, 첨부 및 백업 UI
- `lib/operations_view.dart`, `lib/troubleshooting_view.dart`: 직원·자산 관리와 장애 기록 UI
- `lib/main.dart`: 앱 진입점과 Cupertino 테마 설정(`0xFF2F6B4F` 라이트 / `0xFF78CDA2` 다크)
- `android/app/src/main/kotlin/com/hanassik/hanassik/MainActivity.kt`:
  백그라운드 `ExecutorService`에서 캐시 조회 및 정리를 수행하는 `com.hanassik.hanassik/picker_cache` 채널
- `android/app/src/main/res/xml/full_backup_content.xml`, `data_extraction_rules.xml`,
  `network_security_config.xml`: 백업·기기 이전·평문 통신 차단 설정
- `test/`: `attachment_guard_test.dart`, `helpdesk_templates_test.dart`,
  `operations_store_test.dart`, `operations_widget_test.dart`, `store_test.dart`,
  `troubleshooting_widget_test.dart`, `widget_test.dart`
- `.agents/AGENTS.md`: 프로젝트 작업 및 검증 지침

## Development

Install the pinned Flutter, Android SDK command-line tools, JDK, Gradle, and
GitHub CLI with `mise`:

```sh
mise install
```

Install the Android SDK packages required by the pinned Flutter version and
review Android SDK licenses interactively:

```sh
mise run android:sdk:install
mise run android:licenses
mise run android:doctor
```

Install Flutter package dependencies:

```sh
mise run install
```

Check GitHub CLI authentication:

```sh
mise run gh:auth
```

If the GitHub CLI is not authenticated yet, run `gh auth login`.

Run on a connected Android device or emulator:

```sh
mise run dev
```

Build a debug APK:

```sh
mise run build:android:debug
```

Do not distribute debug APKs. Configure a release keystore and Play/App Bundle
signing separately before any production distribution. Release builds require an
untracked `android/key.properties` containing `storeFile`, `storePassword`,
`keyAlias`, and `keyPassword`. `storeFile` is resolved relative to `android/app`.

Run checks with:

```sh
mise run check
```

For a lighter local loop, the check task is equivalent to:

```sh
dart format --set-exit-if-changed lib test
flutter analyze
flutter test
```

CI (`.github/workflows/check.yml`) also verifies `flutter build web` and
`flutter build apk --debug`.

For a production web build smoke check (which enforces the `web/index.html`
Content Security Policy, including `connect-src 'self' blob:` for `file_picker`
reads):

```sh
flutter build web
python3 -m http.server 3000 --bind 127.0.0.1 --directory build/web
```

Then open `http://127.0.0.1:3000/` and inspect the visible rendering and
browser console. Flutter web may not expose useful app text through the browser
accessibility tree.

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) and
follow our [Code of Conduct](CODE_OF_CONDUCT.md) before opening an issue or pull
request.

## License

MIT. See [LICENSE](LICENSE).
