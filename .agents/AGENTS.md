# Hanassik Agent Handoff

This file is the working guide for Codex, Gemini, Antigravity, and other
agentic AI sessions that modify this repository. Keep it accurate when project
structure, commands, or product constraints change.

## Project Snapshot

- Hanassik is a minimalist, Android-first Flutter MVP named `하나씩`.
- The product saves repeatable IT helpdesk and work templates, starts checklist
  runs from those templates, tracks progress, logs timestamped troubleshooting
  entries, allows attachments on each run, and maintains an employee and IT
  asset register.
- This is a local-first app. Templates, runs, attachments, and operations
  records are persisted through `shared_preferences`.
- Android is the primary platform. Flutter web is useful for lightweight browser
  checks, but product decisions should prioritize small-screen Android behavior.

## Architecture Boundaries

- Keep the current simple architecture unless the user explicitly asks for a
  larger redesign.
- Do not introduce Clean Architecture, BLoC, Redux, Riverpod, a database, cloud
  sync, authentication, or backend services without explicit approval.
- State is owned by `HanassikStore`, a `ChangeNotifier` in
  `lib/hanassik_store.dart`.
- Data objects live in `lib/models.dart`.
- Employee and IT asset register models, store operations, and UI live in
  `lib/operations_models.dart`, `lib/operations_store.dart`, and
  `lib/operations_view.dart`. The register shares `HanassikStore`'s serial write
  queue (`_mutate`).
- Built-in IT helpdesk presets live in `lib/helpdesk_templates.dart`.
- The timestamped troubleshooting editor lives in `lib/troubleshooting_view.dart`.
- Attachment/backup filename sanitization, bounded stream reading, path-boundary
  checks, symlink/junction traversal guards, and Android picker-cache
  MethodChannel bridging live in `lib/attachment_guard.dart`,
  `lib/attachment_fs_io.dart`, and `lib/attachment_fs_stub.dart`.
- The app shell, tabs, sheets, cards, bounded image preview queue, and
  interaction handlers live in `lib/home_screen.dart`.
- Theme setup lives in `lib/main.dart` (pure Cupertino).
- Android native picker-cache bridge (`com.hanassik.hanassik/picker_cache`)
  lives in `android/app/src/main/kotlin/com/hanassik/hanassik/MainActivity.kt`
  and offloads filesystem operations to a single-threaded background
  `ExecutorService`.

## Current Feature Map

- Templates:
  - `WorkTemplate` stores `id`, `title`, and ordered `steps`.
  - 10 built-in IT helpdesk presets live in `lib/helpdesk_templates.dart`.
  - Template creation and editing use `AddTemplateSheet`.
  - The step editor uses `SliverReorderableList` inside a `CustomScrollView`;
    keep `ObjectKey` on `TextEditingController` rows so text stays with the
    correct field, defer controller disposal after frame unmount, and disable
    drag handles, reorder callbacks, add/remove step buttons, and save actions
    while a save is pending (`_isSaving`).
  - Keep `onReorder` (with `// ignore: deprecated_member_use`) while local
    verification may run on Flutter 3.41.9 alongside CI's Flutter 3.50.3.
- Runs:
  - `WorkRun` stores run-specific `title`, `note`, `ticketId`, `requester`,
    `asset`, optional `staffId`/`assetId`, `priority`, `isWaiting`,
    `troubleshooting`, and snapshots the template title and steps at start time.
  - Active and completed run titles, notes, metadata, and links can be edited
    without changing the template snapshot.
  - `checked` is fitted to the current step count during construction.
  - Completing all steps sets `endedAt` and clears `isWaiting`; unchecking a
    completed run clears `endedAt`.
  - Timestamped troubleshooting entries (`TroubleshootingStage`) remain
    appendable after completion. The editor keeps its draft alive while editing,
    saving, or showing an error, and releases the keep-alive after cancel/save.
  - `LoadErrorState` provides a `'다시 시도'` retry action to reload
    `HanassikStore` if initial storage load fails.
- Employee & IT Asset Register:
  - Tracks onsite, remote, and hybrid staff (`WorkLocation`), active/departed
    status, outstanding returns, and each asset's issue, inspection, and
    retirement history (`AssetEvent`).
  - Runs can link a registered employee and asset; staff and asset detail views
    can launch linked support work and filter related runs.
- Attachments:
  - `WorkAttachment` stores `id`, `name`, canonical base64 data, and optional
    MIME type.
  - Run attachments are saved inside the run JSON in `shared_preferences`.
  - Current limits are centralized in `HanassikStore`:
    - `maxAttachmentsPerRun = 5`
    - `maxAttachmentBytes = 2 * 1024 * 1024`
    - `maxTotalAttachmentBytes = 20 * 1024 * 1024`
    - `maxTotalAttachmentEncodedBytes = 4 * ((20 * 1024 * 1024 + 2) ~/ 3)`
    - `maxAttachmentNameLength = 120`
    - `maxTitleLength = 80`, `maxStepLength = 160`, `maxRunNoteLength = 1000`
    - `maxStepsPerTemplate = 20`, `maxSavedTemplates = 100`, `maxSavedRuns = 100`
    - Operations/troubleshooting limits: `maxSavedStaff = 500`,
      `maxSavedAssets = 500`, `maxAssetEvents = 6000`,
      `maxTroubleshootingEntries = 30`, `maxTroubleshootingTextLength = 600`
    - Backup limit: `maxBackupBytes = 64 * 1024 * 1024`
    - Image/animation limits: `maxImageDimension = 4096`,
      `maxImagePixels = 16000000`, `maxImagePixelsPerRun = 32000000`,
      `maxImageFrames = 60`, `maxImageDurationMs = 15000`,
      `maxPreviewWidth = 396`, `maxPreviewHeight = 258`
    - 3-key UTF-8 storage payload budgets:
      `maxTemplatesWriteBytes = 2 MiB`, `maxRunsWriteBytes = 32 MiB`,
      `maxOperationsWriteBytes = 4 MiB`,
      `maxWebTotalStorageBytes = 4 MiB`, `maxNativeTotalStorageBytes = 34 MiB`
      (checked via `remainingRunsPayloadBytes` so partial batches accept files
      that fit rather than atomically rejecting all)
    - JSON parser/scan caps: `maxStorageJsonDepth = 16`,
      `maxBackupJsonTokens = 200000`, `maxStorageJsonTokens = 250000`,
      `maxJsonObjectFields = 32`, `maxDecodedListItems = 500`,
      `maxRawStepsPerEntry = 100`, `maxRawAttachmentsPerEntry = 50`
  - The UI uses `file_picker` (`^13.6.3`) static APIs with bounded stream
    reading (`readBoundedStream`), Android fail-closed picker-cache path
    boundary checks (`PickerCacheBridge`), and temporary cache cleanup in
    `finally` (via `MainActivity.kt` off the UI thread). Picker/import
    operations are serialized so global temporary-cache cleanup cannot race an
    in-flight read, and saved-data mutations do not clear the shared picker
    cache. `MainActivity` cancels pending MethodChannel results when the Flutter
    engine detaches and returns `false` from `clearPickerCache` if any cache
    entry remains.
  - Image MIME types are verified via magic bytes/headers (`inspectImageBytes`
    for PNG/JPEG/GIF/WebP/BMP; genuine legacy ISO BMFF `image/heic` records
    downgrade to `mimeType: null` on load to preserve existing files; backup
    import accepts the same genuine legacy HEIC downgrade while still rejecting
    spoofed HEIC data). Non-image
    MIME types (`application/pdf`, `text/plain`, `text/csv`) are verified via
    `detectNonImageMimeType` (requiring `%PDF-` magic bytes for PDF).
  - Images render bounded still previews via a serialized
    `ui.ImageDescriptor.encoded` + `RawImage` decode queue. On web, dimensions
    come from `ImageHeaderInspection.displayWidth`/`displayHeight` (EXIF
    orientation-aware) because `ImageDescriptor.width`/`height` throw
    `UnsupportedError`, and `computePreviewTargetDimensions` scales down without
    upscaling for Web's `CkResizingCodec`. Decoded preview checks accept
    EXIF-rotated dimensions via `isDecodedPreviewWithinBounds`. Non-image files
    render as file tiles (`CupertinoIcons.doc`), and Android allows exporting
    attachments with sanitized filenames via `FilePicker.saveFile`.

## Storage and Recovery Rules

- Storage keys are private constants in `HanassikStore`:
  - `hanassik.templates`
  - `hanassik.runs`
  - `hanassik.hasSeededDefaults`
  - `hanassik.operations`
- Android JSON backup version 2 includes templates, runs, attachments,
  troubleshooting logs, staff, assets, and asset history, and still imports
  version 1. Merges keep local records with the same IDs and reject conflicts
  between different records with the same employee or asset number,
  invalid/untrimmed fields, traversal attachment names, dangling staff or asset
  references, and over-budget attachments or storage payloads. Backup merges
  also keep new asset events targeting already-existing assets, reject
  same-ID conflicting events, and reject `AssetEvent.runId` links that do not
  match the linked run's asset. Backup imports on Android enforce the same
  fail-closed picker-cache path boundary and cleanup.
- Treat storage as untrusted. Loading must tolerate malformed JSON, deep/wide
  JSON payloads, wrong shapes, duplicate IDs, untrimmed/overlong/BiDi-control
  text, invalid dates, non-canonical or invalid base64, dangling
  `staffId`/`assetId` links (including `AssetEvent.staffId`), dangling or
  asset-mismatched `AssetEvent.runId` links (repaired to `null` on load), and
  oversized attachment data. Completed runs missing `endedAt` are repaired to
  `startedAt` on load.
- If recovery changes or drops stored data, preserve the existing
  `recoveredFromStorage` notice behavior.
- Keep limits centralized in `HanassikStore`; do not scatter magic numbers in
  widgets or tests.
- Android cloud backup, device-to-device data extraction, and cleartext traffic
  are disabled in `android/app/src/main/AndroidManifest.xml`
  (`usesCleartextTraffic="false"`),
  `android/app/src/main/res/xml/full_backup_content.xml`,
  `android/app/src/main/res/xml/data_extraction_rules.xml`, and
  `android/app/src/main/res/xml/network_security_config.xml`.
  Do not re-enable them casually because local data may include customer
  workflow details or attachment content.
- Keep `distributionSha256Sum` pinned in
  `android/gradle/wrapper/gradle-wrapper.properties` (Gradle `9.9.4`).
- Keep the Content Security Policy in `web/index.html` strict while preserving
  `connect-src 'self' blob:` so `file_picker` web reads continue working.

## UI and UX Constraints

- Use pure Cupertino widgets and styling (`CupertinoApp` as the root, no
  `package:flutter/material.dart` imports) with brand green `0xFF2F6B4F` (light)
  / `0xFF78CDA2` (dark) as the visual anchor.
- Support the system light/dark appearance. Define paired colors with
  `CupertinoDynamicColor` and resolve them from context rather than using fixed
  light-only colors. Dark-mode interactive green, checked checkbox marks,
  filled/destructive button labels, and `_NoticeHost` toast notices must remain
  legible against near-black surfaces. Form field prefix labels scale down via
  `FittedBox` rather than wrapping or clipping at 2x text scale.
- Keep cards, grouped lists, sheets, and forms compact and mobile-friendly for
  small Android screens. Keep sheets below top `SafeArea` and lists clear of
  bottom system insets.
- Keep interactive targets at least 48 logical pixels on Android using
  `minimumSize: const Size.square(48)` (avoid deprecated `minSize`).
- Keep explicit accessible actions (for example, `'업무 작업'` action sheet with
  `'업무 삭제'`, explicit attachment delete buttons) alongside swipe-to-delete.
- Prefer `CupertinoIcons` for actions (add, edit, attach, delete, close,
  completion, backup).
- Do not add visible instructional copy unless it directly helps the workflow.
- Keep Korean product copy consistent with the existing UI.

## Toolchain and Compatibility Notes

- `pubspec.yaml` targets `sdk: ">=3.5.0 <4.0.0"`. Avoid Dart 3.7+ only syntax
  such as repeated wildcard parameters `(_, _)` (use `(_, __)`).
- Keep `// ignore: deprecated_member_use` on `SliverReorderableList.onReorder`
  and `package:flutter/cupertino.dart` / `GlobalCupertinoLocalizations` /
  `GlobalMaterialLocalizations` so both local Flutter 3.41.9 and CI Flutter
  3.50.3 analyze cleanly.
- Keep `cupertino_icons` on `^1.0.8` (ignoring semver-major `2.x` in
  `.github/dependabot.yml`) while local Flutter `3.41.9` compatibility is
  maintained.
- Toolchain pinned in `mise.toml`: Flutter `3.50.3`, Java `17`, Gradle `9.9.4`.

## Commands

Use `mise` tasks when possible because the toolchain is pinned in `mise.toml`.

```sh
mise install
mise run install
mise run format
mise run analyze
mise run test
mise run check
```

Android setup and checks:

```sh
mise run android:sdk:install
mise run android:licenses
mise run android:doctor
mise run dev
mise run build:android:debug
```

Production web build smoke check (enforces `web/index.html` CSP):

```sh
flutter build web
python3 -m http.server 3000 --bind 127.0.0.1 --directory build/web
```

Then open `http://127.0.0.1:3000/` and inspect visible rendering and browser
console. Flutter web may not expose useful text in the accessibility tree.

## Verification Expectations

- For any Dart code change, run at least:

```sh
dart format lib test
flutter analyze
flutter test
```

- `mise run check` is the preferred local gate; `.github/workflows/check.yml`
  runs formatting, `flutter analyze`, `flutter test`, `flutter build web`, and
  `flutter build apk --debug`.
- If UI layout changes, run a web or Android smoke check and inspect the screen.
- If storage behavior changes, add or update `test/store_test.dart` (or
  `test/operations_store_test.dart`).
- If user-facing flows change, add or update `test/widget_test.dart` (or
  `test/operations_widget_test.dart` / `test/troubleshooting_widget_test.dart`).
- Before committing, confirm `git status --short` contains only intended files.

## Testing Notes

- `test/attachment_guard_test.dart`: path-boundary checks, symlink/junction
  traversal guards, temp-cache cleanup, filename sanitization,
  `readBoundedStream`, and `PickerCacheBridge`.
- `test/helpdesk_templates_test.dart`: built-in IT helpdesk preset IDs and
  limits.
- `test/operations_store_test.dart`: staff/asset register persistence, state
  transitions, recovery, and backup v2 compatibility.
- `test/operations_widget_test.dart`: staff and IT asset UI workflows,
  assignment/return/inspection/retirement flows, and linked work navigation.
- `test/store_test.dart`: storage recovery, 3-key UTF-8 payload budgets,
  JSON depth/field/scan caps, serialized writes, canonical base64, magic-byte
  and EXIF-orientation image inspection, legacy HEIC downgrade, WebP VP8X
  parsing, run completion, backup v2 import/export, and attachment persistence.
- `test/troubleshooting_widget_test.dart`: timestamped troubleshooting log
  editor and post-completion logging.
- `test/widget_test.dart`: pure-Cupertino shell, template creation/editing/
  reordering/saving-lock guards, BiDi/control-char sanitization, starting and
  filtering runs, checklist progress, `LoadErrorState` retry behavior, recovery
  notices, dark-mode `_NoticeHost` contrast, short/compact viewport layout,
  `computePreviewTargetDimensions` and `isDecodedPreviewWithinBounds`, bounded
  `RawImage` preview decoding, Web 4 MiB partial-accept attachment budgeting,
  fail-closed Android picker-cache boundaries for attachments and backup v2
  import/export, and Android attachment saving.
- SharedPreferences tests must call `SharedPreferences.setMockInitialValues`.
- Widget tests rely on exact Korean strings and pure Cupertino widgets (never
  import `package:flutter/material.dart`). Update tests when copy changes.

## Dependency Policy

- Keep dependencies minimal.
- Current runtime dependencies are:
  - Flutter SDK
  - `flutter_localizations` from the Flutter SDK
  - `cupertino_icons` (`^1.0.8`; `2.x` semver-major updates are ignored in
    `.github/dependabot.yml` while local Flutter `3.41.9` compatibility is
    maintained)
  - `shared_preferences` (`^2.5.6`)
  - `file_picker` (`^13.6.3`)
- New dependencies must be justified by a real product need and should fit the
  Android-first MVP.

## Git and Handoff Discipline

- Do not revert user changes unless the user explicitly asks.
- Keep commits focused and use concise English commit messages.
- When handing off to another AI session, summarize:
  - what changed
  - commands run and results
  - any running dev servers or temporary files
  - remaining risks or follow-up work
- If a dev server was started, stop it before finishing unless the user asked to
  keep it running.

## Known Tradeoffs

- Attachments are base64-encoded into `shared_preferences`. This is acceptable
  for the current MVP limits but is not suitable for large files, long-term
  media storage, or sync.
- Data is not encrypted. Do not position the app as safe for secrets,
  credentials, or highly sensitive customer data.
- Web support is a convenience target, not the primary product target.
