# Security Policy / 보안 정책

## Supported Versions / 지원 버전

| Version / 버전 | Supported / 지원 여부 |
| --- | --- |
| `main` branch | Supported / 지원됨 |
| Older commits / snapshots (이전 스냅샷) | Not supported / 지원되지 않음 |

## Reporting a Vulnerability / 취약점 제보

**Do not report security vulnerabilities through public GitHub issues, pull requests, or discussions.**

Please report vulnerabilities privately using GitHub Security Advisories:

- <https://github.com/vaporlocomotive-dev/hanassik/security/advisories/new>

When reporting, include:

- A description of the issue and its security impact
- Minimal reproduction steps (Android device/emulator or Web)
- Affected files or components, and any suggested mitigation if known
- Do **not** include real secrets, credentials, or private customer data

---

**보안 취약점은 공개 GitHub 이슈, PR 또는 토론으로 제보하지 마세요.**

취약점은 아래 GitHub Security Advisories 비공개 제보 경로를 통해 알려주세요:

- <https://github.com/vaporlocomotive-dev/hanassik/security/advisories/new>

제보 시 다음 정보를 함께 남겨주시면 확인에 도움이 됩니다:

- 문제 설명 및 예상 보안 영향
- 최소 재현 절차 (Android 기기/에뮬레이터 또는 웹)
- 영향받는 파일 또는 구성 요소 및 가능한 완화 방안(있는 경우)
- 실제 비밀번호, 인증 정보, 민감한 고객 데이터는 포함하지 마세요

## Security Design & Limitations / 보안 설계 및 한계

Hanassik (`하나씩`) is an Android-first, local-first Flutter MVP:

- **Local-only operation**: No user accounts, backend servers, cloud sync, or analytics.
- **Storage & backups**: Templates, runs, troubleshooting logs, attachments, staff, assets, and asset events are stored locally in app-private `shared_preferences` (and browser local storage on Web). On Android, users can explicitly export and import JSON backup v2 files (`maxBackupBytes = 64 MiB`), with strict schema, budget, reference, and filename validation.
- **Android hardening**: Cloud backup (`android:allowBackup="false"`, `full_backup_content.xml`), device-to-device data extraction (`data_extraction_rules.xml`), and cleartext network traffic (`android:usesCleartextTraffic="false"`, `network_security_config.xml`) are disabled.
- **File & attachment handling**: Android attachment and backup file reads enforce fail-closed picker-cache path-boundary checks, symlink/traversal guards, filename sanitization, bounded stream reads, magic-byte/EXIF image validation, serialized still-preview decoding, and temporary cache cleanup off the UI thread (`MainActivity.kt` `ExecutorService`).
- **Important limitation (no encryption at rest)**: Local storage and exported JSON backup files are **not encrypted**. Do not store passwords, API keys, authentication codes, or sensitive personal/customer data in notes, troubleshooting logs, staff/asset records, or attachments.

---

하나씩(Hanassik)은 Android 우선 로컬 전용 Flutter MVP입니다:

- **로컬 전용 동작**: 사용자 계정, 백엔드 서버, 클라우드 동기화, 분석 도구를 사용하지 않습니다.
- **저장 및 백업**: 템플릿, 업무, 장애 기록, 첨부파일, 직원·자산 및 변경 이력은 기기 내 앱 전용 `shared_preferences`(웹의 경우 브라우저 로컬 저장소)에 저장됩니다. Android에서는 사용자가 직접 선택한 경로로 버전 2 JSON 백업 파일(`maxBackupBytes = 64 MiB`)을 내보내거나 가져올 수 있으며, 스키마·저장 예산·참조 무결성·파일명 검증을 수행합니다.
- **Android 플랫폼 보호**: 자동 백업(`android:allowBackup="false"`, `full_backup_content.xml`), 기기 이전 데이터 추출(`data_extraction_rules.xml`), 평문 네트워크 트래픽(`android:usesCleartextTraffic="false"`, `network_security_config.xml`)이 비활성화되어 있습니다.
- **파일 및 첨부파일 처리**: Android 파일 선택 및 백업 가져오기는 앱 전용 picker 캐시 경로 경계 검사(실패 시 차단), 심볼릭 링크/경로 순회 차단, 파일명 정제, 스트림 용량 제한, 매직 바이트·EXIF 이미지 검증, 직렬화된 정지 미리보기 디코딩, 그리고 백그라운드 스레드(`MainActivity.kt` `ExecutorService`)의 임시 캐시 정리를 적용합니다.
- **중요한 한계 (암호화 미지원)**: 앱 로컬 저장 데이터와 내보낸 JSON 백업 파일은 **암호화되지 않습니다**. 메모, 장애 기록, 직원·자산 항목, 첨부파일에 비밀번호, 인증 코드, API 키, 민감한 개인정보나 고객 데이터를 입력하지 마세요.
