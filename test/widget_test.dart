import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanassik/attachment_guard.dart';
import 'package:hanassik/hanassik_store.dart';
import 'package:hanassik/home_screen.dart';
import 'package:hanassik/main.dart';
import 'package:hanassik/models.dart';
import 'package:hanassik/operations_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ControlledSharedPreferences extends Fake implements SharedPreferences {
  final Map<String, Object> _data = {};
  bool failWrites = false;
  Completer<bool>? writeCompleter;

  @override
  bool containsKey(String key) => _data.containsKey(key);

  @override
  Object? get(String key) => _data[key];

  @override
  bool? getBool(String key) => _data[key] as bool?;

  @override
  String? getString(String key) => _data[key] as String?;

  @override
  Future<bool> setBool(String key, bool value) async {
    if (failWrites) {
      return false;
    }
    _data[key] = value;
    return true;
  }

  @override
  Future<bool> setString(String key, String value) async {
    if (writeCompleter != null) {
      final result = await writeCompleter!.future;
      if (!result) {
        return false;
      }
      _data[key] = value;
      return true;
    }
    if (failWrites) {
      return false;
    }
    _data[key] = value;
    return true;
  }

  @override
  Future<void> reload() async {}
}

const _oneByOnePngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

final class _FakePlatformFile extends PlatformFile {
  _FakePlatformFile({
    required this.name,
    String? path,
    Uri? customUri,
    int? syncLength,
    Future<int?> Function()? asyncLength,
    Stream<Uint8List> Function()? streamBuilder,
  })  : _path = path,
        _customUri = customUri,
        _syncLength = syncLength,
        _asyncLength = asyncLength,
        _streamBuilder = streamBuilder;

  @override
  final String name;

  final String? _path;
  final Uri? _customUri;
  final int? _syncLength;
  final Future<int?> Function()? _asyncLength;
  final Stream<Uint8List> Function()? _streamBuilder;

  bool readAsByteStreamCalled = false;
  bool readAsBytesCalled = false;

  @override
  Uri get uri =>
      _customUri ?? (_path != null ? Uri.file(_path) : Uri.file(name));

  @override
  String? get path => _customUri != null ? super.path : _path;

  @override
  Never get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => _syncLength;

  @override
  Future<int?> length() =>
      _asyncLength != null ? _asyncLength() : Future.value(_syncLength);

  @override
  Future<Uint8List> readAsBytes() {
    readAsBytesCalled = true;
    throw UnsupportedError('readAsBytes should not be called');
  }

  @override
  Stream<Uint8List> readAsByteStream() {
    readAsByteStreamCalled = true;
    return _streamBuilder?.call() ?? const Stream.empty();
  }
}

class TestFilePicker extends FilePickerPlatform {
  TestFilePicker({
    this.filesToReturn = const [],
    this.fileToReturn,
    this.saveUriToReturn,
    this.errorToThrow,
    this.clearTemporaryFilesError,
    this.onPick,
    this.onPickSingle,
    this.onSave,
  });

  List<PlatformFile> filesToReturn;
  PlatformFile? fileToReturn;
  Uri? saveUriToReturn;
  Object? errorToThrow;
  Object? clearTemporaryFilesError;
  final Future<List<PlatformFile>> Function()? onPick;
  final Future<PlatformFile?> Function()? onPickSingle;
  final Future<Uri?> Function()? onSave;
  int clearTemporaryFilesCount = 0;
  int pickFilesCallCount = 0;
  int pickFileCallCount = 0;
  int saveFileCallCount = 0;
  String? lastSavedFileName;
  String? lastSavedMimeType;
  Uint8List? lastSavedBytes;

  bool get clearedTemporaryFiles => clearTemporaryFilesCount > 0;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    pickFileCallCount++;
    if (onPickSingle != null) {
      return onPickSingle!();
    }
    final error = errorToThrow;
    if (error != null) {
      throw error;
    }
    return fileToReturn;
  }

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    pickFilesCallCount++;
    if (onPick != null) {
      return onPick!();
    }
    final error = errorToThrow;
    if (error != null) {
      throw error;
    }
    return filesToReturn;
  }

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    saveFileCallCount++;
    lastSavedFileName = fileName;
    lastSavedMimeType = mimeType;
    lastSavedBytes = Uint8List.fromList(bytes);
    if (onSave != null) {
      return onSave!();
    }
    final error = errorToThrow;
    if (error != null) {
      throw error;
    }
    return saveUriToReturn;
  }

  @override
  Future<void> clearTemporaryFiles() async {
    clearTemporaryFilesCount++;
    final error = clearTemporaryFilesError;
    if (error != null) {
      throw error;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetPickerOperationQueueForTests();
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      'hanassik.templates': jsonEncode([
        {
          'id': 'onboarding-fixture',
          'title': '신규 고객 온보딩',
          'steps': [
            '고객 요청 내용 확인',
            '필요 자료 체크',
            '담당자 배정',
            '진행 상태 공유',
            '완료 후 결과 기록',
          ],
        },
      ]),
    });
  });

  Future<void> startRunForAttachmentTest(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('이 템플릿으로 시작'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('시작'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('첨부'));
  }

  Future<void> tapAttachAndSettle(WidgetTester tester) async {
    await tester.tap(find.text('첨부'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
  }

  Widget wrapHome(HanassikStore store, {Brightness? brightness}) {
    return CupertinoApp(
      theme: brightness == null
          ? null
          : CupertinoThemeData(brightness: brightness),
      home: AnimatedBuilder(
        animation: store,
        builder: (context, _) => HanassikHome(store: store),
      ),
    );
  }

  test('isDecodedPreviewWithinBounds allows normal and rotated bounds only',
      () {
    expect(isDecodedPreviewWithinBounds(396, 258), isTrue);
    expect(isDecodedPreviewWithinBounds(344, 258), isTrue);
    expect(isDecodedPreviewWithinBounds(258, 344), isTrue);
    expect(isDecodedPreviewWithinBounds(258, 396), isTrue);

    expect(isDecodedPreviewWithinBounds(397, 258), isFalse);
    expect(isDecodedPreviewWithinBounds(300, 300), isFalse);
    expect(isDecodedPreviewWithinBounds(0, 100), isFalse);
    expect(isDecodedPreviewWithinBounds(258, 397), isFalse);
    expect(isDecodedPreviewWithinBounds(-1, 100), isFalse);
  });

  test(
      'computePreviewTargetDimensions fits normal, EXIF-rotated, and small images without upscaling',
      () {
    final landscape = computePreviewTargetDimensions(4000, 3000);
    expect(landscape.targetWidth, 344);
    expect(landscape.targetHeight, 258);
    expect(
      isDecodedPreviewWithinBounds(
        landscape.targetWidth,
        landscape.targetHeight,
      ),
      isTrue,
    );

    // EXIF-rotated 4000x3000 displayed as 3000x4000
    final rotatedLarge = computePreviewTargetDimensions(3000, 4000);
    expect(rotatedLarge.targetWidth, 194);
    expect(rotatedLarge.targetHeight, 258);
    expect(rotatedLarge.targetWidth, lessThanOrEqualTo(3000));
    expect(rotatedLarge.targetHeight, lessThanOrEqualTo(4000));
    expect(
      isDecodedPreviewWithinBounds(
        rotatedLarge.targetWidth,
        rotatedLarge.targetHeight,
      ),
      isTrue,
    );

    // EXIF-rotated 400x300 displayed as 300x400 (must not upscale on Web CkResizingCodec)
    final rotatedMedium = computePreviewTargetDimensions(300, 400);
    expect(rotatedMedium.targetWidth, 194);
    expect(rotatedMedium.targetHeight, 258);
    expect(rotatedMedium.targetWidth, lessThanOrEqualTo(300));
    expect(rotatedMedium.targetHeight, lessThanOrEqualTo(400));
    expect(
      isDecodedPreviewWithinBounds(
        rotatedMedium.targetWidth,
        rotatedMedium.targetHeight,
      ),
      isTrue,
    );

    // Small image 120x80: never upscaled
    final small = computePreviewTargetDimensions(120, 80);
    expect(small.targetWidth, 120);
    expect(small.targetHeight, 80);
    expect(
      isDecodedPreviewWithinBounds(small.targetWidth, small.targetHeight),
      isTrue,
    );
  });

  testWidgets('renders a Cupertino app shell', (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    expect(find.byType(CupertinoApp), findsOneWidget);
    expect(find.byType(CupertinoNavigationBar), findsOneWidget);
    expect(
      find.byType(CupertinoSlidingSegmentedControl<int>),
      findsOneWidget,
    );
  });

  testWidgets(
      'LoadErrorState shows recovery guidance and toggles retry action cleanly',
      (tester) async {
    var retried = false;

    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: LoadErrorState(onRetry: () => retried = true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('데이터를 불러오지 못했습니다'), findsOneWidget);
    expect(find.text('기기의 저장 공간을 확인한 뒤 앱을 다시 열어주세요.'), findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);

    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(retried, isTrue);

    await tester.pumpWidget(
      const CupertinoApp(
        home: CupertinoPageScaffold(
          child: LoadErrorState(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('데이터를 불러오지 못했습니다'), findsOneWidget);
    expect(find.text('기기의 저장 공간을 확인한 뒤 앱을 다시 열어주세요.'), findsOneWidget);
    expect(find.text('다시 시도'), findsNothing);

    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();
    expect(find.text('하나씩'), findsOneWidget);
  });

  testWidgets('HomeScreen retries store loading when retry is tapped',
      (tester) async {
    var loadAttempts = 0;

    await tester.pumpWidget(
      CupertinoApp(
        localizationsDelegates: const [
          // ignore: deprecated_member_use
          GlobalCupertinoLocalizations.delegate,
          // ignore: deprecated_member_use
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: const [
          Locale('ko'),
          Locale('en'),
        ],
        home: HomeScreen(
          loadStore: () async {
            loadAttempts++;
            if (loadAttempts == 1) {
              throw StateError('load failed');
            }
            return HanassikStore.load();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(loadAttempts, 1);
    expect(find.byType(LoadErrorState), findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);

    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();

    expect(loadAttempts, 2);
    expect(find.byType(LoadErrorState), findsNothing);
    expect(find.byType(HanassikHome), findsOneWidget);
  });

  testWidgets('starts remote support and finds work from the employee record',
      (tester) async {
    final store = await HanassikStore.load();
    final employee = await store.saveStaff(
      code: 'EMP-88',
      name: '재택 지원 사용자',
      location: WorkLocation.remote,
    );
    final asset = await store.saveAsset(tag: 'LT-88', name: '업무 테스트 노트북');
    await store.startRun(store.templates.first, title: '연결되지 않은 업무');

    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('직원·자산'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('재택 지원 사용자'));
    await _tapVisible(tester, find.text('직원 지원 업무 시작'));
    await _tapVisible(tester, find.text('원격근무 중 장애 지원'));
    await _tapVisible(tester, find.byKey(const ValueKey('자산 연결')));
    await _tapVisible(tester, find.text('업무 테스트 노트북 · LT-88'));
    await _tapVisible(tester, find.byKey(const Key('save_run_details_button')));

    final stored = await HanassikStore.load();
    final run = stored.runs.first;
    expect(run.title, '원격근무 중 장애 지원');
    expect(run.staffId, employee.id);
    expect(run.assetId, asset.id);
    expect(run.requester, employee.name);
    expect(run.asset, asset.tag);

    await tester.tap(find.text('직원·자산'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('재택 지원 사용자'));
    await _tapVisible(tester, find.text('관련 업무 보기'));
    expect(find.text('재택 지원 사용자 · 관련 업무'), findsOneWidget);
    expect(find.text('원격근무 중 장애 지원'), findsOneWidget);
    expect(find.text('연결되지 않은 업무'), findsNothing);
  });

  testWidgets('adds a selected attachment using a stream', (tester) async {
    final previous = FilePickerPlatform.instance;
    final file = _FakePlatformFile(
      name: 'sample.txt',
      syncLength: 3,
      streamBuilder: () => Stream.fromIterable([
        Uint8List.fromList([1, 2]),
        Uint8List.fromList([3]),
      ]),
    );
    final picker = TestFilePicker(filesToReturn: [file]);
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await startRunForAttachmentTest(tester);
      await tapAttachAndSettle(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }

    expect(picker.pickFilesCallCount, 1);
    expect(file.readAsByteStreamCalled, isTrue);
    expect(file.readAsBytesCalled, isFalse);
    expect(picker.clearedTemporaryFiles, isTrue);
    expect(picker.clearTemporaryFilesCount, 1);
    expect(find.text('sample.txt'), findsOneWidget);
    expect(find.text('첨부파일 1개를 추가했습니다.'), findsOneWidget);
  });

  testWidgets(
      'reads unknown-size SAF attachments via bounded stream and skips zero-length metadata',
      (tester) async {
    final previous = FilePickerPlatform.instance;
    final nullSizeFile = _FakePlatformFile(
      name: 'saf_null.txt',
      syncLength: null,
      streamBuilder: () => Stream.value(Uint8List.fromList([1, 2, 3])),
    );
    final zeroSizeFile = _FakePlatformFile(
      name: 'saf_zero.txt',
      syncLength: 0,
      streamBuilder: () => Stream.value(Uint8List.fromList([4, 5, 6])),
    );
    final picker = TestFilePicker(filesToReturn: [nullSizeFile, zeroSizeFile]);
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await startRunForAttachmentTest(tester);
      await tapAttachAndSettle(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }

    expect(nullSizeFile.readAsByteStreamCalled, isTrue);
    expect(zeroSizeFile.readAsByteStreamCalled, isFalse);
    expect(find.text('saf_null.txt'), findsOneWidget);
    expect(find.text('saf_zero.txt'), findsNothing);
    expect(find.text('첨부파일 1개를 추가하고 1개는 제외했습니다.'), findsOneWidget);
  });

  testWidgets('skips oversized attachments by metadata and stream size',
      (tester) async {
    final previous = FilePickerPlatform.instance;
    final validFile = _FakePlatformFile(
      name: 'valid.txt',
      syncLength: 3,
      streamBuilder: () => Stream.value(Uint8List.fromList([1, 2, 3])),
    );
    final oversizedMetadataFile = _FakePlatformFile(
      name: 'too_big_meta.bin',
      syncLength: HanassikStore.maxAttachmentBytes + 1,
      streamBuilder: () => Stream.value(Uint8List(1)),
    );
    final oversizedStreamFile = _FakePlatformFile(
      name: 'too_big_stream.bin',
      syncLength: null,
      streamBuilder: () async* {
        yield Uint8List(HanassikStore.maxAttachmentBytes);
        yield Uint8List.fromList([1]);
      },
    );
    final picker = TestFilePicker(
      filesToReturn: [validFile, oversizedMetadataFile, oversizedStreamFile],
    );
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await startRunForAttachmentTest(tester);
      await tapAttachAndSettle(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }

    expect(validFile.readAsByteStreamCalled, isTrue);
    expect(validFile.readAsBytesCalled, isFalse);
    expect(oversizedMetadataFile.readAsByteStreamCalled, isFalse);
    expect(oversizedStreamFile.readAsByteStreamCalled, isTrue);
    expect(picker.clearedTemporaryFiles, isTrue);
    expect(find.text('valid.txt'), findsOneWidget);
    expect(find.text('too_big_meta.bin'), findsNothing);
    expect(find.text('too_big_stream.bin'), findsNothing);
    expect(find.text('첨부파일 1개를 추가하고 2개는 제외했습니다.'), findsOneWidget);
  });

  testWidgets(
      'partially accepts attachments within Web 4 MiB storage budget instead of rejecting all',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final store = await HanassikStore.load(
      maxTotalStorageBytes: HanassikStore.maxWebTotalStorageBytes,
    );
    await store.startRun(store.templates.first, title: '웹 용량 테스트');

    final twoMiB = Uint8List.fromList(
      List<int>.filled(HanassikStore.maxAttachmentBytes, 0x41),
    );
    final firstFile = _FakePlatformFile(
      name: 'first.txt',
      syncLength: twoMiB.length,
      streamBuilder: () => Stream.value(twoMiB),
    );
    final secondFile = _FakePlatformFile(
      name: 'second.txt',
      syncLength: twoMiB.length,
      streamBuilder: () => Stream.value(twoMiB),
    );

    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = TestFilePicker(
      filesToReturn: [firstFile, secondFile],
    );
    addTearDown(() => FilePickerPlatform.instance = previous);

    await tester.pumpWidget(wrapHome(store));
    await tester.pumpAndSettle();

    await tapAttachAndSettle(tester);

    expect(firstFile.readAsByteStreamCalled, isTrue);
    expect(secondFile.readAsByteStreamCalled, isFalse);
    expect(
      store.runs.single.attachments.map((a) => a.name).toList(),
      ['first.txt'],
    );
    expect(find.text('first.txt'), findsOneWidget);
    expect(find.text('second.txt'), findsNothing);
    expect(find.text('첨부파일 1개를 추가하고 1개는 제외했습니다.'), findsOneWidget);
  });

  testWidgets(
      'clears temporary picker files on picker error, ignores cleanup errors, and keeps cache on attachment removal',
      (tester) async {
    PickerCacheBridge.clearPickerCacheOverride = () async => true;
    addTearDown(() {
      PickerCacheBridge.clearPickerCacheOverride = null;
    });
    final previous = FilePickerPlatform.instance;
    final failingPicker = TestFilePicker(
      errorToThrow: StateError('picker failed'),
    );
    FilePickerPlatform.instance = failingPicker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await startRunForAttachmentTest(tester);
      await tapAttachAndSettle(tester);

      expect(failingPicker.clearTemporaryFilesCount, 1);
      expect(find.text('첨부파일을 선택하지 못했습니다.'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(CupertinoAlertDialog),
          matching: find.text('확인'),
        ),
      );
      await tester.pumpAndSettle();

      final cleanupFailurePicker = TestFilePicker(
        filesToReturn: [
          _FakePlatformFile(
            name: 'sample.txt',
            syncLength: 3,
            streamBuilder: () => Stream.value(Uint8List.fromList([1, 2, 3])),
          ),
        ],
        clearTemporaryFilesError: StateError('clear failed'),
      );
      FilePickerPlatform.instance = cleanupFailurePicker;

      await tapAttachAndSettle(tester);

      expect(cleanupFailurePicker.clearTemporaryFilesCount, 1);
      expect(find.text('sample.txt'), findsOneWidget);

      final removalPicker = TestFilePicker();
      FilePickerPlatform.instance = removalPicker;

      await tester.tap(find.bySemanticsLabel('첨부파일 삭제'));
      await tester.pumpAndSettle();

      expect(removalPicker.clearTemporaryFilesCount, 0);
      expect(find.text('sample.txt'), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
      'handles stream read errors and cleans temporary files on Android',
      (tester) async {
    final previous = FilePickerPlatform.instance;
    final failingFile = _FakePlatformFile(
      name: 'broken.txt',
      syncLength: 4,
      streamBuilder: () => Stream<Uint8List>.error(StateError('boom')),
    );
    final picker = TestFilePicker(filesToReturn: [failingFile]);
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await startRunForAttachmentTest(tester);
      await tapAttachAndSettle(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }

    expect(failingFile.readAsByteStreamCalled, isTrue);
    expect(picker.clearedTemporaryFiles, isTrue);
    expect(find.text('broken.txt'), findsNothing);
    expect(find.text('첨부파일을 선택하지 못했습니다.'), findsOneWidget);
  });

  testWidgets('clears temporary files on cancelled and failing picks',
      (tester) async {
    final previous = FilePickerPlatform.instance;
    final cancelledPicker = TestFilePicker();
    FilePickerPlatform.instance = cancelledPicker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await startRunForAttachmentTest(tester);
      await tapAttachAndSettle(tester);

      expect(cancelledPicker.clearTemporaryFilesCount, 1);

      final failingPicker = TestFilePicker(
        errorToThrow: StateError('picker failed'),
      );
      FilePickerPlatform.instance = failingPicker;
      await tapAttachAndSettle(tester);

      expect(failingPicker.clearTemporaryFilesCount, 1);
      expect(find.text('첨부파일을 선택하지 못했습니다.'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
      'rejects oversized streams, image dimension bombs, and spoofed image extensions',
      (tester) async {
    var oversizedChunksRead = 0;
    var excessStreamRead = false;
    Stream<Uint8List> oversizedStream() async* {
      final chunk = Uint8List.fromList(List<int>.filled(512 * 1024, 65));
      for (var i = 0; i < 10; i++) {
        oversizedChunksRead++;
        yield chunk;
      }
    }

    Stream<Uint8List> excessStream() async* {
      excessStreamRead = true;
      yield Uint8List.fromList([1, 2, 3]);
    }

    final bombPng = BytesBuilder()
      ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
      ..add([0, 0, 0, 13])
      ..add(ascii.encode('IHDR'))
      ..add((ByteData(13)
            ..setUint32(0, 5000, Endian.big)
            ..setUint32(4, 5000, Endian.big))
          .buffer
          .asUint8List())
      ..add([0, 0, 0, 0]);
    final bombPngBytes = bombPng.takeBytes();

    final previous = FilePickerPlatform.instance;
    final picker = TestFilePicker(
      filesToReturn: [
        _FakePlatformFile(
          name: 'oversized.bin',
          syncLength: 100,
          streamBuilder: oversizedStream,
        ),
        _FakePlatformFile(
          name: 'bomb.png',
          syncLength: bombPngBytes.length,
          streamBuilder: () => Stream.value(bombPngBytes),
        ),
        _FakePlatformFile(
          name: 'fake.png',
          syncLength: 5,
          streamBuilder: () =>
              Stream.value(Uint8List.fromList(utf8.encode('hello'))),
        ),
        _FakePlatformFile(
          name: 'ok1.txt',
          syncLength: 3,
          streamBuilder: () => Stream.value(Uint8List.fromList([1, 2, 3])),
        ),
        _FakePlatformFile(
          name: 'ok2.txt',
          syncLength: 3,
          streamBuilder: () => Stream.value(Uint8List.fromList([4, 5, 6])),
        ),
        _FakePlatformFile(
          name: 'ok3.txt',
          syncLength: 3,
          streamBuilder: () => Stream.value(Uint8List.fromList([7, 8, 9])),
        ),
        _FakePlatformFile(
          name: 'ok4.txt',
          syncLength: 3,
          streamBuilder: () => Stream.value(Uint8List.fromList([10, 11, 12])),
        ),
        _FakePlatformFile(
          name: 'sixth-excess.txt',
          syncLength: 3,
          streamBuilder: excessStream,
        ),
      ],
    );
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await startRunForAttachmentTest(tester);
      await tapAttachAndSettle(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }

    expect(oversizedChunksRead, lessThanOrEqualTo(5));
    expect(excessStreamRead, isFalse);
    expect(find.text('oversized.bin'), findsNothing);
    expect(find.text('bomb.png'), findsNothing);
    expect(find.text('sixth-excess.txt'), findsNothing);
    expect(find.text('fake.png'), findsOneWidget);
    expect(find.byType(RawImage), findsNothing);
    expect(find.byIcon(CupertinoIcons.photo), findsNothing);
    expect(find.byIcon(CupertinoIcons.doc), findsNWidgets(5));
    expect(picker.clearTemporaryFilesCount, 1);
    expect(HanassikStore.maxAttachmentsPerRun, 5);
  });

  testWidgets(
      'sanitizes picked attachment names, rejects pure traversal, and keeps SVG/HTML/fake PDF non-image',
      (tester) async {
    var dotDotStreamRead = false;
    Stream<Uint8List> dotDotStream() async* {
      dotDotStreamRead = true;
      yield Uint8List.fromList([1, 2, 3]);
    }

    final previous = FilePickerPlatform.instance;
    final picker = TestFilePicker(
      filesToReturn: [
        _FakePlatformFile(
          name: '..',
          syncLength: 3,
          streamBuilder: dotDotStream,
        ),
        _FakePlatformFile(
          name: '../../etc/passwd',
          syncLength: 4,
          streamBuilder: () =>
              Stream.value(Uint8List.fromList(utf8.encode('test'))),
        ),
        _FakePlatformFile(
          name: 'vector\u202E.svg',
          syncLength: 26,
          streamBuilder: () => Stream.value(
            Uint8List.fromList(utf8.encode('<svg onload=alert(1)></svg>')),
          ),
        ),
        _FakePlatformFile(
          name: 'fake.pdf',
          syncLength: 20,
          streamBuilder: () => Stream.value(
            Uint8List.fromList(utf8.encode('<html>not-pdf</html>')),
          ),
        ),
        _FakePlatformFile(
          name: 'real.pdf',
          syncLength: 9,
          streamBuilder: () => Stream.value(
            Uint8List.fromList(utf8.encode('%PDF-1.7\n')),
          ),
        ),
      ],
    );
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await startRunForAttachmentTest(tester);
      await tapAttachAndSettle(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }

    expect(dotDotStreamRead, isFalse);
    expect(find.text('..'), findsNothing);
    expect(find.text('../../etc/passwd'), findsNothing);
    expect(find.text('passwd'), findsOneWidget);
    expect(find.text('vector.svg'), findsOneWidget);
    expect(find.text('fake.pdf'), findsOneWidget);
    expect(find.text('real.pdf'), findsOneWidget);
    expect(find.byType(RawImage), findsNothing);
    expect(find.byIcon(CupertinoIcons.photo), findsNothing);
    expect(find.byIcon(CupertinoIcons.doc), findsNWidgets(4));

    final preferences = await SharedPreferences.getInstance();
    final savedRuns =
        jsonDecode(preferences.getString('hanassik.runs')!) as List;
    final savedAttachments =
        (savedRuns.single as Map<String, dynamic>)['attachments'] as List;
    final mimeByName = {
      for (final item in savedAttachments.cast<Map<String, dynamic>>())
        item['name'] as String: item['mimeType'],
    };
    expect(mimeByName['passwd'], isNull);
    expect(mimeByName['vector.svg'], isNull);
    expect(mimeByName['fake.pdf'], isNull);
    expect(mimeByName['real.pdf'], 'application/pdf');
  });

  testWidgets(
      'image attachments show a bounded still preview and can be removed',
      (tester) async {
    var removed = false;
    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: SafeArea(
            child: AttachmentTile(
              attachment: WorkAttachment(
                id: 'image',
                name: 'photo.png',
                mimeType: 'image/png',
                dataBase64: _oneByOnePngBase64,
              ),
              onRemove: () async => removed = true,
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();

    expect(find.byType(RawImage), findsOneWidget);
    expect(find.text('photo.png'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('remove_attachment_image')));
    expect(removed, isTrue);
  });

  testWidgets('large panorama remains removable without a preview',
      (tester) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xFF2F6B4F), BlendMode.src);
    final source =
        await tester.runAsync(() => recorder.endRecording().toImage(4097, 1));
    final bytes = await tester
        .runAsync(() => source!.toByteData(format: ui.ImageByteFormat.png));
    source!.dispose();

    var removed = false;
    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: SafeArea(
            child: AttachmentTile(
              attachment: WorkAttachment(
                id: 'panorama',
                name: 'panorama.png',
                mimeType: 'image/png',
                dataBase64: base64Encode(bytes!.buffer.asUint8List()),
              ),
              onRemove: () async => removed = true,
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();

    expect(find.byType(RawImage), findsNothing);
    expect(find.byIcon(CupertinoIcons.photo), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('remove_attachment_panorama')));
    expect(removed, isTrue);
  });

  testWidgets(
      'rejects animated pixel-flood GIF in picker and safely handles corrupted image preview',
      (tester) async {
    // 4000x4000 x 2 frames = 32M cumulative pixels (> 16M single-image cap)
    final floodGif = BytesBuilder()..add(ascii.encode('GIF89a'));
    final lsd = ByteData(7)
      ..setUint16(0, 4000, Endian.little)
      ..setUint16(2, 4000, Endian.little);
    floodGif.add(lsd.buffer.asUint8List());
    for (var i = 0; i < 2; i++) {
      final desc = ByteData(10)
        ..setUint8(0, 0x2C)
        ..setUint16(5, 4000, Endian.little)
        ..setUint16(7, 4000, Endian.little);
      floodGif
        ..add(desc.buffer.asUint8List())
        ..add(const [2, 2, 0x4C, 0x01, 0]);
    }
    floodGif.addByte(0x3B);
    final floodGifBytes = floodGif.takeBytes();

    final previous = FilePickerPlatform.instance;
    final picker = TestFilePicker(
      filesToReturn: [
        _FakePlatformFile(
          name: 'flood.gif',
          syncLength: floodGifBytes.length,
          streamBuilder: () => Stream.value(floodGifBytes),
        ),
        _FakePlatformFile(
          name: 'ok.txt',
          syncLength: 3,
          streamBuilder: () => Stream.value(Uint8List.fromList([1, 2, 3])),
        ),
      ],
    );
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await startRunForAttachmentTest(tester);
      await tapAttachAndSettle(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }

    expect(find.text('flood.gif'), findsNothing);
    expect(find.text('ok.txt'), findsOneWidget);
    expect(picker.clearTemporaryFilesCount, 1);

    var removed = false;
    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: SafeArea(
            child: AttachmentTile(
              attachment: WorkAttachment(
                id: 'bad-preview',
                name: 'malformed.png',
                mimeType: 'image/png',
                dataBase64: 'AB==',
              ),
              onRemove: () async => removed = true,
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();

    expect(find.byType(RawImage), findsNothing);
    expect(find.byIcon(CupertinoIcons.photo), findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey('remove_attachment_bad-preview')));
    expect(removed, isTrue);
  });

  testWidgets(
      'rejects sibling-prefix escape paths, oversized files, and cleans picker cache only',
      (tester) async {
    final tempCache = Directory.systemTemp.createTempSync('hanassik_cache_');
    final pickerDir = Directory('${tempCache.path}/file_picker/1234')
      ..createSync(recursive: true);
    final siblingDir = Directory('${tempCache.path}/file_picker_evil')
      ..createSync(recursive: true);
    final validFile = File('${pickerDir.path}/ok.png')
      ..writeAsBytesSync(base64Decode(_oneByOnePngBase64));
    final escapedFile = File('${siblingDir.path}/evil.txt')
      ..writeAsStringSync('escaped');
    final oversizedFile = File('${pickerDir.path}/huge.bin')
      ..writeAsBytesSync([1, 2, 3]);
    addTearDown(() {
      if (tempCache.existsSync()) {
        tempCache.deleteSync(recursive: true);
      }
    });

    var escapedStreamOpened = false;
    var oversizedStreamOpened = false;
    var nativeClearCount = 0;

    PickerCacheBridge.appCacheDirOverride = () async => tempCache.path;
    PickerCacheBridge.pickerCacheDirOverride =
        () async => '${tempCache.path}/file_picker';
    PickerCacheBridge.clearPickerCacheOverride = () async {
      nativeClearCount++;
      clearTemporaryDirectoryWithinRoot('${tempCache.path}/file_picker');
      return true;
    };
    addTearDown(() {
      PickerCacheBridge.appCacheDirOverride = null;
      PickerCacheBridge.pickerCacheDirOverride = null;
      PickerCacheBridge.clearPickerCacheOverride = null;
    });

    final previous = FilePickerPlatform.instance;
    final escapedPlatformFile = _FakePlatformFile(
      name: '../../file_picker_evil/evil.txt',
      path: escapedFile.path,
      syncLength: 7,
      streamBuilder: () => Stream<Uint8List>.multi((controller) {
        escapedStreamOpened = true;
        controller.add(Uint8List.fromList([1, 2, 3]));
        controller.close();
      }),
    );
    final oversizedPlatformFile = _FakePlatformFile(
      name: 'huge.bin',
      path: oversizedFile.path,
      syncLength: HanassikStore.maxAttachmentBytes + 1,
      streamBuilder: () => Stream<Uint8List>.multi((controller) {
        oversizedStreamOpened = true;
        controller.add(Uint8List.fromList([1]));
        controller.close();
      }),
    );
    final validPlatformFile = _FakePlatformFile(
      name: 'ok.png',
      path: validFile.path,
      syncLength: validFile.lengthSync(),
      streamBuilder: () => Stream.value(base64Decode(_oneByOnePngBase64)),
    );
    final picker = TestFilePicker(
      filesToReturn: [
        escapedPlatformFile,
        oversizedPlatformFile,
        validPlatformFile,
      ],
    );
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await startRunForAttachmentTest(tester);
      await tapAttachAndSettle(tester);
      for (var attempt = 0;
          attempt < 20 && find.byType(RawImage).evaluate().isEmpty;
          attempt++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump();
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }

    expect(escapedStreamOpened, isFalse);
    expect(escapedPlatformFile.readAsByteStreamCalled, isFalse);
    expect(oversizedStreamOpened, isFalse);
    expect(oversizedPlatformFile.readAsByteStreamCalled, isFalse);
    expect(validPlatformFile.readAsByteStreamCalled, isTrue);
    expect(validPlatformFile.readAsBytesCalled, isFalse);
    expect(picker.clearTemporaryFilesCount, 1);
    expect(nativeClearCount, 1);
    expect(validFile.existsSync(), isFalse);
    expect(oversizedFile.existsSync(), isFalse);
    // Out-of-boundary sibling cache files outside file_picker must remain untouched.
    expect(escapedFile.existsSync(), isTrue);
    expect(find.text('ok.png'), findsOneWidget);
    expect(find.text('evil.txt'), findsNothing);
    expect(find.text('huge.bin'), findsNothing);
    expect(find.text('첨부파일 1개를 추가하고 2개는 제외했습니다.'), findsOneWidget);

    final preview = tester.widget<RawImage>(find.byType(RawImage));
    expect(preview.image, isNotNull);
    expect(
      preview.image!.width,
      lessThanOrEqualTo(HanassikStore.maxPreviewWidth),
    );
    expect(
      preview.image!.height,
      lessThanOrEqualTo(HanassikStore.maxPreviewHeight),
    );
  });

  testWidgets(
      'fails closed on Android when pickerCacheDir is unavailable for attachments and backup import',
      (tester) async {
    final tempDir = Directory.systemTemp.createTempSync('hanassik_failclosed_');
    final diskFile = File('${tempDir.path}/secret.txt')
      ..writeAsStringSync('secret');
    final backupFile = File('${tempDir.path}/backup.json')
      ..writeAsStringSync('{}');
    addTearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    var diskStreamOpened = false;
    var malformedUriStreamOpened = false;
    var backupStreamOpened = false;

    PickerCacheBridge.pickerCacheDirOverride = () async => null;
    addTearDown(() {
      PickerCacheBridge.pickerCacheDirOverride = null;
    });

    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = TestFilePicker(
      filesToReturn: [
        _FakePlatformFile(
          name: 'secret.txt',
          path: diskFile.path,
          syncLength: 6,
          streamBuilder: () => Stream<Uint8List>.multi((controller) {
            diskStreamOpened = true;
            controller.add(Uint8List.fromList([1, 2, 3]));
            controller.close();
          }),
        ),
        _FakePlatformFile(
          name: 'host-uri.txt',
          customUri: Uri.parse('file://evil.example/share/secret.txt'),
          syncLength: 6,
          streamBuilder: () => Stream<Uint8List>.multi((controller) {
            malformedUriStreamOpened = true;
            controller.add(Uint8List.fromList([4, 5, 6]));
            controller.close();
          }),
        ),
        _FakePlatformFile(
          name: 'stream-only.txt',
          syncLength: 3,
          streamBuilder: () => Stream.value(Uint8List.fromList([7, 8, 9])),
        ),
      ],
      fileToReturn: _FakePlatformFile(
        name: 'backup.json',
        path: backupFile.path,
        syncLength: 2,
        streamBuilder: () => Stream<Uint8List>.multi((controller) {
          backupStreamOpened = true;
          controller.add(Uint8List.fromList([123, 125]));
          controller.close();
        }),
      ),
    );
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await startRunForAttachmentTest(tester);
      await tapAttachAndSettle(tester);

      expect(tester.takeException(), isNull);
      expect(diskStreamOpened, isFalse);
      expect(malformedUriStreamOpened, isFalse);
      expect(find.text('secret.txt'), findsNothing);
      expect(find.text('host-uri.txt'), findsNothing);
      expect(find.text('stream-only.txt'), findsOneWidget);
      expect(find.text('첨부파일 1개를 추가하고 2개는 제외했습니다.'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('데이터 백업 및 복원'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('백업 파일에서 가져오기'));
      await tester.pumpAndSettle();

      expect(backupStreamOpened, isFalse);
      expect(find.text('지원되는 하나씩 백업 파일을 선택하세요.'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(CupertinoAlertDialog),
          matching: find.text('확인'),
        ),
      );
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
      'accepts valid file after skipped oversized file when only one attachment slot remains',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final prefs = _ControlledSharedPreferences();
    final store = HanassikStore(prefs);
    await store.startRun(WorkTemplate(id: 't1', title: '슬롯 확인', steps: ['1']));
    final runId = store.runs.single.id;
    await store.addAttachments(runId, [
      for (var i = 1; i <= 4; i++)
        WorkAttachment(
          id: 'existing-$i',
          name: 'existing-$i.txt',
          dataBase64: base64Encode([i]),
        ),
    ]);

    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = TestFilePicker(
      filesToReturn: [
        _FakePlatformFile(
          name: 'oversized.bin',
          syncLength: HanassikStore.maxAttachmentBytes + 1,
          streamBuilder: () => Stream.value(Uint8List.fromList([1])),
        ),
        _FakePlatformFile(
          name: 'valid.txt',
          syncLength: 3,
          streamBuilder: () => Stream.value(Uint8List.fromList([1, 2, 3])),
        ),
      ],
    );
    addTearDown(() => FilePickerPlatform.instance = previous);

    await tester.pumpWidget(wrapHome(store));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('첨부'));
    await tapAttachAndSettle(tester);

    expect(find.text('valid.txt'), findsOneWidget);
    expect(find.text('oversized.bin'), findsNothing);
    expect(find.text('첨부파일 1개를 추가하고 1개는 제외했습니다.'), findsOneWidget);
    expect(store.runs.single.attachments.length, 5);
  });

  testWidgets('starts a checklist run from a saved template', (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    expect(find.text('진행 중인 업무가 없습니다'), findsOneWidget);

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();

    expect(find.text('신규 고객 온보딩'), findsOneWidget);

    await tester.tap(find.text('이 템플릿으로 시작'));
    await tester.pumpAndSettle();
    expect(find.text('진행 업무 시작'), findsOneWidget);
    expect(find.byKey(const Key('run_title_field')), findsOneWidget);

    await _tapVisible(tester, find.text('시작'));

    expect(find.text('"신규 고객 온보딩" 업무를 시작했습니다.'), findsOneWidget);
    expect(find.text('현재 진행 상황'), findsOneWidget);
    expect(find.text('템플릿: 신규 고객 온보딩'), findsOneWidget);
    expect(find.text('남은 항목 5개'), findsOneWidget);
    expect(find.text('다음 할 일'), findsOneWidget);
    expect(find.text('진행 중 1개'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && (widget.data?.endsWith(' 시작') ?? false),
      ),
      findsOneWidget,
    );
    expect(find.byType(CupertinoCheckbox), findsNWidgets(5));

    await _tapVisible(tester, find.text('다음 항목 완료'));

    expect(find.text('1/5 완료'), findsOneWidget);
    expect(find.text('남은 항목 4개'), findsOneWidget);
  });

  testWidgets('clears completed runs after confirmation', (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('이 템플릿으로 시작'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('시작'));

    for (var index = 0; index < 5; index++) {
      await _tapVisible(tester, find.text('다음 항목 완료'));
    }
    await tester.drag(
      find.byKey(const PageStorageKey('runs_view')),
      const Offset(0, 650),
    );
    await tester.pumpAndSettle();

    expect(find.text('완료된 업무 1개'), findsOneWidget);
    expect(find.textContaining('종료'), findsOneWidget);

    await _tapVisible(tester, find.text('완료 기록 정리'));

    expect(find.text('완료된 업무 삭제'), findsOneWidget);

    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();

    expect(find.text('완료된 업무 1개'), findsOneWidget);

    await _tapVisible(tester, find.text('완료 기록 정리'));
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();

    expect(find.text('완료된 업무 1개'), findsNothing);
    expect(find.text('진행 중인 업무가 없습니다'), findsOneWidget);
    expect(find.text('완료된 업무 1개를 삭제했습니다.'), findsOneWidget);
  });

  testWidgets('shows a recovery notice for corrupted local data',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      'hanassik.templates': 'not-json',
    });

    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    expect(find.text('일부 저장 데이터가 손상되어 사용할 수 있는 항목만 복구했습니다.'), findsOneWidget);

    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();

    expect(find.text('일부 저장 데이터가 손상되어 사용할 수 있는 항목만 복구했습니다.'), findsNothing);
  });

  testWidgets('starts a run with helpdesk metadata and priority',
      (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('이 템플릿으로 시작'));
    await tester.pumpAndSettle();

    await _enterRunField(tester, 'run_title_field', '김하나 고객 온보딩');
    await _enterRunField(tester, 'run_ticket_field', 'HD-1024');
    await _enterRunField(tester, 'run_requester_field', '재무팀 김하나');
    await _enterRunField(tester, 'run_asset_field', 'PC-042');
    await _tapVisible(tester, find.text('높음'));
    await _enterRunField(tester, 'run_note_field', '업무 시간 중 원격 지원 예정');
    await _tapVisible(tester, find.text('시작'));

    expect(find.text('"김하나 고객 온보딩" 업무를 시작했습니다.'), findsOneWidget);
    expect(find.text('김하나 고객 온보딩'), findsOneWidget);
    expect(find.text('템플릿: 신규 고객 온보딩'), findsOneWidget);
    expect(find.textContaining('HD-1024'), findsOneWidget);
    expect(find.textContaining('재무팀 김하나'), findsOneWidget);
    expect(find.textContaining('PC-042'), findsOneWidget);
    expect(find.textContaining('높음'), findsOneWidget);
    expect(find.text('업무 시간 중 원격 지원 예정'), findsOneWidget);
  });

  testWidgets('edits active run details and priority', (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('이 템플릿으로 시작'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('시작'));
    await _tapVisible(tester, find.bySemanticsLabel('업무 정보 수정'));

    expect(find.text('진행 업무 수정'), findsOneWidget);

    await _enterRunField(tester, 'run_title_field', '김하나 고객 재방문');
    await _enterRunField(tester, 'run_ticket_field', 'HD-1059');
    await _tapVisible(tester, find.text('긴급'));
    await _enterRunField(tester, 'run_note_field', '오전 방문 후 사진 첨부 예정');
    await _tapVisible(tester, find.text('저장'));

    expect(find.text('"김하나 고객 재방문" 업무 정보를 수정했습니다.'), findsOneWidget);
    expect(find.text('김하나 고객 재방문'), findsOneWidget);
    expect(find.textContaining('HD-1059'), findsOneWidget);
    expect(find.textContaining('우선순위 긴급'), findsOneWidget);
    expect(find.text('오전 방문 후 사진 첨부 예정'), findsOneWidget);
    expect(find.text('진행 업무 수정'), findsNothing);
  });

  testWidgets('filters, resumes and explicitly deletes a waiting run',
      (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await _tapVisible(tester, find.text('템플릿'));
    await _tapVisible(tester, find.text('이 템플릿으로 시작'));
    await _enterRunField(tester, 'run_title_field', '프린터 연결 점검');
    await _enterRunField(tester, 'run_ticket_field', 'HD-340');
    await _tapVisible(tester, find.text('시작'));

    final runTitle = find.text('프린터 연결 점검');
    final actions = find.bySemanticsLabel('업무 작업');
    await _tapVisible(tester, actions);
    await _tapVisible(tester, find.text('대기로 전환'));
    expect(find.text('대기 · 우선순위 보통'), findsOneWidget);
    await tester.tap(find.byKey(const Key('run_filter_active')));
    await tester.pumpAndSettle();
    expect(runTitle, findsNothing);
    await tester.tap(find.byKey(const Key('run_filter_waiting')));
    await tester.pumpAndSettle();
    expect(runTitle, findsOneWidget);

    final search = find.byKey(const Key('run_search_field'));
    await tester.enterText(search, 'HD-341');
    await tester.pumpAndSettle();
    expect(runTitle, findsNothing);
    await tester.enterText(search, 'hd-340');
    await tester.pumpAndSettle();
    expect(runTitle, findsOneWidget);

    await _tapVisible(tester, actions);
    await _tapVisible(tester, find.text('진행 재개'));
    expect(runTitle, findsNothing);
    await tester.tap(find.byKey(const Key('run_filter_active')));
    await tester.pumpAndSettle();
    expect(runTitle, findsOneWidget);
    expect(find.text('진행 중 · 우선순위 보통'), findsOneWidget);

    final delete = find.text('업무 삭제');
    await _tapVisible(tester, actions);
    await _tapVisible(tester, delete);
    expect(find.text('진행 업무 삭제'), findsOneWidget);
    await _tapVisible(tester, find.text('취소'));
    expect(runTitle, findsOneWidget);
    await _tapVisible(tester, actions);
    await _tapVisible(tester, delete);
    await _tapVisible(tester, find.text('삭제'));
    expect(runTitle, findsNothing);
    expect(find.text('진행 중인 업무가 없습니다'), findsOneWidget);
  });

  testWidgets('creates a custom template', (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create_template_button')));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byKey(const Key('template_title_field')), '월말 정산');
    await tester.enterText(
        find.byKey(const Key('template_step_field_0')), '자료 수집');
    await tester.enterText(
        find.byKey(const Key('template_step_field_1')), '금액 대조');
    await tester.enterText(
        find.byKey(const Key('template_step_field_2')), '보고서 공유');

    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();

    expect(find.text('월말 정산'), findsOneWidget);
    expect(find.text('1. 자료 수집'), findsOneWidget);
    expect(find.text('2. 금액 대조'), findsOneWidget);
    expect(find.text('3. 보고서 공유'), findsOneWidget);
  });

  testWidgets(
      'rejects control-only template input and sanitizes run title feedback',
      (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create_template_button')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('template_title_field')),
      '\u202E\x00',
    );
    await tester.enterText(
      find.byKey(const Key('template_step_field_0')),
      '\u202E',
    );
    await _tapVisible(tester, find.byKey(const Key('save_template_button')));

    expect(find.text('업무 템플릿 만들기'), findsOneWidget);
    expect(find.text('템플릿 이름을 입력하세요.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('template_title_field')),
      '정상 템플릿',
    );
    await _tapVisible(tester, find.byKey(const Key('save_template_button')));

    expect(find.text('업무 템플릿 만들기'), findsOneWidget);
    expect(find.text('최소 1개 항목이 필요합니다.'), findsOneWidget);

    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('이 템플릿으로 시작'));
    await tester.pumpAndSettle();

    await _enterRunField(tester, 'run_title_field', '업무\u202E제목');
    await _tapVisible(tester, find.byKey(const Key('save_run_details_button')));

    expect(find.text('"업무제목" 업무를 시작했습니다.'), findsOneWidget);
  });

  testWidgets(
      'reordering template steps preserves controller text via ObjectKey',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create_template_button')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('template_title_field')),
      '순서 변경 템플릿',
    );
    await tester.enterText(
      find.byKey(const Key('template_step_field_0')),
      '첫 번째',
    );
    await tester.enterText(
      find.byKey(const Key('template_step_field_1')),
      '두 번째',
    );
    await tester.enterText(
      find.byKey(const Key('template_step_field_2')),
      '세 번째',
    );

    final firstHandle =
        tester.getCenter(find.byIcon(CupertinoIcons.bars).at(0));
    final thirdHandle =
        tester.getCenter(find.byIcon(CupertinoIcons.bars).at(2));
    final gesture = await tester.startGesture(firstHandle);
    await tester.pump(const Duration(milliseconds: 50));
    final targetY = thirdHandle.dy + 100;
    const steps = 5;
    for (var i = 1; i <= steps; i++) {
      final y = firstHandle.dy + (targetY - firstHandle.dy) * (i / steps);
      await gesture.moveTo(Offset(thirdHandle.dx, y));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    await _tapVisible(tester, find.byKey(const Key('save_template_button')));

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();

    expect(find.text('순서 변경 템플릿'), findsOneWidget);
    expect(find.text('1. 두 번째'), findsOneWidget);
    expect(find.text('2. 세 번째'), findsOneWidget);
    expect(find.text('3. 첫 번째'), findsOneWidget);
  });

  testWidgets(
      'disables step drag, add, remove, and save controls while template save is pending',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final prefs = _ControlledSharedPreferences();
    final store = HanassikStore(prefs);

    await tester.pumpWidget(wrapHome(store));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create_template_button')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('template_title_field')),
      '저장 잠금 템플릿',
    );
    await tester.enterText(
      find.byKey(const Key('template_step_field_0')),
      '첫 번째',
    );
    await tester.enterText(
      find.byKey(const Key('template_step_field_1')),
      '두 번째',
    );
    await tester.enterText(
      find.byKey(const Key('template_step_field_2')),
      '세 번째',
    );

    final pendingWrite = Completer<bool>();
    prefs.writeCompleter = pendingWrite;

    await _tapVisibleNoSettle(
      tester,
      find.byKey(const Key('save_template_button')),
    );

    final addButton = tester.widget<CupertinoButton>(
      find.byKey(const Key('add_template_step_button')),
    );
    expect(addButton.onPressed, isNull);

    final saveButton = tester.widget<CupertinoButton>(
      find.byKey(const Key('save_template_button')),
    );
    expect(saveButton.onPressed, isNull);

    final removeButton = tester.widget<CupertinoButton>(
      find.descendant(
        of: find.byKey(const ValueKey('remove_template_step_0')),
        matching: find.byType(CupertinoButton),
      ),
    );
    expect(removeButton.onPressed, isNull);

    final removeIconFinder = find.descendant(
      of: find.byKey(const ValueKey('remove_template_step_0')),
      matching: find.byIcon(CupertinoIcons.minus_circle),
    );
    final removeIcon = tester.widget<Icon>(removeIconFinder);
    final removeContext = tester.element(removeIconFinder);
    expect(
      removeIcon.color?.toARGB32(),
      CupertinoColors.inactiveGray.resolveFrom(removeContext).toARGB32(),
    );
    expect(
      removeIcon.color?.toARGB32(),
      isNot(CupertinoColors.systemRed.resolveFrom(removeContext).toARGB32()),
    );

    final dragListeners = tester
        .widgetList<ReorderableDragStartListener>(
          find.byType(ReorderableDragStartListener),
        )
        .toList();
    expect(dragListeners, hasLength(3));
    expect(dragListeners.every((listener) => !listener.enabled), isTrue);

    pendingWrite.complete(true);
    await tester.pumpAndSettle();

    expect(store.templates.single.title, '저장 잠금 템플릿');
    expect(store.templates.single.steps, ['첫 번째', '두 번째', '세 번째']);
  });

  testWidgets('keeps the template sheet below the top safe area',
      (tester) async {
    const topSafeArea = 44.0;
    final topSafeAreaInPhysicalPixels =
        topSafeArea * tester.view.devicePixelRatio;
    tester.view.padding = FakeViewPadding(top: topSafeAreaInPhysicalPixels);
    tester.view.viewPadding = FakeViewPadding(top: topSafeAreaInPhysicalPixels);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create_template_button')));
    await tester.pumpAndSettle();

    final sheetTop = tester.getTopLeft(find.text('업무 템플릿 만들기')).dy;

    expect(sheetTop, greaterThanOrEqualTo(topSafeArea));
  });

  testWidgets('saves a template when any checklist item has text',
      (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create_template_button')));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byKey(const Key('template_title_field')), '첫 칸 비움');
    await tester.enterText(
        find.byKey(const Key('template_step_field_1')), '두 번째 항목');

    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();

    expect(find.text('첫 칸 비움'), findsOneWidget);
    expect(find.text('1. 두 번째 항목'), findsOneWidget);
    expect(find.text('최소 1개 항목이 필요합니다.'), findsNothing);
  });

  testWidgets('removes checklist item fields while creating a template',
      (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create_template_button')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('template_step_field_2')),
      findsOneWidget,
    );

    final secondRemoveButton = find.byKey(const Key('remove_template_step_1'));
    await tester.ensureVisible(secondRemoveButton);
    await tester.tap(secondRemoveButton);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('template_step_field_0')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('template_step_field_1')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('template_step_field_2')), findsNothing);
  });

  testWidgets('edits an existing template', (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('수정'));
    await tester.pumpAndSettle();

    expect(find.text('업무 템플릿 수정'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('template_title_field')),
      '수정된 온보딩',
    );
    await tester.enterText(
      find.byKey(const Key('template_step_field_0')),
      '수정된 첫 단계',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    final updateButton = find.byKey(const Key('save_template_button'));
    await tester.ensureVisible(updateButton);
    await tester.pumpAndSettle();
    await tester.tap(updateButton);
    await tester.pumpAndSettle();

    expect(find.text('수정된 온보딩'), findsOneWidget);
    expect(find.text('1. 수정된 첫 단계'), findsOneWidget);
    expect(find.text('신규 고객 온보딩'), findsNothing);
  });

  testWidgets('requires confirmation before deleting a template',
      (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();

    final templateDismissible = find.ancestor(
      of: find.text('신규 고객 온보딩'),
      matching: find.byType(Dismissible),
    );

    await tester.drag(templateDismissible, const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(find.text('템플릿 삭제'), findsOneWidget);

    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();

    expect(find.text('신규 고객 온보딩'), findsOneWidget);

    await tester.drag(templateDismissible, const Offset(-500, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();

    expect(find.text('저장된 템플릿이 없습니다'), findsOneWidget);
  });

  testWidgets(
      'reopening app with a note-free run does not show recovery banner',
      (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('이 템플릿으로 시작'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('시작'));

    await tester.pumpWidget(HanassikApp(key: UniqueKey()));
    await tester.pumpAndSettle();

    expect(find.text('신규 고객 온보딩'), findsOneWidget);
    expect(find.text('일부 저장 데이터가 손상되어 사용할 수 있는 항목만 복구했습니다.'), findsNothing);
  });

  testWidgets(
      'keeps template and run cards intact when swipe deletion fails or is delayed',
      (tester) async {
    final prefs = _ControlledSharedPreferences();
    final store = HanassikStore(prefs);
    await store.addTemplate('삭제 테스트 템플릿', ['단계 1']);
    await store.startRun(
      WorkTemplate(id: 't1', title: '삭제 테스트 업무', steps: ['단계 1']),
    );
    prefs.failWrites = true;

    await tester.pumpWidget(wrapHome(store));
    await tester.pumpAndSettle();

    final runDismissible = find.ancestor(
      of: find.text('삭제 테스트 업무'),
      matching: find.byType(Dismissible),
    );
    await tester.ensureVisible(runDismissible);
    await tester.pumpAndSettle();
    await tester.drag(runDismissible, const Offset(-500, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    store.notifyListeners();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('진행 업무를 삭제하지 못했습니다.'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.text('삭제 테스트 업무'), findsOneWidget);

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();

    final templateDismissible = find.ancestor(
      of: find.text('삭제 테스트 템플릿'),
      matching: find.byType(Dismissible),
    );
    await tester.ensureVisible(templateDismissible);
    await tester.pumpAndSettle();
    await tester.drag(templateDismissible, const Offset(-500, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    store.notifyListeners();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('템플릿을 삭제하지 못했습니다.'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.text('삭제 테스트 템플릿'), findsOneWidget);

    await tester.tap(find.text('진행 업무'));
    await tester.pumpAndSettle();

    prefs.failWrites = false;
    final pendingWrite = Completer<bool>();
    prefs.writeCompleter = pendingWrite;

    await tester.ensureVisible(runDismissible);
    await tester.pumpAndSettle();
    await tester.drag(runDismissible, const Offset(-500, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    store.notifyListeners();
    await tester.pump();

    expect(tester.takeException(), isNull);

    pendingWrite.complete(true);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('삭제 테스트 업무'), findsNothing);
  });

  testWidgets(
      'removing a focused step field during IME input does not dispose controller early',
      (tester) async {
    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create_template_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('template_step_field_1')));
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '가',
        selection: TextSelection.collapsed(offset: 1),
        composing: TextRange(start: 0, end: 1),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('remove_template_step_1')));
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('template_step_field_1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('remove_template_step_1')));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'abc',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('template_step_field_1')), findsNothing);
  });

  testWidgets(
      'validates off-screen template title instead of silently discarding steps',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const HanassikApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create_template_button')));
    await tester.pumpAndSettle();

    final listFinder = find.descendant(
      of: find.byType(AddTemplateSheet),
      matching: find.byType(CustomScrollView),
    );
    final addButton = find.byKey(const Key('add_template_step_button'));
    for (var i = 0; i < 12; i++) {
      await tester.drag(listFinder, const Offset(0, -300));
      await tester.pump();
      await tester.ensureVisible(addButton);
      await tester.tap(addButton);
      await tester.pump();
    }

    await tester.drag(listFinder, const Offset(0, -500));
    await tester.pump();
    final step15 = find.byKey(const Key('template_step_field_14'));
    await tester.ensureVisible(step15);
    await tester.enterText(step15, '마지막 단계');
    await tester.drag(listFinder, const Offset(0, -500));
    await tester.pump();

    expect(find.byKey(const Key('template_title_field')), findsNothing);

    final saveButton = find.byKey(const Key('save_template_button'));
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(find.text('업무 템플릿 만들기'), findsOneWidget);
    expect(find.text('템플릿 이름을 입력하세요.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('template_title_field')),
      '긴 체크리스트',
    );
    for (var i = 0; i < 5; i++) {
      await tester.drag(listFinder, const Offset(0, -500));
      await tester.pump();
    }
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();

    expect(find.text('긴 체크리스트'), findsOneWidget);
    expect(find.text('1. 마지막 단계'), findsOneWidget);
  });

  testWidgets(
      'dismissing template or run sheets during async save does not pop home screen',
      (tester) async {
    final prefs = _ControlledSharedPreferences();
    final store = HanassikStore(prefs);
    await store.addTemplate('기본 템플릿', ['단계 1']);

    await tester.pumpWidget(wrapHome(store));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create_template_button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('template_title_field')),
      '지연 저장 템플릿',
    );
    await tester.enterText(
      find.byKey(const Key('template_step_field_0')),
      '단계 1',
    );

    final templateWrite = Completer<bool>();
    prefs.writeCompleter = templateWrite;
    await _tapVisibleNoSettle(
      tester,
      find.byKey(const Key('save_template_button')),
    );

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump(const Duration(milliseconds: 50));
    templateWrite.complete(true);
    await tester.pumpAndSettle();

    expect(find.text('하나씩'), findsOneWidget);

    prefs.writeCompleter = null;
    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('이 템플릿으로 시작').first);
    await tester.pumpAndSettle();

    final runWrite = Completer<bool>();
    prefs.writeCompleter = runWrite;
    await _tapVisibleNoSettle(
      tester,
      find.byKey(const Key('save_run_details_button')),
    );

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump(const Duration(milliseconds: 50));
    runWrite.complete(true);
    await tester.pumpAndSettle();

    expect(find.text('하나씩'), findsOneWidget);
  });

  testWidgets(
      'skips unreadable attachment stream without aborting remaining valid files',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = _ControlledSharedPreferences();
    final store = HanassikStore(prefs);
    await store.startRun(WorkTemplate(id: 't1', title: '첨부 업무', steps: ['1']));

    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = TestFilePicker(
      filesToReturn: [
        _FakePlatformFile(
          name: 'broken.txt',
          syncLength: 3,
          streamBuilder: () => Stream<Uint8List>.error(
            const FileSystemException('unreadable'),
          ),
        ),
        _FakePlatformFile(
          name: 'good.txt',
          syncLength: 3,
          streamBuilder: () => Stream.value(Uint8List.fromList([1, 2, 3])),
        ),
      ],
    );
    addTearDown(() => FilePickerPlatform.instance = previous);

    await tester.pumpWidget(wrapHome(store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('첨부'));
    await tester.pumpAndSettle();

    expect(find.text('good.txt'), findsOneWidget);
    expect(find.text('broken.txt'), findsNothing);
    expect(find.text('첨부파일 1개를 추가하고 1개는 제외했습니다.'), findsOneWidget);
  });

  testWidgets(
      'guards duplicate attach taps, reports save errors accurately, and ignores duplicate delete taps',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = _ControlledSharedPreferences();
    final store = HanassikStore(prefs);
    await store.startRun(WorkTemplate(id: 't1', title: '첨부 업무', steps: ['1']));

    final pickCompleter = Completer<List<PlatformFile>>();
    final picker = TestFilePicker(onPick: () => pickCompleter.future);
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    await tester.pumpWidget(wrapHome(store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('첨부'));
    await tester.pump();
    await tester.tap(find.text('첨부'));
    await tester.pump();

    pickCompleter.complete(const []);
    await tester.pumpAndSettle();
    expect(picker.pickFilesCallCount, 1);

    prefs.failWrites = true;
    FilePickerPlatform.instance = TestFilePicker(
      filesToReturn: [
        _FakePlatformFile(
          name: 'ok.txt',
          syncLength: 3,
          streamBuilder: () => Stream.value(Uint8List.fromList([1, 2, 3])),
        ),
      ],
    );
    await tester.tap(find.text('첨부'));
    await tester.pumpAndSettle();
    expect(find.text('첨부파일을 저장하지 못했습니다.'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();

    prefs.failWrites = false;
    await store.addAttachments(store.runs.single.id, [
      WorkAttachment(
        id: 'att-del',
        name: 'delete-me.txt',
        dataBase64: base64Encode([1, 2, 3]),
      ),
    ]);
    await tester.pumpAndSettle();

    final deleteWrite = Completer<bool>();
    prefs.writeCompleter = deleteWrite;
    await tester.tap(find.bySemanticsLabel('첨부파일 삭제'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('첨부파일 삭제'));
    await tester.pump();

    deleteWrite.complete(true);
    await tester.pumpAndSettle();

    expect(find.text('delete-me.txt'), findsNothing);
    expect(find.text('첨부파일을 삭제하지 못했습니다.'), findsNothing);
  });

  testWidgets(
      'renders empty state and compact mobile screens without layout overflow',
      (tester) async {
    tester.view.physicalSize = const Size(640, 260);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final emptyStore = HanassikStore(_ControlledSharedPreferences());
    await tester.pumpWidget(wrapHome(emptyStore));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('진행 중인 업무가 없습니다'), findsOneWidget);

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('템플릿 보기'), findsOneWidget);

    // Compact 360x640 phone viewport with active runs, completed runs, and templates.
    tester.view.physicalSize = const Size(360, 640);
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);

    final store = HanassikStore(_ControlledSharedPreferences());
    await store.addTemplate('긴 이름의 반복 업무 템플릿 확인', ['첫 번째 체크 항목', '두 번째 체크 항목']);
    final template = store.templates.single;
    await store.startRun(template, title: '진행 중인 긴 업무 제목', note: '테스트 메모');
    await store.startRun(template, title: '완료된 긴 업무 제목');
    final completedRunId = store.runs.first.id;
    await store.toggleStep(completedRunId, 0, true);
    await store.toggleStep(completedRunId, 1, true);

    await tester.pumpWidget(wrapHome(store));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final runsScrollable = find.descendant(
      of: find.byKey(const PageStorageKey('runs_view')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('완료 기록 정리'),
      250,
      scrollable: runsScrollable,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('완료된 업무 1개'), findsOneWidget);
    expect(find.text('완료 기록 정리'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('완료된 긴 업무 제목'),
      250,
      scrollable: runsScrollable,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('완료된 긴 업무 제목'), findsOneWidget);

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('긴 이름의 반복 업무 템플릿 확인'), findsOneWidget);
    expect(find.text('이 템플릿으로 시작'), findsOneWidget);
  });

  testWidgets(
      'aborts attachment save cleanly and cleans temp files if run is deleted while picking',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tempCache =
        Directory.systemTemp.createTempSync('hanassik_disappear_');
    final pickerDir = Directory('${tempCache.path}/file_picker/9001')
      ..createSync(recursive: true);
    final pickedFile = File('${pickerDir.path}/late.txt')
      ..writeAsStringSync('late');
    addTearDown(() {
      if (tempCache.existsSync()) {
        tempCache.deleteSync(recursive: true);
      }
    });

    var nativeClearCount = 0;
    PickerCacheBridge.appCacheDirOverride = () async => tempCache.path;
    PickerCacheBridge.pickerCacheDirOverride =
        () async => '${tempCache.path}/file_picker';
    PickerCacheBridge.clearPickerCacheOverride = () async {
      nativeClearCount++;
      clearTemporaryDirectoryWithinRoot('${tempCache.path}/file_picker');
      return true;
    };
    addTearDown(() {
      PickerCacheBridge.appCacheDirOverride = null;
      PickerCacheBridge.pickerCacheDirOverride = null;
      PickerCacheBridge.clearPickerCacheOverride = null;
    });

    final prefs = _ControlledSharedPreferences();
    final store = HanassikStore(prefs);
    await store.startRun(WorkTemplate(id: 't1', title: '남은 업무', steps: ['1']));
    await store.startRun(WorkTemplate(id: 't2', title: '삭제될 업무', steps: ['1']));
    final deletedRunId = store.runs.first.id;
    final remainingRunId = store.runs.last.id;

    final pickCompleter = Completer<List<PlatformFile>>();
    final lateFile = _FakePlatformFile(
      name: 'late.txt',
      path: pickedFile.path,
      syncLength: 4,
      streamBuilder: () => Stream.value(Uint8List.fromList([1, 2, 3, 4])),
    );
    final picker = TestFilePicker(onPick: () => pickCompleter.future);
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(wrapHome(store));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('첨부').first);
      await tester.tap(find.text('첨부').first);
      await tester.pump();

      await store.deleteRun(deletedRunId);
      await tester.pump();

      pickCompleter.complete([lateFile]);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();

      expect(lateFile.readAsByteStreamCalled, isFalse);
      expect(picker.clearTemporaryFilesCount, 1);
      expect(nativeClearCount, 1);
      expect(pickedFile.existsSync(), isFalse);
      expect(store.runs.map((run) => run.id).toList(), [remainingRunId]);
      expect(store.runs.single.attachments, isEmpty);
      expect(find.text('첨부파일을 저장하지 못했습니다.'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(CupertinoAlertDialog),
          matching: find.text('확인'),
        ),
      );
      await tester.pumpAndSettle();

      FilePickerPlatform.instance = TestFilePicker(
        filesToReturn: [
          _FakePlatformFile(
            name: 'after.txt',
            syncLength: 2,
            streamBuilder: () => Stream.value(Uint8List.fromList([7, 8])),
          ),
        ],
      );
      await tapAttachAndSettle(tester);

      expect(store.runs.single.attachments.single.name, 'after.txt');
      expect(find.text('after.txt'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
      'exports and imports Android JSON backup v2 with cache boundary check and cleanup',
      (tester) async {
    final tempCache = Directory.systemTemp.createTempSync('hanassik_backup_');
    final pickerDir = Directory('${tempCache.path}/file_picker/55')
      ..createSync(recursive: true);
    final siblingDir = Directory('${tempCache.path}/file_picker_evil')
      ..createSync(recursive: true);
    final validBackupFile = File('${pickerDir.path}/backup.json');
    final escapedBackupFile = File('${siblingDir.path}/backup.json')
      ..writeAsStringSync('{}');
    addTearDown(() {
      if (tempCache.existsSync()) {
        tempCache.deleteSync(recursive: true);
      }
    });

    var nativeClearCount = 0;
    PickerCacheBridge.appCacheDirOverride = () async => tempCache.path;
    PickerCacheBridge.pickerCacheDirOverride =
        () async => '${tempCache.path}/file_picker';
    PickerCacheBridge.clearPickerCacheOverride = () async {
      nativeClearCount++;
      clearTemporaryDirectoryWithinRoot('${tempCache.path}/file_picker');
      return true;
    };
    addTearDown(() {
      PickerCacheBridge.appCacheDirOverride = null;
      PickerCacheBridge.pickerCacheDirOverride = null;
      PickerCacheBridge.clearPickerCacheOverride = null;
    });

    final source = await HanassikStore.load();
    await source.saveStaff(code: 'BK-01', name: '백업 직원');
    await source.startRun(source.templates.first, title: '백업 업무');
    final exportedBytes = source.exportBackup();
    validBackupFile.writeAsBytesSync(exportedBytes);

    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      'hanassik.templates': '[]',
    });
    final target = await HanassikStore.load();
    final previous = FilePickerPlatform.instance;
    final exportPicker = TestFilePicker(
      saveUriToReturn: Uri.parse('content://downloads/hanassik.json'),
    );
    FilePickerPlatform.instance = exportPicker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(wrapHome(target));
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('데이터 백업 및 복원'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('백업 파일 저장'));
      await tester.pumpAndSettle();

      expect(exportPicker.saveFileCallCount, 1);
      expect(exportPicker.lastSavedMimeType, 'application/json');
      expect(exportPicker.lastSavedFileName, endsWith('.json'));
      expect(find.text('백업 파일을 저장했습니다.'), findsOneWidget);

      // Escaped backup outside pickerCacheDir is rejected without opening stream
      var escapedStreamOpened = false;
      final escapedPicker = TestFilePicker(
        fileToReturn: _FakePlatformFile(
          name: 'backup.json',
          path: escapedBackupFile.path,
          syncLength: 2,
          streamBuilder: () => Stream<Uint8List>.multi((controller) {
            escapedStreamOpened = true;
            controller.add(Uint8List.fromList([123, 125]));
            controller.close();
          }),
        ),
      );
      FilePickerPlatform.instance = escapedPicker;

      await tester.tap(find.bySemanticsLabel('데이터 백업 및 복원'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('백업 파일에서 가져오기'));
      await tester.pumpAndSettle();

      expect(escapedStreamOpened, isFalse);
      expect(find.text('지원되는 하나씩 백업 파일을 선택하세요.'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(CupertinoAlertDialog),
          matching: find.text('확인'),
        ),
      );
      await tester.pumpAndSettle();
      expect(escapedPicker.clearTemporaryFilesCount, 1);
      expect(nativeClearCount, 1);

      // Valid backup inside pickerCacheDir imports and cleans temp cache
      final importPicker = TestFilePicker(
        fileToReturn: _FakePlatformFile(
          name: 'backup.json',
          path: validBackupFile.path,
          syncLength: exportedBytes.length,
          streamBuilder: () => Stream.value(exportedBytes),
        ),
      );
      FilePickerPlatform.instance = importPicker;

      await tester.tap(find.bySemanticsLabel('데이터 백업 및 복원'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('백업 파일에서 가져오기'));
      await tester.pumpAndSettle();

      expect(importPicker.pickFileCallCount, 1);
      expect(importPicker.clearTemporaryFilesCount, 1);
      expect(nativeClearCount, 2);
      expect(validBackupFile.existsSync(), isFalse);
      expect(target.staff.single.name, '백업 직원');
      expect(target.runs.single.title, '백업 업무');
      expect(
        find.text('템플릿 1개, 업무 1개, 직원 1명, 자산 0개를 가져왔습니다.'),
        findsOneWidget,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('saves an attachment on Android with sanitized filename',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.4\n'));
    final store = await HanassikStore.load();
    await store.startRun(
      WorkTemplate(id: 't-save', title: '저장 업무', steps: ['확인']),
    );
    await store.addAttachments(store.runs.single.id, [
      WorkAttachment(
        id: 'att-save',
        name: '../../report.pdf',
        dataBase64: base64Encode(pdfBytes),
        mimeType: 'application/pdf',
      ),
    ]);

    final previous = FilePickerPlatform.instance;
    final picker = TestFilePicker(
      saveUriToReturn: Uri.parse('content://downloads/report.pdf'),
    );
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(wrapHome(store));
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('첨부파일 report.pdf 저장'));
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }

    expect(picker.saveFileCallCount, 1);
    expect(picker.lastSavedFileName, 'report.pdf');
    expect(picker.lastSavedMimeType, 'application/pdf');
    expect(picker.lastSavedBytes, pdfBytes);
    expect(find.text('첨부파일을 저장했습니다.'), findsOneWidget);
  });

  testWidgets('renders dark mode notice toast with readable contrast',
      (tester) async {
    final store = await HanassikStore.load();
    await store.startRun(
      WorkTemplate(id: 't-dark', title: '다크 업무', steps: ['확인']),
    );

    await tester.pumpWidget(wrapHome(store, brightness: Brightness.dark));
    await tester.pumpAndSettle();

    final runDismissible = find.ancestor(
      of: find.text('다크 업무'),
      matching: find.byType(Dismissible),
    );
    await tester.ensureVisible(runDismissible);
    await tester.pumpAndSettle();
    await tester.drag(runDismissible, const Offset(-500, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final toastTextFinder = find.text('"다크 업무" 업무를 삭제했습니다.');
    expect(toastTextFinder, findsOneWidget);

    final toastText = tester.widget<Text>(toastTextFinder);
    expect(toastText.style?.color, const Color(0xFFF6F9F7));

    final toastBox = tester.widget<DecoratedBox>(
      find
          .ancestor(
            of: toastTextFinder,
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final decoration = toastBox.decoration as BoxDecoration;
    expect(decoration.color?.toARGB32(), 0xF22B3530);
  });

  testWidgets('redacts unexpected FormatException from backup file picker IO',
      (tester) async {
    final store = await HanassikStore.load();
    final previous = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(wrapHome(store));
      await tester.pumpAndSettle();

      // 1. Export: FormatException from FilePicker.saveFile is redacted.
      FilePickerPlatform.instance = TestFilePicker(
        errorToThrow: const FormatException(
          'Invalid URI /data/user/0/secret/export.json',
        ),
      );
      await tester.tap(find.bySemanticsLabel('데이터 백업 및 복원'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('백업 파일 저장'));
      await tester.pumpAndSettle();

      expect(find.text('백업 파일을 저장하지 못했습니다.'), findsOneWidget);
      expect(find.textContaining('/data/user/0/secret'), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(CupertinoAlertDialog),
          matching: find.text('확인'),
        ),
      );
      await tester.pumpAndSettle();

      // 2. Import: FormatException from FilePicker.pickFile is redacted.
      FilePickerPlatform.instance = TestFilePicker(
        errorToThrow: const FormatException(
          'Malformed path /private/var/backup.json',
        ),
      );
      await tester.tap(find.bySemanticsLabel('데이터 백업 및 복원'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('백업 파일에서 가져오기'));
      await tester.pumpAndSettle();

      expect(find.text('가져오기를 완료하지 못했습니다. 다시 시도하세요.'), findsOneWidget);
      expect(find.textContaining('/private/var/backup.json'), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(CupertinoAlertDialog),
          matching: find.text('확인'),
        ),
      );
      await tester.pumpAndSettle();

      // 3. Import: FormatException from stream read is redacted.
      FilePickerPlatform.instance = TestFilePicker(
        fileToReturn: _FakePlatformFile(
          name: 'backup.json',
          syncLength: 16,
          streamBuilder: () => Stream<Uint8List>.error(
            const FormatException('Stream decode leak content://secret/doc'),
          ),
        ),
      );
      await tester.tap(find.bySemanticsLabel('데이터 백업 및 복원'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('백업 파일에서 가져오기'));
      await tester.pumpAndSettle();

      expect(find.text('가져오기를 완료하지 못했습니다. 다시 시도하세요.'), findsOneWidget);
      expect(find.textContaining('content://secret/doc'), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(CupertinoAlertDialog),
          matching: find.text('확인'),
        ),
      );
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
      'template and run sheets reject surrogate pairs exceeding UTF-16 limit instead of silently truncating',
      (tester) async {
    final store = await HanassikStore.load();
    addTearDown(store.dispose);

    // 78 ASCII chars + 2 emojis = 80 grapheme clusters (passes maxLength: 80
    // input formatter), but 82 UTF-16 code units (> maxTitleLength: 80).
    final overTitle = '${'a' * 78}😀😀';
    expect(overTitle.length, HanassikStore.maxTitleLength + 2);

    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: AddTemplateSheet(store: store),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('template_title_field')),
      overTitle,
    );
    await tester.enterText(
      find.byKey(const ValueKey('template_step_field_0')),
      '단계 1',
    );
    await tester.pumpAndSettle();

    final countBefore = store.templates.length;
    await _tapVisible(tester, find.byKey(const Key('save_template_button')));

    expect(
      find.text('템플릿 이름은 ${HanassikStore.maxTitleLength}자까지 입력할 수 있습니다.'),
      findsOneWidget,
    );
    expect(store.templates.length, countBefore);

    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: StartRunSheet(
            store: store,
            template: store.templates.first,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _enterRunField(tester, 'run_title_field', overTitle);
    await _tapVisible(tester, find.byKey(const Key('save_run_details_button')));

    expect(
      find.text('업무 제목은 ${HanassikStore.maxTitleLength}자까지 입력할 수 있습니다.'),
      findsOneWidget,
    );
    expect(store.runs, isEmpty);
  });

  testWidgets(
      'run_note_field accepts 1000-char CRLF note and rejects 1001 sanitized chars',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await HanassikStore.load();
    addTearDown(store.dispose);

    await tester.pumpWidget(
      CupertinoApp(
        home: Builder(
          builder: (context) => CupertinoPageScaffold(
            child: Center(
              child: CupertinoButton(
                onPressed: () {
                  Navigator.of(context).push(
                    CupertinoPageRoute<void>(
                      builder: (_) => CupertinoPageScaffold(
                        child: StartRunSheet(
                          store: store,
                          template: store.templates.first,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('시트 열기'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('시트 열기'));
    await tester.pumpAndSettle();

    final noteFinder = find.byKey(const Key('run_note_field'));
    final saveButton = find.byKey(const Key('save_run_details_button'));

    // 1000 grapheme clusters (passes maxLength: 1000), 1001 UTF-16 code units.
    final overSurrogateNote = '${'a' * (HanassikStore.maxRunNoteLength - 1)}😀';
    expect(overSurrogateNote.length, HanassikStore.maxRunNoteLength + 1);
    await _enterRunField(tester, 'run_note_field', overSurrogateNote);
    await _tapVisible(tester, saveButton);

    expect(
      find.text('메모는 ${HanassikStore.maxRunNoteLength}자까지 입력할 수 있습니다.'),
      findsOneWidget,
    );
    expect(store.runs, isEmpty);

    // 1001 sanitized ASCII chars via controller bypasses input formatter.
    final overAsciiNote = 'a' * (HanassikStore.maxRunNoteLength + 1);
    tester.widget<CupertinoTextFormFieldRow>(noteFinder).controller!.text =
        overAsciiNote;
    await tester.pumpAndSettle();
    await _tapVisible(tester, saveButton);

    expect(
      find.text('메모는 ${HanassikStore.maxRunNoteLength}자까지 입력할 수 있습니다.'),
      findsOneWidget,
    );
    expect(store.runs, isEmpty);

    // 998 'a' + '\r\n' + 'b' = 1001 raw UTF-16 code units, 1000 grapheme
    // clusters, and 1000 sanitized chars after '\r\n' -> '\n' normalization.
    final crlfNote = '${'a' * (HanassikStore.maxRunNoteLength - 2)}\r\nb';
    final expectedNote = '${'a' * (HanassikStore.maxRunNoteLength - 2)}\nb';
    expect(crlfNote.length, HanassikStore.maxRunNoteLength + 1);
    expect(expectedNote.length, HanassikStore.maxRunNoteLength);

    await _enterRunField(tester, 'run_note_field', crlfNote);
    expect(
      tester.widget<CupertinoTextFormFieldRow>(noteFinder).controller!.text,
      crlfNote,
    );
    await _tapVisible(tester, saveButton);

    expect(
      find.text('메모는 ${HanassikStore.maxRunNoteLength}자까지 입력할 수 있습니다.'),
      findsNothing,
    );
    expect(store.runs, hasLength(1));
    expect(store.runs.single.note, expectedNote);
    expect(store.runs.single.note.length, HanassikStore.maxRunNoteLength);
  });

  testWidgets(
      'disables run details fields and ignores priority changes while save is pending',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = _ControlledSharedPreferences();
    final store = HanassikStore(prefs);
    addTearDown(store.dispose);
    await store.addTemplate('기본 템플릿', ['단계 1']);

    await tester.pumpWidget(wrapHome(store));
    await tester.pumpAndSettle();

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('이 템플릿으로 시작').first);
    await tester.pumpAndSettle();

    final pendingWrite = Completer<bool>();
    prefs.writeCompleter = pendingWrite;

    await _tapVisibleNoSettle(
      tester,
      find.byKey(const Key('save_run_details_button')),
    );

    for (final key in const [
      'run_title_field',
      'run_ticket_field',
      'run_requester_field',
      'run_asset_field',
      'run_note_field',
    ]) {
      expect(
        tester
            .widget<CupertinoTextField>(
              find.descendant(
                of: find.byKey(Key(key)),
                matching: find.byType(CupertinoTextField),
              ),
            )
            .enabled,
        isFalse,
      );
    }
    expect(
      tester
          .widget<CupertinoButton>(
            find.byKey(const Key('save_run_details_button')),
          )
          .onPressed,
      isNull,
    );

    final priorityFinder = find.byKey(const Key('run_priority_control'));
    expect(
      tester
          .widget<CupertinoSlidingSegmentedControl<RunPriority>>(priorityFinder)
          .groupValue,
      RunPriority.normal,
    );
    await tester.tap(
      find.descendant(
        of: priorityFinder,
        matching: find.text(RunPriority.urgent.label),
      ),
    );
    await tester.pump();
    expect(
      tester
          .widget<CupertinoSlidingSegmentedControl<RunPriority>>(priorityFinder)
          .groupValue,
      RunPriority.normal,
    );

    pendingWrite.complete(true);
    await tester.pumpAndSettle();

    expect(store.runs, hasLength(1));
    expect(store.runs.single.priority, RunPriority.normal);
  });

  testWidgets(
      'disables template title and step fields while template save is pending',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final prefs = _ControlledSharedPreferences();
    final store = HanassikStore(prefs);
    addTearDown(store.dispose);

    await tester.pumpWidget(wrapHome(store));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create_template_button')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('template_title_field')),
      '지연 저장 템플릿',
    );
    await tester.enterText(
      find.byKey(const ValueKey('template_step_field_0')),
      '단계 1',
    );
    await tester.pumpAndSettle();

    final pendingWrite = Completer<bool>();
    prefs.writeCompleter = pendingWrite;

    await _tapVisibleNoSettle(
      tester,
      find.byKey(const Key('save_template_button')),
    );

    expect(
      tester
          .widget<CupertinoTextField>(
            find.descendant(
              of: find.byKey(const Key('template_title_field')),
              matching: find.byType(CupertinoTextField),
            ),
          )
          .enabled,
      isFalse,
    );
    for (var i = 0; i < 3; i++) {
      expect(
        tester
            .widget<CupertinoTextField>(
              find.descendant(
                of: find.byKey(ValueKey('template_step_field_$i')),
                matching: find.byType(CupertinoTextField),
              ),
            )
            .enabled,
        isFalse,
      );
    }
    expect(
      tester
          .widget<CupertinoButton>(
            find.byKey(const Key('add_template_step_button')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<CupertinoButton>(
            find.byKey(const Key('save_template_button')),
          )
          .onPressed,
      isNull,
    );

    pendingWrite.complete(true);
    await tester.pumpAndSettle();

    expect(
      store.templates.any((template) => template.title == '지연 저장 템플릿'),
      isTrue,
    );
  });

  testWidgets(
      'uses label color for saving activity indicators in StartRunSheet and AddTemplateSheet in light and dark mode',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final brightness in const [Brightness.light, Brightness.dark]) {
      final expectedColor =
          brightness == Brightness.dark ? 0xFFFFFFFF : 0xFF000000;
      final prefs = _ControlledSharedPreferences();
      final store = HanassikStore(prefs);
      addTearDown(store.dispose);
      await store.addTemplate('스피너 테스트 템플릿', ['단계 1']);

      await tester.pumpWidget(
        CupertinoApp(
          key: ValueKey('spinner_${brightness.name}'),
          theme: CupertinoThemeData(brightness: brightness),
          home: AnimatedBuilder(
            animation: store,
            builder: (context, _) => HanassikHome(store: store),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // AddTemplateSheet saving spinner
      await tester.tap(find.byKey(const Key('create_template_button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('template_title_field')),
        '스피너 템플릿',
      );
      await tester.enterText(
        find.byKey(const ValueKey('template_step_field_0')),
        '단계 1',
      );
      await tester.pumpAndSettle();

      final templateWrite = Completer<bool>();
      prefs.writeCompleter = templateWrite;
      await _tapVisibleNoSettle(
        tester,
        find.byKey(const Key('save_template_button')),
      );

      final templateIndicator = tester.widget<CupertinoActivityIndicator>(
        find.byType(CupertinoActivityIndicator),
      );
      expect(templateIndicator.color?.toARGB32(), expectedColor);

      templateWrite.complete(true);
      await tester.pumpAndSettle();
      prefs.writeCompleter = null;

      // StartRunSheet (_RunDetailsSheet) saving spinner
      await tester.tap(find.text('템플릿'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('이 템플릿으로 시작').first);
      await tester.pumpAndSettle();

      final runWrite = Completer<bool>();
      prefs.writeCompleter = runWrite;
      await _tapVisibleNoSettle(
        tester,
        find.byKey(const Key('save_run_details_button')),
      );

      final runIndicator = tester.widget<CupertinoActivityIndicator>(
        find.byType(CupertinoActivityIndicator),
      );
      expect(runIndicator.color?.toARGB32(), expectedColor);

      runWrite.complete(true);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('guards duplicate taps when saving an attachment on Android',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.4\n'));
    final store = await HanassikStore.load();
    addTearDown(store.dispose);
    await store.startRun(
      WorkTemplate(id: 't-save-guard', title: '중복 저장 테스트', steps: ['확인']),
    );
    await store.addAttachments(store.runs.single.id, [
      WorkAttachment(
        id: 'att-save-guard',
        name: 'report.pdf',
        dataBase64: base64Encode(pdfBytes),
        mimeType: 'application/pdf',
      ),
    ]);

    final saveCompleter = Completer<Uri?>();
    final previous = FilePickerPlatform.instance;
    final picker = TestFilePicker(onSave: () => saveCompleter.future);
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(wrapHome(store));
      await tester.pumpAndSettle();

      final saveButton = find.bySemanticsLabel('첨부파일 report.pdf 저장');
      await tester.tap(saveButton);
      await tester.pump();
      await tester.tap(saveButton);
      await tester.pump();

      expect(picker.saveFileCallCount, 1);
      expect(find.text('첨부파일을 저장하지 못했습니다.'), findsNothing);

      saveCompleter.complete(Uri.parse('content://downloads/report.pdf'));
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }

    expect(picker.saveFileCallCount, 1);
    expect(find.text('첨부파일을 저장하지 못했습니다.'), findsNothing);
    expect(find.text('첨부파일을 저장했습니다.'), findsOneWidget);
  });

  testWidgets(
      'shows activity indicator while saving attachment on Android, resets after error, and retries successfully',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.4\n'));
    final store = await HanassikStore.load();
    addTearDown(store.dispose);
    await store.startRun(
      WorkTemplate(id: 't-save-retry', title: '저장 재시도 테스트', steps: ['확인']),
    );
    await store.addAttachments(store.runs.single.id, [
      WorkAttachment(
        id: 'att-save-retry',
        name: 'report.pdf',
        dataBase64: base64Encode(pdfBytes),
        mimeType: 'application/pdf',
      ),
    ]);

    final firstSave = Completer<Uri?>();
    var callCount = 0;
    final previous = FilePickerPlatform.instance;
    final picker = TestFilePicker(
      onSave: () {
        callCount++;
        if (callCount == 1) {
          return firstSave.future;
        }
        return Future.value(Uri.parse('content://downloads/report.pdf'));
      },
    );
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(wrapHome(store));
      await tester.pumpAndSettle();

      final tile = find.byType(AttachmentTile);
      final saveButton = find.bySemanticsLabel('첨부파일 report.pdf 저장');
      await tester.tap(saveButton);
      await tester.pump();

      expect(
        find.descendant(
          of: tile,
          matching: find.byType(CupertinoActivityIndicator),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: tile,
          matching: find.byIcon(CupertinoIcons.arrow_down_to_line),
        ),
        findsNothing,
      );

      firstSave.completeError(Exception('disk full'));
      await tester.pumpAndSettle();

      expect(find.text('첨부파일을 저장하지 못했습니다.'), findsOneWidget);
      expect(
        find.descendant(
          of: tile,
          matching: find.byType(CupertinoActivityIndicator),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: tile,
          matching: find.byIcon(CupertinoIcons.arrow_down_to_line),
        ),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(CupertinoDialogAction, '확인'));
      await tester.pumpAndSettle();

      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(picker.saveFileCallCount, 2);
      expect(find.text('첨부파일을 저장했습니다.'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
      'omits card boxShadow in dark CupertinoTheme even when platform brightness is light',
      (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(
      tester.platformDispatcher.clearPlatformBrightnessTestValue,
    );

    final store = await HanassikStore.load();
    addTearDown(store.dispose);
    await store.startRun(store.templates.first, title: '다크 카드 그림자 점검');

    await tester.pumpWidget(wrapHome(store, brightness: Brightness.dark));
    await tester.pumpAndSettle();

    final cardDecoratedBox = find.descendant(
      of: find.byType(RunCard),
      matching: find.byWidgetPredicate((widget) {
        if (widget is! DecoratedBox) return false;
        final decoration = widget.decoration;
        return decoration is BoxDecoration &&
            decoration.borderRadius == BorderRadius.circular(14);
      }),
    );
    expect(cardDecoratedBox, findsWidgets);
    for (final box in tester.widgetList<DecoratedBox>(cardDecoratedBox)) {
      final decoration = box.decoration as BoxDecoration;
      expect(decoration.boxShadow, isNull);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'rejects 0-byte Android backup file as unsupported backup instead of size limit exceeded',
      (tester) async {
    final tempCache = Directory.systemTemp.createTempSync('hanassik_zero_bk_');
    final pickerDir = Directory('${tempCache.path}/file_picker/77')
      ..createSync(recursive: true);
    final zeroByteFile = File('${pickerDir.path}/empty.json')
      ..writeAsBytesSync(const []);
    addTearDown(() {
      if (tempCache.existsSync()) {
        tempCache.deleteSync(recursive: true);
      }
    });

    PickerCacheBridge.appCacheDirOverride = () async => tempCache.path;
    PickerCacheBridge.pickerCacheDirOverride =
        () async => '${tempCache.path}/file_picker';
    PickerCacheBridge.clearPickerCacheOverride = () async {
      clearTemporaryDirectoryWithinRoot('${tempCache.path}/file_picker');
      return true;
    };
    addTearDown(() {
      PickerCacheBridge.appCacheDirOverride = null;
      PickerCacheBridge.pickerCacheDirOverride = null;
      PickerCacheBridge.clearPickerCacheOverride = null;
    });

    final store = await HanassikStore.load();
    addTearDown(store.dispose);
    var streamOpened = false;
    final previous = FilePickerPlatform.instance;
    final picker = TestFilePicker(
      fileToReturn: _FakePlatformFile(
        name: 'empty.json',
        path: zeroByteFile.path,
        syncLength: 0,
        asyncLength: () async => 0,
        streamBuilder: () => Stream<Uint8List>.multi((controller) {
          streamOpened = true;
          controller.close();
        }),
      ),
    );
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(wrapHome(store));
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('데이터 백업 및 복원'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('백업 파일에서 가져오기'));
      await tester.pumpAndSettle();

      expect(streamOpened, isFalse);
      expect(find.text('지원되는 하나씩 백업 파일을 선택하세요.'), findsOneWidget);
      expect(find.text('백업 파일 용량 한도를 초과했습니다.'), findsNothing);
      expect(picker.clearTemporaryFilesCount, 1);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('RunsView uses lazy ListView.builder', (tester) async {
    final store = await HanassikStore.load();
    addTearDown(store.dispose);
    await store.startRun(store.templates.first, title: '지연 로딩 업무');

    await tester.pumpWidget(wrapHome(store));
    await tester.pumpAndSettle();

    final listView = tester.widget<ListView>(
      find.byKey(const PageStorageKey('runs_view')),
    );
    expect(listView.childrenDelegate, isA<SliverChildBuilderDelegate>());
    expect(find.text('지연 로딩 업무'), findsOneWidget);
  });

  testWidgets(
      'renders home views and sheets at 360x640 with 2x text scale without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    void expectScaleDownSegmentLabel(Finder scope, String label) {
      final textFinder = find.descendant(
        of: scope,
        matching: find.text(label),
      );
      expect(textFinder, findsWidgets);
      final textWidget = tester.widget<Text>(textFinder.first);
      expect(textWidget.maxLines, 1);
      expect(textWidget.softWrap, isFalse);
      final fittedBoxFinder = find.ancestor(
        of: textFinder.first,
        matching: find.byType(FittedBox),
      );
      expect(fittedBoxFinder, findsWidgets);
      expect(
        tester.widget<FittedBox>(fittedBoxFinder.first).fit,
        BoxFit.scaleDown,
      );
    }

    final store = HanassikStore(_ControlledSharedPreferences());
    addTearDown(store.dispose);
    await store.addTemplate('긴 이름의 고배율 템플릿', ['첫 번째 점검 항목', '두 번째 점검 항목']);
    final template = store.templates.single;
    await store.startRun(
      template,
      title: '고배율 진행 중 업무',
      ticketId: 'HD-2026',
      requester: '홍길동',
      asset: 'NB-2026',
      priority: RunPriority.high,
      note: '2배 글자 크기 레이아웃 확인 메모',
    );
    await store.startRun(
      template,
      title: '고배율 완료된 업무',
      ticketId: 'HD-2025',
    );
    final completedRunId = store.runs.first.id;
    await store.toggleStep(completedRunId, 0, true);
    await store.toggleStep(completedRunId, 1, true);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(
        CupertinoApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2.0),
            ),
            child: child!,
          ),
          home: AnimatedBuilder(
            animation: store,
            builder: (context, _) => HanassikHome(store: store),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final topTabs = find.byType(CupertinoSlidingSegmentedControl<int>);
      expect(topTabs, findsOneWidget);
      for (final label in const ['진행 업무', '템플릿', '직원·자산']) {
        expectScaleDownSegmentLabel(topTabs, label);
      }
      for (final entry in const {
        'run_filter_all': '전체',
        'run_filter_active': '진행 중',
        'run_filter_waiting': '대기',
        'run_filter_completed': '완료',
      }.entries) {
        expectScaleDownSegmentLabel(
          find.byKey(ValueKey<String>(entry.key)),
          entry.value,
        );
      }

      final runsScrollable = find.descendant(
        of: find.byKey(const PageStorageKey('runs_view')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('고배율 완료된 업무'),
        250,
        scrollable: runsScrollable,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // TemplatesView
      await tester.tap(find.text('템플릿'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('긴 이름의 고배율 템플릿'), findsOneWidget);

      // StartRunSheet (_RunDetailsSheet)
      await tester.ensureVisible(find.text('이 템플릿으로 시작'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('이 템플릿으로 시작'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(StartRunSheet), findsOneWidget);
      final priorityControl = find.byKey(const Key('run_priority_control'));
      for (final priority in RunPriority.values) {
        expectScaleDownSegmentLabel(priorityControl, priority.label);
      }
      Navigator.of(tester.element(find.byType(StartRunSheet))).pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // AddTemplateSheet
      await tester.tap(find.byKey(const Key('create_template_button')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(AddTemplateSheet), findsOneWidget);
      Navigator.of(tester.element(find.byType(AddTemplateSheet))).pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
      'uses contrasting checklist checkbox check color in light and dark mode',
      (tester) async {
    for (final brightness in const [Brightness.light, Brightness.dark]) {
      SharedPreferences.setMockInitialValues({});
      final store = await HanassikStore.load();
      addTearDown(store.dispose);
      await store.startRun(
        WorkTemplate(
          id: 'check-${brightness.name}',
          title: '확인 업무',
          steps: ['확인'],
        ),
      );
      await tester.pumpWidget(wrapHome(store, brightness: brightness));
      await tester.pumpAndSettle();

      final checkboxFinder = find.byType(CupertinoCheckbox);
      expect(checkboxFinder, findsOneWidget);
      final checkbox = tester.widget<CupertinoCheckbox>(checkboxFinder);
      expect(
        checkbox.activeColor?.toARGB32(),
        brightness == Brightness.dark ? 0xFF78CDA2 : 0xFF2F6B4F,
      );
      expect(
        checkbox.checkColor?.toARGB32(),
        brightness == Brightness.dark ? 0xFF0D100E : 0xFFFFFFFF,
      );
    }
  });

  testWidgets(
      'form prefix labels scale down at 2x text scale instead of wrapping',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await HanassikStore.load();
    addTearDown(store.dispose);

    await tester.pumpWidget(
      CupertinoApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2.0),
          ),
          child: child!,
        ),
        home: AnimatedBuilder(
          animation: store,
          builder: (context, _) => HanassikHome(store: store),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('템플릿'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('이 템플릿으로 시작').first);
    expect(tester.takeException(), isNull);
    for (final label in const ['업무 제목', '메모']) {
      final labelFinder = find.text(label);
      expect(labelFinder, findsOneWidget);
      final text = tester.widget<Text>(labelFinder);
      expect(text.maxLines, 1);
      expect(text.softWrap, isFalse);
      final fitted = find.ancestor(
        of: labelFinder,
        matching: find.byType(FittedBox),
      );
      expect(fitted, findsWidgets);
      expect(
        tester.widget<FittedBox>(fitted.first).fit,
        BoxFit.scaleDown,
      );
    }
    Navigator.of(tester.element(find.byType(StartRunSheet))).pop();
    await tester.pumpAndSettle();

    await _tapVisible(tester, find.byKey(const Key('create_template_button')));
    expect(tester.takeException(), isNull);
    final templatePrefix = find.text('템플릿 이름');
    expect(templatePrefix, findsOneWidget);
    final prefixText = tester.widget<Text>(templatePrefix);
    expect(prefixText.maxLines, 1);
    expect(prefixText.softWrap, isFalse);
    final fitted = find.ancestor(
      of: templatePrefix,
      matching: find.byType(FittedBox),
    );
    expect(fitted, findsWidgets);
    expect(
      tester.widget<FittedBox>(fitted.first).fit,
      BoxFit.scaleDown,
    );
  });

  testWidgets(
      'serializes attachment pick and backup import before clearing picker cache',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tempCache =
        Directory.systemTemp.createTempSync('hanassik_picker_serial_');
    final pickerCacheDir = Directory('${tempCache.path}/file_picker')
      ..createSync(recursive: true);
    final attachmentFile = File('${pickerCacheDir.path}/serial.txt')
      ..writeAsStringSync('serial');
    final backupFile = File('${pickerCacheDir.path}/later-backup.json');
    addTearDown(() {
      if (tempCache.existsSync()) {
        tempCache.deleteSync(recursive: true);
      }
    });

    var nativeClearCount = 0;
    PickerCacheBridge.appCacheDirOverride = () async => tempCache.path;
    PickerCacheBridge.pickerCacheDirOverride = () async => pickerCacheDir.path;
    PickerCacheBridge.clearPickerCacheOverride = () async {
      nativeClearCount++;
      clearTemporaryDirectoryWithinRoot(pickerCacheDir.path);
      return true;
    };
    addTearDown(() {
      PickerCacheBridge.appCacheDirOverride = null;
      PickerCacheBridge.pickerCacheDirOverride = null;
      PickerCacheBridge.clearPickerCacheOverride = null;
    });

    final store = await HanassikStore.load();
    addTearDown(store.dispose);
    await store.startRun(store.templates.first, title: '동시 선택 업무');
    final backupBytes = store.exportBackup();

    final pickCompleter = Completer<List<PlatformFile>>();
    final picker = TestFilePicker(
      onPick: () => pickCompleter.future,
      onPickSingle: () async {
        backupFile.writeAsBytesSync(backupBytes);
        return _FakePlatformFile(
          name: 'later-backup.json',
          path: backupFile.path,
          syncLength: backupBytes.length,
          streamBuilder: () => Stream.value(backupBytes),
        );
      },
    );
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(wrapHome(store));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('첨부').first);
      await tester.tap(find.text('첨부').first);
      await tester.pump();

      await tester.tap(find.bySemanticsLabel('데이터 백업 및 복원'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('백업 파일에서 가져오기'));
      await tester.pumpAndSettle();

      expect(picker.pickFileCallCount, 0);
      expect(picker.clearTemporaryFilesCount, 0);
      expect(nativeClearCount, 0);

      pickCompleter.complete([
        _FakePlatformFile(
          name: 'serial.txt',
          path: attachmentFile.path,
          syncLength: 6,
          streamBuilder: () =>
              Stream.value(Uint8List.fromList(utf8.encode('serial'))),
        ),
      ]);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();

      expect(store.runs.single.attachments.single.name, 'serial.txt');
      expect(picker.pickFileCallCount, 1);
      expect(picker.clearTemporaryFilesCount, 2);
      expect(nativeClearCount, 2);
      expect(attachmentFile.existsSync(), isFalse);
      expect(backupFile.existsSync(), isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
      'shows activity indicator while saving attachment on Android, resets after error, and retries successfully',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.4\n'));
    final store = await HanassikStore.load();
    addTearDown(store.dispose);
    await store.startRun(
      WorkTemplate(id: 't-save-retry', title: '저장 재시도 테스트', steps: ['확인']),
    );
    await store.addAttachments(store.runs.single.id, [
      WorkAttachment(
        id: 'att-save-retry',
        name: 'report.pdf',
        dataBase64: base64Encode(pdfBytes),
        mimeType: 'application/pdf',
      ),
    ]);

    final firstSaveCompleter = Completer<Uri?>();
    final previous = FilePickerPlatform.instance;
    late final TestFilePicker picker;
    picker = TestFilePicker(
      onSave: () {
        if (picker.saveFileCallCount == 1) {
          return firstSaveCompleter.future;
        }
        return Future.value(Uri.parse('content://downloads/report.pdf'));
      },
    );
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(wrapHome(store));
      await tester.pumpAndSettle();

      final saveButton = find.bySemanticsLabel('첨부파일 report.pdf 저장');
      await tester.tap(saveButton);
      await tester.pump();

      expect(
        find.descendant(
          of: saveButton,
          matching: find.byType(CupertinoActivityIndicator),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: saveButton,
          matching: find.byIcon(CupertinoIcons.arrow_down_to_line),
        ),
        findsNothing,
      );

      firstSaveCompleter.completeError(Exception('disk full'));
      await tester.pumpAndSettle();

      expect(find.text('첨부파일을 저장하지 못했습니다.'), findsOneWidget);
      expect(
        find.descendant(
          of: saveButton,
          matching: find.byType(CupertinoActivityIndicator),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: saveButton,
          matching: find.byIcon(CupertinoIcons.arrow_down_to_line),
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(
          of: find.byType(CupertinoAlertDialog),
          matching: find.text('확인'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(saveButton);
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }

    expect(picker.saveFileCallCount, 2);
    expect(find.text('첨부파일을 저장했습니다.'), findsOneWidget);
  });

  testWidgets(
      'omits card boxShadow in dark CupertinoTheme even when platform brightness is light',
      (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    final store = await HanassikStore.load();
    addTearDown(store.dispose);
    await store.startRun(
      WorkTemplate(id: 't-dark-shadow', title: '다크 그림자 테스트', steps: ['확인']),
    );

    await tester.pumpWidget(wrapHome(store, brightness: Brightness.dark));
    await tester.pumpAndSettle();

    final cardBoxes = tester
        .widgetList<DecoratedBox>(
      find.descendant(
        of: find.byType(RunCard),
        matching: find.byType(DecoratedBox),
      ),
    )
        .where((box) {
      final decoration = box.decoration;
      return decoration is BoxDecoration &&
          decoration.borderRadius == BorderRadius.circular(14);
    }).toList();

    expect(cardBoxes, isNotEmpty);
    for (final box in cardBoxes) {
      final decoration = box.decoration as BoxDecoration;
      expect(decoration.boxShadow, isNull);
    }
  });

  testWidgets(
      'rejects 0-byte Android backup file as unsupported backup instead of size limit exceeded',
      (tester) async {
    final tempCache =
        Directory.systemTemp.createTempSync('hanassik_backup_empty_');
    final pickerDir = Directory('${tempCache.path}/file_picker/77')
      ..createSync(recursive: true);
    final emptyBackupFile = File('${pickerDir.path}/empty.json')..createSync();
    addTearDown(() {
      if (tempCache.existsSync()) {
        tempCache.deleteSync(recursive: true);
      }
    });

    var nativeClearCount = 0;
    PickerCacheBridge.appCacheDirOverride = () async => tempCache.path;
    PickerCacheBridge.pickerCacheDirOverride =
        () async => '${tempCache.path}/file_picker';
    PickerCacheBridge.clearPickerCacheOverride = () async {
      nativeClearCount++;
      clearTemporaryDirectoryWithinRoot('${tempCache.path}/file_picker');
      return true;
    };
    addTearDown(() {
      PickerCacheBridge.appCacheDirOverride = null;
      PickerCacheBridge.pickerCacheDirOverride = null;
      PickerCacheBridge.clearPickerCacheOverride = null;
    });

    final store = await HanassikStore.load();
    addTearDown(store.dispose);

    var streamOpened = false;
    final previous = FilePickerPlatform.instance;
    final picker = TestFilePicker(
      fileToReturn: _FakePlatformFile(
        name: 'empty.json',
        path: emptyBackupFile.path,
        syncLength: 0,
        streamBuilder: () => Stream<Uint8List>.multi((controller) {
          streamOpened = true;
          controller.close();
        }),
      ),
    );
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = previous);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(wrapHome(store));
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('데이터 백업 및 복원'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('백업 파일에서 가져오기'));
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }

    expect(streamOpened, isFalse);
    expect(find.text('지원되는 하나씩 백업 파일을 선택하세요.'), findsOneWidget);
    expect(find.text('백업 파일 용량 한도를 초과했습니다.'), findsNothing);
    expect(picker.clearTemporaryFilesCount, 1);
    expect(nativeClearCount, 1);
    expect(emptyBackupFile.existsSync(), isFalse);
  });
}

Future<void> _enterRunField(
    WidgetTester tester, String key, String value) async {
  final field = find.byKey(Key(key));
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _tapVisibleNoSettle(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}
