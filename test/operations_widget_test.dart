import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanassik/hanassik_store.dart';
import 'package:hanassik/operations_models.dart';
import 'package:hanassik/operations_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('registers staff and tracks a full asset lifecycle',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await HanassikStore.load();
    addTearDown(store.dispose);
    String? shownAssetId;
    await tester.pumpWidget(CupertinoApp(
      home: CupertinoPageScaffold(
        child: SafeArea(
          child: OperationsView(
            store: store,
            onStartWork: (_, {staffId, assetId}) {},
            onShowWork: ({staffId, assetId}) => shownAssetId = assetId,
          ),
        ),
      ),
    ));

    await _tap(tester, find.text('직원 등록'));
    await tester.enterText(_field('code'), 'IT-042');
    await tester.enterText(_field('name'), '김지원');
    await _tap(tester, find.text('근무 형태 · 출근'));
    await _tap(tester, find.text('원격'));
    await _tap(tester, find.widgetWithText(CupertinoButton, '저장'));
    expect(store.staff.single.location, WorkLocation.remote);
    expect(find.text('김지원'), findsOneWidget);

    await _tap(tester, find.text('IT 자산'));
    await _tap(tester, find.text('자산 등록'));
    await tester.enterText(_field('tag'), 'NB-042');
    await tester.enterText(_field('name'), '지원 노트북');
    await _tap(tester, find.widgetWithText(CupertinoButton, '저장'));
    await _tap(tester, find.text('지원 노트북'));
    expect(store.assets.single.condition, AssetCondition.available);
    await store.startRun(
      store.templates.first,
      title: '지급 요청',
      ticketId: 'HD-042',
      assetId: store.assets.single.id,
    );
    await tester.pumpAndSettle();

    await _tap(tester, find.text('직원에게 지급'));
    await _tap(tester, find.text('김지원'));
    await _tap(tester, find.text('관련 업무 · 연결 안 함'));
    await _tap(tester, find.text('HD-042 · 지급 요청'));
    await _tap(tester, find.widgetWithText(CupertinoButton, '직원에게 지급'));
    expect(store.assets.single.assignedStaffId, store.staff.single.id);
    expect(
      store.assetEvents
          .singleWhere((event) => event.kind == AssetEventKind.assigned)
          .runId,
      store.runs.single.id,
    );
    expect(find.textContaining('업무 HD-042 · 지급 요청'), findsOneWidget);

    await _tap(tester, find.text('회수 접수'));
    await _tap(tester, find.widgetWithText(CupertinoButton, '회수 접수'));
    expect(store.assets.single.condition, AssetCondition.inspection);

    await _tap(tester, find.text('점검 완료'));
    await _tap(tester, find.widgetWithText(CupertinoButton, '점검 완료'));
    expect(store.assets.single.condition, AssetCondition.available);

    await _tap(tester, find.text('폐기 처리'));
    await _tap(tester, find.widgetWithText(CupertinoButton, '폐기'));
    expect(store.assets.single.condition, AssetCondition.retired);
    expect(
      store.assetEvents.map((event) => event.kind),
      containsAll(AssetEventKind.values),
    );

    await _tap(tester, find.text('관련 업무 보기'));
    expect(shownAssetId, store.assets.single.id);
    expect(find.text('IT 자산 정보'), findsNothing);
    expect(find.text('지원 노트북'), findsOneWidget);
  });

  testWidgets(
      'edits existing staff and asset records and rejects duplicate staff code',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await HanassikStore.load();
    addTearDown(store.dispose);

    final firstStaff = await store.saveStaff(
      code: 'IT-001',
      name: '김민수',
      team: '운영팀',
      location: WorkLocation.office,
      status: StaffStatus.active,
    );
    await store.saveStaff(
      code: 'IT-002',
      name: '이서연',
      team: '보안팀',
      location: WorkLocation.remote,
      status: StaffStatus.active,
    );
    final asset = await store.saveAsset(
      tag: 'NB-100',
      name: '업무 노트북',
      serial: 'SN-100',
    );

    await tester.pumpWidget(CupertinoApp(
      home: CupertinoPageScaffold(
        child: SafeArea(
          child: OperationsView(
            store: store,
            onStartWork: (_, {staffId, assetId}) {},
            onShowWork: ({staffId, assetId}) {},
          ),
        ),
      ),
    ));

    await _tap(tester, find.text('김민수'));
    await _tap(tester, find.text('직원 정보 수정'));

    await _enterText(tester, _field('code'), 'IT-002');
    await _tap(tester, find.widgetWithText(CupertinoButton, '저장'));
    expect(find.text('이미 등록된 직원 번호입니다.'), findsOneWidget);
    expect(find.text('직원 정보 수정'), findsOneWidget);
    expect(store.staffById(firstStaff.id)!.code, 'IT-001');

    await _enterText(tester, _field('code'), 'IT-010');
    await _enterText(tester, _field('name'), '김민수 수정');
    await _enterText(tester, _field('team'), '인프라팀');
    await _enterText(tester, _field('note'), '재택 전환');
    await _tap(tester, find.text('근무 형태 · 출근'));
    await _tap(
      tester,
      find.widgetWithText(CupertinoActionSheetAction, '혼합'),
    );
    await _tap(tester, find.text('재직 상태 · 재직'));
    await _tap(
      tester,
      find.widgetWithText(CupertinoActionSheetAction, '퇴사'),
    );
    await _tap(tester, find.widgetWithText(CupertinoButton, '저장'));

    expect(find.text('이미 등록된 직원 번호입니다.'), findsNothing);
    expect(find.text('김민수 수정'), findsOneWidget);
    expect(find.text('IT-010'), findsOneWidget);
    expect(find.text('인프라팀'), findsOneWidget);
    expect(find.text('혼합'), findsOneWidget);
    expect(find.text('퇴사'), findsOneWidget);
    expect(find.text('재택 전환'), findsOneWidget);

    final updatedStaff = store.staffById(firstStaff.id)!;
    expect(updatedStaff.code, 'IT-010');
    expect(updatedStaff.name, '김민수 수정');
    expect(updatedStaff.team, '인프라팀');
    expect(updatedStaff.location, WorkLocation.hybrid);
    expect(updatedStaff.status, StaffStatus.departed);
    expect(updatedStaff.note, '재택 전환');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tap(tester, find.text('IT 자산'));
    await _tap(tester, find.text('업무 노트북'));
    await _tap(tester, find.text('자산 정보 수정'));

    await _enterText(tester, _field('tag'), 'NB-101');
    await _enterText(tester, _field('name'), '업무 노트북 16');
    await _enterText(tester, _field('serial'), 'SN-101-REV2');
    await _enterText(tester, _field('note'), '배터리 교체 완료');
    await _tap(tester, find.widgetWithText(CupertinoButton, '저장'));

    expect(find.text('업무 노트북 16'), findsOneWidget);
    expect(find.text('NB-101'), findsOneWidget);
    expect(find.text('SN-101-REV2'), findsOneWidget);
    expect(find.text('배터리 교체 완료'), findsOneWidget);

    final updatedAsset = store.assetById(asset.id)!;
    expect(updatedAsset.tag, 'NB-101');
    expect(updatedAsset.name, '업무 노트북 16');
    expect(updatedAsset.serial, 'SN-101-REV2');
    expect(updatedAsset.note, '배터리 교체 완료');
    expect(updatedAsset.condition, AssetCondition.available);
  });

  testWidgets(
      'filters records, shows 회수할 자산 for departed staff, and starts offboarding work from assigned asset',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await HanassikStore.load();
    addTearDown(store.dispose);

    await store.saveStaff(
      code: 'IT-101',
      name: '강출근',
      team: '총무팀',
      location: WorkLocation.office,
      status: StaffStatus.active,
    );
    await store.saveStaff(
      code: 'IT-102',
      name: '박원격',
      team: '플랫폼팀',
      location: WorkLocation.remote,
      status: StaffStatus.active,
    );
    final departedStaff = await store.saveStaff(
      code: 'IT-103',
      name: '최퇴사',
      team: '영업팀',
      location: WorkLocation.hybrid,
      status: StaffStatus.active,
    );
    final departedAsset = await store.saveAsset(
      tag: 'NB-201',
      name: '반납 대상 노트북',
      serial: 'SN-201',
    );
    await store.saveAsset(
      tag: 'NB-202',
      name: '대기 노트북',
      serial: 'SN-202',
    );
    await store.assignAsset(departedAsset.id, departedStaff.id);
    await store.saveStaff(
      id: departedStaff.id,
      code: departedStaff.code,
      name: departedStaff.name,
      team: departedStaff.team,
      location: departedStaff.location,
      status: StaffStatus.departed,
    );

    String? startedTemplateId;
    String? startedStaffId;
    String? startedAssetId;
    await tester.pumpWidget(CupertinoApp(
      home: CupertinoPageScaffold(
        child: SafeArea(
          child: OperationsView(
            store: store,
            onStartWork: (templateId, {staffId, assetId}) {
              startedTemplateId = templateId;
              startedStaffId = staffId;
              startedAssetId = assetId;
            },
            onShowWork: ({staffId, assetId}) {},
          ),
        ),
      ),
    ));

    final searchField = find.descendant(
      of: find.byKey(const Key('operations_search')),
      matching: find.byType(CupertinoTextField),
    );

    expect(find.text('강출근'), findsOneWidget);
    expect(find.text('박원격'), findsOneWidget);
    expect(find.text('최퇴사'), findsOneWidget);

    await _tap(tester, find.text('필터 · 전체'));
    await _tap(
      tester,
      find.widgetWithText(CupertinoActionSheetAction, '원격·혼합'),
    );
    expect(find.text('박원격'), findsOneWidget);
    expect(find.text('강출근'), findsNothing);
    expect(find.text('최퇴사'), findsNothing);

    await _tap(tester, find.text('필터 · 원격·혼합'));
    await _tap(
      tester,
      find.widgetWithText(CupertinoActionSheetAction, '퇴사'),
    );
    expect(find.text('최퇴사'), findsOneWidget);
    expect(find.text('강출근'), findsNothing);
    expect(find.text('박원격'), findsNothing);

    await _enterText(tester, searchField, '없는직원');
    expect(find.text('일치하는 기록이 없습니다'), findsOneWidget);
    expect(find.text('최퇴사'), findsNothing);

    await _enterText(tester, searchField, 'IT-103');
    expect(find.text('최퇴사'), findsOneWidget);

    await _tap(tester, find.text('최퇴사'));
    expect(find.text('회수할 자산'), findsOneWidget);
    expect(find.text('지급된 자산'), findsNothing);
    expect(find.text('반납 대상 노트북'), findsOneWidget);
    expect(find.textContaining('회수 필요'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tap(tester, find.text('IT 자산'));
    expect(find.text('반납 대상 노트북'), findsOneWidget);
    expect(find.text('대기 노트북'), findsOneWidget);

    await _tap(tester, find.text('필터 · 전체'));
    await _tap(
      tester,
      find.widgetWithText(CupertinoActionSheetAction, '지급 가능'),
    );
    expect(find.text('대기 노트북'), findsOneWidget);
    expect(find.text('반납 대상 노트북'), findsNothing);

    await _tap(tester, find.text('필터 · 지급 가능'));
    await _tap(
      tester,
      find.widgetWithText(CupertinoActionSheetAction, '지급 중'),
    );
    expect(find.text('반납 대상 노트북'), findsOneWidget);
    expect(find.text('대기 노트북'), findsNothing);

    await _enterText(tester, searchField, 'SN-202');
    expect(find.text('일치하는 기록이 없습니다'), findsOneWidget);

    await _enterText(tester, searchField, 'SN-201');
    expect(find.text('반납 대상 노트북'), findsOneWidget);

    await _tap(tester, find.text('반납 대상 노트북'));
    expect(find.text('최퇴사 · IT-103 · 퇴사 · 회수 필요'), findsOneWidget);

    await _tap(tester, find.text('자산 지원 업무 시작'));
    final offboardingAction = find.widgetWithText(
      CupertinoActionSheetAction,
      '퇴사자 계정 회수 · 자산 반납',
    );
    expect(offboardingAction, findsOneWidget);
    await _tap(tester, offboardingAction);

    expect(startedTemplateId, 'helpdesk-offboarding');
    expect(startedAssetId, departedAsset.id);
    expect(startedStaffId, departedStaff.id);
    expect(find.text('IT 자산 정보'), findsNothing);
  });

  testWidgets('orders asset history newest-first even when timestamps tie',
      (tester) async {
    const sameTime = '2026-06-24T09:00:00.000Z';
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      'hanassik.templates': '[]',
      'hanassik.operations': jsonEncode({
        'staff': [
          {
            'id': 'staff-tie',
            'code': 'IT-500',
            'name': '동시각직원',
            'team': '',
            'location': 'office',
            'status': 'active',
            'note': '',
          },
        ],
        'assets': [
          {
            'id': 'asset-tie',
            'tag': 'NB-500',
            'name': '동시각 노트북',
            'serial': '',
            'note': '',
            'condition': 'inspection',
            'assignedStaffId': null,
          },
        ],
        'events': [
          {
            'id': 'ev-1',
            'assetId': 'asset-tie',
            'staffId': null,
            'runId': null,
            'kind': 'registered',
            'at': sameTime,
            'note': '최초 등록',
          },
          {
            'id': 'ev-2',
            'assetId': 'asset-tie',
            'staffId': 'staff-tie',
            'runId': null,
            'kind': 'assigned',
            'at': sameTime,
            'note': '직원 지급',
          },
          {
            'id': 'ev-3',
            'assetId': 'asset-tie',
            'staffId': 'staff-tie',
            'runId': null,
            'kind': 'returned',
            'at': sameTime,
            'note': '회수 완료',
          },
        ],
      }),
    });
    final store = await HanassikStore.load();
    addTearDown(store.dispose);

    await tester.pumpWidget(CupertinoApp(
      home: CupertinoPageScaffold(
        child: SafeArea(
          child: OperationsView(
            store: store,
            onStartWork: (_, {staffId, assetId}) {},
            onShowWork: ({staffId, assetId}) {},
          ),
        ),
      ),
    ));

    await _tap(tester, find.text('IT 자산'));
    await _tap(tester, find.text('동시각 노트북'));

    final returnedTop = tester.getTopLeft(find.textContaining('회수 완료')).dy;
    final assignedTop = tester.getTopLeft(find.textContaining('직원 지급')).dy;
    final registeredTop = tester.getTopLeft(find.textContaining('최초 등록')).dy;
    expect(returnedTop, lessThan(assignedTop));
    expect(assignedTop, lessThan(registeredTop));
  });

  testWidgets(
      'disables fields and selector rows during pending save in operations editor so route pops cleanly',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final inner = await SharedPreferences.getInstance();
    final completer = Completer<void>();
    final delayedPrefs = _DelayedSetStringPreferences(inner, completer.future);
    final store = HanassikStore(delayedPrefs);
    addTearDown(store.dispose);

    await tester.pumpWidget(CupertinoApp(
      home: CupertinoPageScaffold(
        child: SafeArea(
          child: OperationsView(
            store: store,
            onStartWork: (_, {staffId, assetId}) {},
            onShowWork: ({staffId, assetId}) {},
          ),
        ),
      ),
    ));

    await _tap(tester, find.text('직원 등록'));
    await _enterText(tester, _field('code'), 'IT-777');
    await _enterText(tester, _field('name'), '지연저장');

    final saveButton = find.widgetWithText(CupertinoButton, '저장');
    final saveTextElement = tester.element(
      find.descendant(of: saveButton, matching: find.text('저장')),
    );
    expect(
      DefaultTextStyle.of(saveTextElement).style.color?.toARGB32(),
      CupertinoTheme.of(saveTextElement).primaryContrastingColor.toARGB32(),
    );
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pump();

    for (final name in const ['code', 'name', 'team', 'note']) {
      // CupertinoTextFormFieldRow passes enabled to its inner CupertinoTextField
      // rather than forwarding it to FormField.enabled.
      expect(
        tester
            .widget<CupertinoTextField>(
              find.descendant(
                of: _field(name),
                matching: find.byType(CupertinoTextField),
              ),
            )
            .enabled,
        isFalse,
      );
    }

    // Tapping selector rows while save is pending must not open an action sheet
    // that would prevent the editor route from popping when save completes.
    for (final label in const ['근무 형태 · 출근', '재직 상태 · 재직']) {
      await tester.ensureVisible(find.text(label));
      await tester.pump();
      final row = find.ancestor(
        of: find.text(label),
        matching: find.byType(CupertinoListTile),
      );
      final chevron = find.descendant(
        of: row,
        matching: find.byType(CupertinoListTileChevron),
      );
      final opacity = find.descendant(
        of: row,
        matching: find.ancestor(
          of: chevron,
          matching: find.byType(Opacity),
        ),
      );
      expect(chevron, findsOneWidget);
      expect(opacity, findsOneWidget);
      expect(tester.widget<Opacity>(opacity).opacity, 0.4);

      await tester.tap(find.text(label));
      await tester.pump();
      expect(find.byType(CupertinoActionSheet), findsNothing);
    }

    completer.complete();
    await tester.pumpAndSettle();

    expect(find.text('직원 등록'), findsOneWidget); // OperationsView button only
    expect(find.text('근무 형태 · 출근'), findsNothing);
    expect(find.text('지연저장'), findsOneWidget);
  });

  testWidgets(
      'uses label color for activity indicator while saving in light and dark mode',
      (tester) async {
    for (final brightness in const [Brightness.light, Brightness.dark]) {
      SharedPreferences.setMockInitialValues({});
      final inner = await SharedPreferences.getInstance();
      final completer = Completer<void>();
      final delayedPrefs =
          _DelayedSetStringPreferences(inner, completer.future);
      final store = HanassikStore(delayedPrefs);
      addTearDown(store.dispose);

      await tester.pumpWidget(CupertinoApp(
        key: ValueKey(brightness),
        theme: CupertinoThemeData(
          brightness: brightness,
          primaryColor: const CupertinoDynamicColor.withBrightness(
            color: Color(0xFF2F6B4F),
            darkColor: Color(0xFF78CDA2),
          ),
          primaryContrastingColor: const CupertinoDynamicColor.withBrightness(
            color: CupertinoColors.white,
            darkColor: Color(0xFF0D100E),
          ),
        ),
        home: CupertinoPageScaffold(
          child: SafeArea(
            child: OperationsView(
              store: store,
              onStartWork: (_, {staffId, assetId}) {},
              onShowWork: ({staffId, assetId}) {},
            ),
          ),
        ),
      ));

      await _tap(tester, find.text('직원 등록'));
      await _enterText(tester, _field('code'), 'IT-778');
      await _enterText(
        tester,
        _field('name'),
        brightness == Brightness.dark ? '다크저장' : '라이트저장',
      );

      final saveButton = find.widgetWithText(CupertinoButton, '저장');
      await tester.ensureVisible(saveButton);
      await tester.tap(saveButton);
      await tester.pump();

      final indicator = tester.widget<CupertinoActivityIndicator>(
        find.byType(CupertinoActivityIndicator),
      );
      expect(
        indicator.color?.toARGB32(),
        brightness == Brightness.dark ? 0xFFFFFFFF : 0xFF000000,
      );

      completer.complete();
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
      'renders OperationsView at 360x640 with 2x text scale without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await HanassikStore.load();
    addTearDown(store.dispose);

    final staff = await store.saveStaff(
      code: 'IT-900',
      name: '김확대',
      team: '인프라운영팀',
      location: WorkLocation.hybrid,
      status: StaffStatus.active,
    );
    final asset = await store.saveAsset(
      tag: 'NB-900',
      name: '고배율 테스트 노트북',
      serial: 'SN-900-LONG',
    );
    await store.assignAsset(asset.id, staff.id);

    await tester.pumpWidget(CupertinoApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(2.0),
        ),
        child: child!,
      ),
      home: CupertinoPageScaffold(
        child: SafeArea(
          child: OperationsView(
            store: store,
            onStartWork: (_, {staffId, assetId}) {},
            onShowWork: ({staffId, assetId}) {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final segmented = find.byWidgetPredicate(
      (widget) => widget is CupertinoSlidingSegmentedControl,
    );
    expect(segmented, findsOneWidget);
    for (final label in const ['직원', 'IT 자산']) {
      final textFinder = find.descendant(
        of: segmented,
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
    expect(find.text('김확대'), findsOneWidget);

    await tester.tap(find.text('IT 자산'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('고배율 테스트 노트북'), findsOneWidget);
  });

  testWidgets(
      'rejects BiDi/control-only mandatory input and surrogate-pair overflow without saving',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await HanassikStore.load();
    addTearDown(store.dispose);

    await tester.pumpWidget(CupertinoApp(
      home: CupertinoPageScaffold(
        child: SafeArea(
          child: OperationsView(
            store: store,
            onStartWork: (_, {staffId, assetId}) {},
            onShowWork: ({staffId, assetId}) {},
          ),
        ),
      ),
    ));

    await _tap(tester, find.text('직원 등록'));

    // BiDi / control-only mandatory fields must fail inline validation.
    await _enterText(tester, _field('code'), '\u200E\u202E   ');
    await _enterText(tester, _field('name'), '\u200E\u202E   ');
    await _tap(tester, find.widgetWithText(CupertinoButton, '저장'));

    expect(find.text('사번을(를) 입력해 주세요.'), findsOneWidget);
    expect(find.text('이름을(를) 입력해 주세요.'), findsOneWidget);
    expect(store.staff, isEmpty);

    // Surrogate-pair overflow matches maxLength in grapheme clusters but
    // exceeds UTF-16 code unit limits.
    final overCode = '${'a' * (HanassikStore.maxStaffCodeLength - 1)}😀';
    final overName = '${'a' * (HanassikStore.maxStaffNameLength - 1)}😀';
    expect(overCode.length, HanassikStore.maxStaffCodeLength + 1);
    expect(overName.length, HanassikStore.maxStaffNameLength + 1);

    await _enterText(tester, _field('code'), overCode);
    await _enterText(tester, _field('name'), overName);
    await _tap(tester, find.widgetWithText(CupertinoButton, '저장'));

    expect(
      find.text('사번은(는) ${HanassikStore.maxStaffCodeLength}자 이내로 입력해 주세요.'),
      findsOneWidget,
    );
    expect(
      find.text('이름은(는) ${HanassikStore.maxStaffNameLength}자 이내로 입력해 주세요.'),
      findsOneWidget,
    );
    expect(store.staff, isEmpty);
  });

  testWidgets(
      'renders empty OperationsView and staff/asset editors at 360x640 with 2x text scale without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await HanassikStore.load();
    addTearDown(store.dispose);

    await tester.pumpWidget(CupertinoApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(2.0),
        ),
        child: child!,
      ),
      home: CupertinoPageScaffold(
        child: SafeArea(
          child: OperationsView(
            store: store,
            onStartWork: (_, {staffId, assetId}) {},
            onShowWork: ({staffId, assetId}) {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('등록된 직원이 없습니다'), findsOneWidget);

    await _tap(tester, find.text('직원 등록'));
    expect(tester.takeException(), isNull);
    expect(_field('code'), findsOneWidget);
    expect(_field('name'), findsOneWidget);
    expect(
      find.widgetWithText(CupertinoNavigationBar, '직원 등록'),
      findsOneWidget,
    );

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await _tap(tester, find.text('IT 자산'));
    expect(tester.takeException(), isNull);
    expect(find.text('등록된 자산이 없습니다'), findsOneWidget);

    await _tap(tester, find.text('자산 등록'));
    expect(tester.takeException(), isNull);
    expect(_field('tag'), findsOneWidget);
    expect(_field('name'), findsOneWidget);
    expect(
      find.widgetWithText(CupertinoNavigationBar, '자산 등록'),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'record editor save button uses contrasting label colors in light and dark mode',
      (tester) async {
    for (final brightness in const [Brightness.light, Brightness.dark]) {
      SharedPreferences.setMockInitialValues({});
      final store = await HanassikStore.load();
      addTearDown(store.dispose);

      await tester.pumpWidget(CupertinoApp(
        key: ValueKey('record_save_${brightness.name}'),
        theme: CupertinoThemeData(
          brightness: brightness,
          primaryColor: const CupertinoDynamicColor.withBrightness(
            color: Color(0xFF2F6B4F),
            darkColor: Color(0xFF78CDA2),
          ),
          primaryContrastingColor: const CupertinoDynamicColor.withBrightness(
            color: CupertinoColors.white,
            darkColor: Color(0xFF0D100E),
          ),
        ),
        home: CupertinoPageScaffold(
          child: SafeArea(
            child: OperationsView(
              store: store,
              onStartWork: (_, {staffId, assetId}) {},
              onShowWork: ({staffId, assetId}) {},
            ),
          ),
        ),
      ));

      await _tap(tester, find.text('직원 등록'));
      final label = find.text('저장');
      expect(label, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(label);
      expect(
        paragraph.text.style?.color?.toARGB32(),
        brightness == Brightness.dark ? 0xFF0D100E : 0xFFFFFFFF,
      );
      final button = tester.widget<CupertinoButton>(
        find.ancestor(of: label, matching: find.byType(CupertinoButton)).first,
      );
      expect(button.color, isNull);
    }
  });

  testWidgets(
      'destructive retire button resolves contrasting foreground color in light and dark mode',
      (tester) async {
    for (final brightness in const [Brightness.light, Brightness.dark]) {
      SharedPreferences.setMockInitialValues({});
      final store = await HanassikStore.load();
      addTearDown(store.dispose);
      await store.saveAsset(tag: 'NB-777', name: '폐기 테스트 노트북');

      await tester.pumpWidget(CupertinoApp(
        key: ValueKey('retire_contrast_${brightness.name}'),
        theme: CupertinoThemeData(
          brightness: brightness,
          primaryColor: const CupertinoDynamicColor.withBrightness(
            color: Color(0xFF2F6B4F),
            darkColor: Color(0xFF78CDA2),
          ),
          primaryContrastingColor: const CupertinoDynamicColor.withBrightness(
            color: CupertinoColors.white,
            darkColor: Color(0xFF0D100E),
          ),
        ),
        home: CupertinoPageScaffold(
          child: SafeArea(
            child: OperationsView(
              store: store,
              onStartWork: (_, {staffId, assetId}) {},
              onShowWork: ({staffId, assetId}) {},
            ),
          ),
        ),
      ));

      await _tap(tester, find.text('IT 자산'));
      await _tap(tester, find.text('폐기 테스트 노트북'));
      await _tap(tester, find.text('폐기 처리'));

      final label = find.text('폐기');
      expect(label, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(label);
      expect(
        paragraph.text.style?.color?.toARGB32(),
        brightness == Brightness.dark ? 0xFF0D100E : 0xFFFFFFFF,
      );
    }
  });
}

class _DelayedSetStringPreferences implements SharedPreferences {
  _DelayedSetStringPreferences(this._inner, this._gate);

  final SharedPreferences _inner;
  final Future<void> _gate;

  @override
  Future<bool> setString(String key, String value) async {
    await _gate;
    return _inner.setString(key, value);
  }

  @override
  Object? get(String key) => _inner.get(key);

  @override
  String? getString(String key) => _inner.getString(key);

  @override
  bool? getBool(String key) => _inner.getBool(key);

  @override
  bool containsKey(String key) => _inner.containsKey(key);

  @override
  Future<void> reload() => _inner.reload();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _field(String name) => find.byKey(ValueKey('operations_field_$name'));

Future<void> _enterText(
  WidgetTester tester,
  Finder finder,
  String text,
) async {
  await tester.ensureVisible(finder);
  await tester.enterText(finder, text);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}
