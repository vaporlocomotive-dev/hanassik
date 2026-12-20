import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanassik/hanassik_store.dart';
import 'package:hanassik/operations_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('departed remote staff retain equipment until it is checked in',
      () async {
    final store = await HanassikStore.load();
    final staff = await store.saveStaff(
      code: ' EMP-01 ',
      name: '원격 근무자',
      team: '인프라',
      location: WorkLocation.remote,
    );
    final asset = await store.saveAsset(
      tag: ' PC-01 ',
      name: '업무용 노트북',
      serial: 'SN-01',
    );
    final initialHistory = store.assetEvents;
    expect(staff.code, 'EMP-01');
    expect(asset.tag, 'PC-01');
    expect(asset.condition, AssetCondition.available);
    expect(initialHistory.clear, throwsUnsupportedError);

    await expectLater(
      store.saveStaff(code: ' emp-01 ', name: '중복 사번'),
      throwsA(isA<OperationsException>()),
    );
    await expectLater(
      store.saveAsset(tag: ' pc-01 ', name: '중복 자산'),
      throwsA(isA<OperationsException>()),
    );

    await store.startRun(store.templates.first);
    await expectLater(
      store.assignAsset(asset.id, staff.id, runId: store.runs.single.id),
      throwsA(isA<OperationsException>()),
    );
    expect(store.assetEvents, hasLength(1));

    await store.assignAsset(asset.id, staff.id, note: '택배로 발송');
    await store.saveStaff(
      id: staff.id,
      code: staff.code,
      name: staff.name,
      team: staff.team,
      location: staff.location,
      status: StaffStatus.departed,
    );
    expect(store.assets.single.condition, AssetCondition.assigned);
    expect(store.assets.single.assignedStaffId, staff.id);
    await expectLater(
      store.retireAsset(asset.id),
      throwsA(isA<OperationsException>()),
    );

    final reopened = await HanassikStore.load();
    expect(reopened.staff.single.status, StaffStatus.departed);
    expect(reopened.staff.single.location, WorkLocation.remote);
    expect(reopened.assets.single.assignedStaffId, staff.id);
    expect(reopened.assetEvents, hasLength(2));

    await reopened.checkInAsset(asset.id, note: '택배 회수');
    expect(reopened.assets.single.condition, AssetCondition.inspection);
    expect(reopened.assets.single.assignedStaffId, isNull);
    expect(reopened.assetEvents.last.staffId, staff.id);

    await reopened.finishInspection(asset.id, note: '장비 상태 확인');
    expect(reopened.assets.single.condition, AssetCondition.available);
    await expectLater(
      reopened.assignAsset(asset.id, staff.id),
      throwsA(isA<OperationsException>()),
    );
    await reopened.retireAsset(asset.id, note: '폐기 승인 완료');

    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);
    expect(reloaded.assets.single.condition, AssetCondition.retired);
    expect(reloaded.assets.single.serial, asset.serial);
    expect(reloaded.assetEvents.map((event) => event.kind), [
      AssetEventKind.registered,
      AssetEventKind.assigned,
      AssetEventKind.returned,
      AssetEventKind.serviced,
      AssetEventKind.retired,
    ]);
    expect(reloaded.assetEvents.map((event) => event.id).toSet(), hasLength(5));
    expect(reloaded.assetEvents.every((event) => event.at.isUtc), isTrue);
    expect(reloaded.assetEvents.last.note, '폐기 승인 완료');
    expect(initialHistory.map((event) => event.kind), [
      AssetEventKind.registered,
    ]);
  });

  test('v2 backup restores linked work and keeps existing asset history',
      () async {
    final source = await HanassikStore.load();
    final staff = await source.saveStaff(code: 'E-02', name: '요청자');
    final asset = await source.saveAsset(tag: 'PC-02', name: '지급 노트북');
    await source.startRun(
      source.templates.first,
      ticketId: 'REQ-02',
      staffId: staff.id,
      assetId: asset.id,
    );
    final run = source.runs.single;
    await source.assignAsset(
      asset.id,
      staff.id,
      runId: run.id,
      note: '지급 확인',
    );
    final backup = source.exportBackup();

    SharedPreferences.setMockInitialValues({});
    final target = await HanassikStore.load();
    expect(
      await target.importBackup(backup),
      (templates: 0, runs: 1, staff: 1, assets: 1),
    );
    final restoredRun = target.runs.single;
    expect(restoredRun.id, run.id);
    expect(restoredRun.ticketId, 'REQ-02');
    expect(restoredRun.staffId, staff.id);
    expect(restoredRun.assetId, asset.id);
    expect(restoredRun.requester, staff.name);
    expect(restoredRun.asset, asset.tag);
    expect(target.staff.single.id, staff.id);
    expect(target.assets.single.id, asset.id);
    expect(target.assets.single.assignedStaffId, staff.id);
    final assignment = target.assetEvents.last;
    expect(assignment.kind, AssetEventKind.assigned);
    expect(assignment.assetId, asset.id);
    expect(assignment.staffId, staff.id);
    expect(assignment.runId, run.id);
    expect(assignment.note, '지급 확인');

    await target.checkInAsset(asset.id, runId: run.id, note: '반납 완료');
    expect(
      await target.importBackup(backup),
      (templates: 0, runs: 0, staff: 0, assets: 0),
    );
    final reloaded = await HanassikStore.load();
    expect(reloaded.assets.single.condition, AssetCondition.inspection);
    expect(reloaded.assetEvents, hasLength(3));
    expect(reloaded.assetEvents.last.kind, AssetEventKind.returned);
    expect(reloaded.assetEvents.last.runId, run.id);
    expect(reloaded.assetEvents.last.note, '반납 완료');
  });

  test('v1 work backup restores without changing current inventory', () async {
    final store = await HanassikStore.load();
    final staff = await store.saveStaff(code: 'E-03', name: '담당자');
    final asset = await store.saveAsset(tag: 'PC-03', name: '기존 장비');
    await store.assignAsset(asset.id, staff.id);

    final oldBackup = utf8.encode(jsonEncode({
      'format': 'hanassik',
      'version': 1,
      'templates': [],
      'runs': [
        {
          'id': 'legacy-run',
          'title': '이전 업무',
          'templateTitle': '내부 요청',
          'note': '',
          'steps': ['내용 확인'],
          'checked': [false],
          'attachments': [],
          'startedAt': '2026-01-01T09:00:00.000',
          'endedAt': null,
        },
      ],
    }));
    expect(
      await store.importBackup(oldBackup),
      (templates: 0, runs: 1, staff: 0, assets: 0),
    );

    final reloaded = await HanassikStore.load();
    expect(reloaded.runs.single.id, 'legacy-run');
    expect(reloaded.runs.single.staffId, isNull);
    expect(reloaded.runs.single.assetId, isNull);
    expect(reloaded.staff.single.id, staff.id);
    expect(reloaded.assets.single.assignedStaffId, staff.id);
    expect(reloaded.assetEvents.last.kind, AssetEventKind.assigned);
  });

  test(
      'corrupted operations storage repairs dangling staff links and trims text',
      () async {
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      'hanassik.templates': '[]',
      'hanassik.runs': jsonEncode([
        {
          'id': 'run-link',
          'title': '링크 복구 업무',
          'templateTitle': '링크 복구 업무',
          'note': '',
          'staffId': 'missing-staff',
          'assetId': 'missing-asset',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
        },
      ]),
      'hanassik.operations': jsonEncode({
        'staff': [
          {
            'id': 's-1',
            'code': ' E-10 ',
            'name': ' 홍길동 ',
            'team': ' 인프라 ',
            'location': 'remote',
            'status': 'active',
            'note': ' 메모 ',
          },
        ],
        'assets': [
          {
            'id': 'a-1',
            'tag': ' PC-10 ',
            'name': ' 노트북 ',
            'serial': ' SN-10 ',
            'note': ' 참고 ',
            'condition': 'assigned',
            'assignedStaffId': 'missing-staff',
          },
          {
            'id': 'a-2',
            'tag': 'PC-11',
            'name': '모니터',
            'serial': '',
            'note': '',
            'condition': 'available',
            'assignedStaffId': 's-1',
          },
        ],
        'events': [
          {
            'id': 'ev-1',
            'assetId': 'a-1',
            'staffId': 'missing-staff',
            'runId': null,
            'kind': 'assigned',
            'at': '2026-06-24T00:00:00.000Z',
            'note': ' 공백 메모 ',
          },
        ],
      }),
    });

    final store = await HanassikStore.load();
    expect(store.recoveredFromStorage, isTrue);
    expect(store.staff.single.code, 'E-10');
    expect(store.staff.single.name, '홍길동');
    expect(store.staff.single.team, '인프라');
    expect(store.staff.single.note, '메모');

    final a1 = store.assetById('a-1')!;
    expect(a1.condition, AssetCondition.inspection);
    expect(a1.assignedStaffId, isNull);
    expect(a1.tag, 'PC-10');
    expect(a1.name, '노트북');
    expect(a1.serial, 'SN-10');
    expect(a1.note, '참고');

    final a2 = store.assetById('a-2')!;
    expect(a2.assignedStaffId, isNull);

    expect(store.assetEvents.single.staffId, isNull);
    expect(store.assetEvents.single.note, '공백 메모');

    expect(store.runs.single.staffId, isNull);
    expect(store.runs.single.assetId, isNull);

    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);
  });

  test('v2 backup rejects duplicate codes, tags, event IDs, and dangling links',
      () async {
    final store = await HanassikStore.load();
    final staff = await store.saveStaff(code: 'E-99', name: '기존 직원');
    final asset = await store.saveAsset(tag: 'PC-99', name: '기존 자산');
    final existingEventId = store.assetEvents.single.id;

    Map<String, dynamic> buildBackup({
      List<Map<String, dynamic>> staffList = const [],
      List<Map<String, dynamic>> assetList = const [],
      List<Map<String, dynamic>> eventList = const [],
      List<Map<String, dynamic>> runs = const [],
    }) =>
        {
          'format': 'hanassik',
          'version': 2,
          'templates': <Object>[],
          'runs': runs,
          'operations': {
            'staff': staffList,
            'assets': assetList,
            'events': eventList,
          },
        };

    // Duplicate staff code on different ID
    await expectLater(
      store.importBackup(utf8.encode(jsonEncode(buildBackup(
        staffList: [
          {
            'id': 'other-staff',
            'code': 'e-99',
            'name': '충돌 직원',
            'team': '',
            'location': 'office',
            'status': 'active',
            'note': '',
          },
        ],
      )))),
      throwsA(isA<OperationsException>()),
    );

    // Duplicate asset tag on different ID
    await expectLater(
      store.importBackup(utf8.encode(jsonEncode(buildBackup(
        assetList: [
          {
            'id': 'other-asset',
            'tag': 'pc-99',
            'name': '충돌 자산',
            'serial': '',
            'note': '',
            'condition': 'available',
            'assignedStaffId': null,
          },
        ],
      )))),
      throwsA(isA<OperationsException>()),
    );

    // Duplicate event ID on newly imported asset
    await expectLater(
      store.importBackup(utf8.encode(jsonEncode(buildBackup(
        assetList: [
          {
            'id': 'new-asset',
            'tag': 'PC-100',
            'name': '신규 자산',
            'serial': '',
            'note': '',
            'condition': 'available',
            'assignedStaffId': null,
          },
        ],
        eventList: [
          {
            'id': existingEventId,
            'assetId': 'new-asset',
            'staffId': null,
            'runId': null,
            'kind': 'registered',
            'at': '2026-06-24T00:00:00.000Z',
            'note': '',
          },
        ],
      )))),
      throwsA(isA<OperationsException>()),
    );

    // Dangling event.staffId
    await expectLater(
      store.importBackup(utf8.encode(jsonEncode(buildBackup(
        assetList: [
          {
            'id': 'new-asset-2',
            'tag': 'PC-101',
            'name': '신규 자산 2',
            'serial': '',
            'note': '',
            'condition': 'available',
            'assignedStaffId': null,
          },
        ],
        eventList: [
          {
            'id': 'ev-dangling',
            'assetId': 'new-asset-2',
            'staffId': 'missing-staff',
            'runId': null,
            'kind': 'assigned',
            'at': '2026-06-24T00:00:00.000Z',
            'note': '',
          },
        ],
      )))),
      throwsFormatException,
    );

    // Untrimmed staff code in backup
    await expectLater(
      store.importBackup(utf8.encode(jsonEncode(buildBackup(
        staffList: [
          {
            'id': 's-trim',
            'code': ' E-101 ',
            'name': '공백',
            'team': '',
            'location': 'office',
            'status': 'active',
            'note': '',
          },
        ],
      )))),
      throwsFormatException,
    );

    // Invalid run.staffId / run.assetId
    await expectLater(
      store.importBackup(utf8.encode(jsonEncode(buildBackup(
        runs: [
          {
            'id': 'r-dangling',
            'title': '없는 직원 연결',
            'templateTitle': '업무',
            'note': '',
            'staffId': 'missing-staff',
            'steps': ['확인'],
            'checked': [false],
            'startedAt': '2026-06-24T00:00:00.000Z',
          },
        ],
      )))),
      throwsFormatException,
    );

    expect(store.staff.single.id, staff.id);
    expect(store.assets.single.id, asset.id);
  });

  test(
      'rejects over-length operations text with whitespace or surrogates at boundary instead of truncating',
      () async {
    final store = await HanassikStore.load();
    final overCode = '${'A' * HanassikStore.maxStaffCodeLength}  EXTRA';
    final overTag = '${'B' * HanassikStore.maxAssetTagLength}  EXTRA';
    final overNote = '${'C' * HanassikStore.maxOperationsNoteLength}  EXTRA';
    final surrogateOverCode =
        '${'A' * (HanassikStore.maxStaffCodeLength - 1)}😀';
    final surrogateOverTag = '${'B' * (HanassikStore.maxAssetTagLength - 1)}😀';

    await expectLater(
      store.saveStaff(code: overCode, name: '홍길동'),
      throwsA(isA<OperationsException>()),
    );
    await expectLater(
      store.saveStaff(code: surrogateOverCode, name: '홍길동'),
      throwsA(isA<OperationsException>()),
    );
    await expectLater(
      store.saveAsset(tag: overTag, name: '노트북'),
      throwsA(isA<OperationsException>()),
    );
    await expectLater(
      store.saveAsset(tag: surrogateOverTag, name: '노트북'),
      throwsA(isA<OperationsException>()),
    );
    final staff = await store.saveStaff(
      code: '${'A' * HanassikStore.maxStaffCodeLength}   ',
      name: '정상직원',
    );
    final asset = await store.saveAsset(tag: 'PC-BOUNDARY', name: '정상장비');
    expect(staff.code, 'A' * HanassikStore.maxStaffCodeLength);

    await expectLater(
      store.assignAsset(asset.id, staff.id, note: overNote),
      throwsA(isA<OperationsException>()),
    );
    expect(store.assets.single.condition, AssetCondition.available);

    // Storage recovery also drops over-length records with boundary whitespace
    // or surrogate pairs rather than silently truncating them.
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      'hanassik.templates': '[]',
      'hanassik.operations': jsonEncode({
        'staff': [
          {
            'id': 's-over',
            'code': overCode,
            'name': '초과사번',
            'team': '',
            'location': 'office',
            'status': 'active',
            'note': '',
          },
          {
            'id': 's-surrogate',
            'code': surrogateOverCode,
            'name': '서로게이트초과',
            'team': '',
            'location': 'office',
            'status': 'active',
            'note': '',
          },
        ],
        'assets': [
          {
            'id': 'a-over',
            'tag': overTag,
            'name': '초과태그',
            'serial': '',
            'note': '',
            'condition': 'available',
            'assignedStaffId': null,
          },
          {
            'id': 'a-surrogate',
            'tag': surrogateOverTag,
            'name': '서로게이트장비',
            'serial': '',
            'note': '',
            'condition': 'available',
            'assignedStaffId': null,
          },
        ],
        'events': <Object>[],
      }),
    });
    final recovered = await HanassikStore.load();
    expect(recovered.recoveredFromStorage, isTrue);
    expect(recovered.staff, isEmpty);
    expect(recovered.assets, isEmpty);
  });

  test(
      'operations budget compaction accounts for exact 36-byte wrapper and trims non-destructively',
      () async {
    const staff1 = SupportStaff(
      id: 's-1',
      code: 'E-01',
      name: '김하나',
      team: '운영',
      location: WorkLocation.office,
      status: StaffStatus.active,
      note: '',
    );
    const staff2 = SupportStaff(
      id: 's-2',
      code: 'E-02',
      name: '이둘',
      team: '운영',
      location: WorkLocation.remote,
      status: StaffStatus.active,
      note: '',
    );
    const staff3 = SupportStaff(
      id: 's-3',
      code: 'E-03',
      name: '박셋',
      team: '보안',
      location: WorkLocation.hybrid,
      status: StaffStatus.active,
      note: '',
    );

    final twoStaffJson = jsonEncode({
      'staff': [staff1.toJson(), staff2.toJson()],
      'assets': <Object>[],
      'events': <Object>[],
    });
    final threeStaffJson = jsonEncode({
      'staff': [staff1.toJson(), staff2.toJson(), staff3.toJson()],
      'assets': <Object>[],
      'events': <Object>[],
    });
    final templatesBytes = HanassikStore.utf8ByteLength('[]');
    final runsBytes = HanassikStore.utf8ByteLength('[]');
    final twoStaffBytes = HanassikStore.utf8ByteLength(twoStaffJson);
    final exactBudget = templatesBytes + runsBytes + twoStaffBytes;

    // 1. Exact 2-staff budget keeps both staff1 and staff2 without wiping.
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      'hanassik.templates': '[]',
      'hanassik.runs': '[]',
      'hanassik.operations': threeStaffJson,
    });

    final store = await HanassikStore.load(maxTotalStorageBytes: exactBudget);
    expect(store.recoveredFromStorage, isTrue);
    expect(store.staff, hasLength(2));
    expect(store.staff.map((person) => person.id), ['s-1', 's-2']);

    final prefs = await SharedPreferences.getInstance();
    final savedOps = prefs.getString('hanassik.operations')!;
    expect(
      HanassikStore.utf8ByteLength(savedOps),
      lessThanOrEqualTo(exactBudget - 4),
    );
    expect(HanassikStore.utf8ByteLength(savedOps), twoStaffBytes);

    final reloaded = await HanassikStore.load(
      maxTotalStorageBytes: exactBudget,
    );
    expect(reloaded.recoveredFromStorage, isFalse);
    expect(reloaded.staff, hasLength(2));

    // 2. One byte below the 2-staff JSON (where wrapperChars=35 under-counted
    // by 1 byte and destructively wiped all staff to empty) trims cleanly to 1
    // staff record instead of wiping to 0.
    final oneByteShortBudget = exactBudget - 1;
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      'hanassik.templates': '[]',
      'hanassik.runs': '[]',
      'hanassik.operations': threeStaffJson,
    });

    final trimmed = await HanassikStore.load(
      maxTotalStorageBytes: oneByteShortBudget,
    );
    expect(trimmed.recoveredFromStorage, isTrue);
    expect(trimmed.staff, hasLength(1));
    expect(trimmed.staff.single.id, 's-1');

    final trimmedSavedOps = (await SharedPreferences.getInstance())
        .getString('hanassik.operations')!;
    expect(
      HanassikStore.utf8ByteLength(trimmedSavedOps),
      lessThanOrEqualTo(oneByteShortBudget - 4),
    );
  });
}
