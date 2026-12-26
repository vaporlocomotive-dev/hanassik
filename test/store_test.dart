import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hanassik/hanassik_store.dart';
import 'package:hanassik/helpdesk_templates.dart';
import 'package:hanassik/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _templatesKey = 'hanassik.templates';
const _runsKey = 'hanassik.runs';
const _operationsKey = 'hanassik.operations';
const _oneByOnePngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('load recovers from corrupted storage JSON without throwing', () async {
    SharedPreferences.setMockInitialValues({
      _templatesKey: '{not valid json',
      _runsKey: '{"not":"a list"}',
    });

    final store = await HanassikStore.load();
    final preferences = await SharedPreferences.getInstance();

    expect(store.recoveredFromStorage, isTrue);
    expect(store.templates, isEmpty);
    expect(store.runs, isEmpty);
    expect(preferences.getString(_templatesKey), '[]');
    expect(preferences.getString(_runsKey), '[]');
  });

  test('load keeps valid templates and skips invalid template entries',
      () async {
    SharedPreferences.setMockInitialValues({
      _templatesKey: jsonEncode([
        {
          'id': 'valid',
          'title': '  유효한 템플릿  ',
          'steps': ['  첫 번째  ', '', '두 번째'],
        },
        {
          'id': 'empty-title',
          'title': ' ',
          'steps': ['단계'],
        },
        {
          'id': 'empty-steps',
          'title': '빈 단계',
          'steps': [' ', ''],
        },
        'not a map',
      ]),
      _runsKey: '[]',
    });

    final store = await HanassikStore.load();

    expect(store.recoveredFromStorage, isTrue);
    expect(store.templates, hasLength(1));
    expect(store.templates.first.id, 'valid');
    expect(store.templates.first.title, '유효한 템플릿');
    expect(store.templates.first.steps, ['첫 번째', '두 번째']);
  });

  test('load repairs run checked lengths and trims text', () async {
    SharedPreferences.setMockInitialValues({
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'short',
          'templateTitle': '  짧은 체크  ',
          'steps': ['  첫 번째  ', '두 번째', '세 번째'],
          'checked': [true],
          'startedAt': '2026-06-24T00:00:00.000Z',
        },
        {
          'id': 'long',
          'templateTitle': '긴 체크',
          'steps': ['하나'],
          'checked': [false, true],
          'startedAt': '2026-06-24T00:00:00.000Z',
        },
      ]),
    });

    final store = await HanassikStore.load();

    expect(store.recoveredFromStorage, isTrue);
    expect(store.runs, hasLength(2));
    expect(store.runs[0].title, '짧은 체크');
    expect(store.runs[0].templateTitle, '짧은 체크');
    expect(store.runs[0].steps, ['첫 번째', '두 번째', '세 번째']);
    expect(store.runs[0].checked, [true, false, false]);
    expect(store.runs[1].checked, [false]);
  });

  test('default template is not seeded again after templates are deleted',
      () async {
    final firstLoad = await HanassikStore.load();

    expect(firstLoad.templates, hasLength(helpdeskTemplates.length));
    expect(
      firstLoad.templates.map((template) => template.id),
      helpdeskTemplates.map((template) => template.id),
    );

    for (final template in List<WorkTemplate>.from(firstLoad.templates)) {
      await firstLoad.deleteTemplate(template.id);
    }

    expect(firstLoad.templates, isEmpty);

    final secondLoad = await HanassikStore.load();

    expect(secondLoad.templates, isEmpty);
    expect(secondLoad.recoveredFromStorage, isFalse);
  });

  test('updateTemplate edits an existing template in place', () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);

    await store.addTemplate('기존 템플릿', ['첫 번째']);

    final originalId = store.templates.single.id;

    final updated = await store.updateTemplate(
      originalId,
      '  수정한 템플릿  ',
      ['', '  새 첫 번째  ', '새 두 번째'],
    );

    expect(updated, isTrue);
    expect(store.templates, hasLength(1));
    expect(store.templates.single.id, originalId);
    expect(store.templates.single.title, '수정한 템플릿');
    expect(store.templates.single.steps, ['새 첫 번째', '새 두 번째']);

    final missingUpdate = await store.updateTemplate(
      'missing',
      '없는 템플릿',
      ['단계'],
    );
    final invalidUpdate = await store.updateTemplate(
      originalId,
      ' ',
      ['단계'],
    );

    expect(missingUpdate, isFalse);
    expect(invalidUpdate, isFalse);
    expect(store.templates.single.title, '수정한 템플릿');
  });

  test('addTemplate and startRun apply storage limits', () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);
    final longTitle = _repeat('제목', 60);
    final longStep = _repeat('단계', 100);
    final manySteps = List<String>.generate(
      25,
      (index) => ' $longStep $index ',
    );

    await store.addTemplate(' $longTitle ', ['', '   ', ...manySteps]);

    expect(store.templates, hasLength(1));
    expect(store.templates.first.title.length, HanassikStore.maxTitleLength);
    expect(store.templates.first.steps,
        hasLength(HanassikStore.maxStepsPerTemplate));
    expect(
      store.templates.first.steps.every(
        (step) =>
            step.isNotEmpty &&
            step == step.trim() &&
            step.length <= HanassikStore.maxStepLength,
      ),
      isTrue,
    );

    await store.addTemplate('   ', ['유효한 단계']);
    await store.addTemplate('빈 단계', [' ', '']);

    expect(store.templates, hasLength(1));

    final originalTemplateId = store.templates.first.id;
    for (var index = 1; index < HanassikStore.maxSavedTemplates; index++) {
      expect(await store.addTemplate('템플릿 $index', ['단계 $index']), isTrue);
    }

    await expectLater(
      store.addTemplate('한도 초과', ['단계']),
      throwsA(isA<HanassikCapacityException>()),
    );
    expect(store.templates, hasLength(HanassikStore.maxSavedTemplates));
    expect(store.templates.last.id, originalTemplateId);

    expect(
      await store.startRun(
        WorkTemplate(id: 'dirty', title: ' $longTitle ', steps: manySteps),
        title: ' $longTitle ',
        note: ' ${_repeat('메모', 600)} ',
      ),
      isTrue,
    );

    expect(store.runs.first.title.length, HanassikStore.maxTitleLength);
    expect(store.runs.first.templateTitle.length, HanassikStore.maxTitleLength);
    expect(store.runs.first.note.length, HanassikStore.maxRunNoteLength);
    expect(
        store.runs.first.steps, hasLength(HanassikStore.maxStepsPerTemplate));
    expect(
        store.runs.first.checked, hasLength(HanassikStore.maxStepsPerTemplate));

    final originalRunId = store.runs.first.id;
    for (var index = 1; index < HanassikStore.maxSavedRuns; index++) {
      expect(
        await store.startRun(
          WorkTemplate(id: 'run-$index', title: '진행 $index', steps: ['단계']),
        ),
        isTrue,
      );
    }

    await expectLater(
      store.startRun(store.templates.first),
      throwsA(isA<HanassikCapacityException>()),
    );
    expect(store.runs, hasLength(HanassikStore.maxSavedRuns));
    expect(store.runs.last.id, originalRunId);

    expect(
      await store.startRun(
        WorkTemplate(id: 'bad-title', title: ' ', steps: ['단계']),
      ),
      isFalse,
    );
    expect(
      await store.startRun(
        WorkTemplate(id: 'bad-steps', title: '진행', steps: [' ', '']),
      ),
      isFalse,
    );

    expect(store.runs, hasLength(HanassikStore.maxSavedRuns));
    expect(await store.deleteRun(originalRunId), isTrue);
    expect(await store.startRun(store.templates.first), isTrue);
    expect(store.runs, hasLength(HanassikStore.maxSavedRuns));

    // Storage recovery still trims oversized saved lists above the 100-item cap.
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: jsonEncode([
        for (var index = 0;
            index < HanassikStore.maxSavedTemplates + 5;
            index++)
          {
            'id': 'tpl-$index',
            'title': '템플릿 $index',
            'steps': ['단계'],
          },
      ]),
      _runsKey: jsonEncode([
        for (var index = 0; index < HanassikStore.maxSavedRuns + 5; index++)
          {
            'id': 'run-$index',
            'title': '업무 $index',
            'templateTitle': '업무 $index',
            'note': '',
            'steps': ['단계'],
            'checked': [false],
            'startedAt': '2026-06-24T00:00:00.000Z',
          },
      ]),
    });

    final trimmedStore = await HanassikStore.load();
    expect(trimmedStore.recoveredFromStorage, isTrue);
    expect(trimmedStore.templates, hasLength(HanassikStore.maxSavedTemplates));
    expect(trimmedStore.runs, hasLength(HanassikStore.maxSavedRuns));
  });

  test('updateRunDetails edits title and note including completed work',
      () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);

    await store.startRun(
      WorkTemplate(id: 'active', title: '기본 업무', steps: ['확인']),
    );

    final runId = store.runs.single.id;
    final updated = await store.updateRunDetails(
      runId,
      title: '  현장 점검  ',
      note: '  사진 확인 후 공유  ',
    );

    expect(updated, isTrue);
    expect(store.runs.single.title, '현장 점검');
    expect(store.runs.single.note, '사진 확인 후 공유');

    final savedRuns = jsonDecode(preferences.getString(_runsKey)!) as List;
    final savedRun = savedRuns.single as Map<String, dynamic>;
    expect(savedRun['title'], '현장 점검');
    expect(savedRun['note'], '사진 확인 후 공유');

    final invalidUpdate = await store.updateRunDetails(
      runId,
      title: ' ',
      note: '무시',
    );

    expect(invalidUpdate, isFalse);
    expect(store.runs.single.title, '현장 점검');
    expect(store.runs.single.note, '사진 확인 후 공유');

    await store.toggleStep(runId, 0, true);
    final completedUpdate = await store.updateRunDetails(
      runId,
      title: '완료 후 수정',
      note: '',
    );

    expect(completedUpdate, isTrue);
    expect(store.runs.single.title, '완료 후 수정');
    expect(store.runs.single.isDone, isTrue);
  });

  test('ticket metadata and waiting survive reload and concurrent checks',
      () async {
    final store = await HanassikStore.load();
    await store.startRun(
      WorkTemplate(id: 'ticket', title: '장비 점검', steps: ['확인', '검증']),
      ticketId: ' INC-123 ',
      requester: ' 홍길동 ',
      asset: ' NB-001 ',
      priority: RunPriority.urgent,
    );
    final id = store.runs.single.id;
    expect(await store.setRunWaiting(id, true), isTrue);

    final reloaded = await HanassikStore.load();
    final waiting = reloaded.runs.single;
    expect(reloaded.recoveredFromStorage, isFalse);
    expect(waiting.ticketId, 'INC-123');
    expect(waiting.requester, '홍길동');
    expect(waiting.asset, 'NB-001');
    expect(waiting.priority, RunPriority.urgent);
    expect(waiting.isWaiting, isTrue);

    await Future.wait([
      reloaded.toggleStep(id, 0, true),
      reloaded.toggleStep(id, 1, true),
    ]);
    final completed = (await HanassikStore.load()).runs.single;
    expect(completed.checked, [true, true]);
    expect(completed.isWaiting, isFalse);
    expect(completed.endedAt, isNotNull);
    expect(await reloaded.setRunWaiting(id, true), isFalse);
    await reloaded.toggleStep(id, 0, false);
    expect(reloaded.runs.single.statusLabel, '진행 중');
  });

  test('legacy preferences recover wrong types and keep an empty note',
      () async {
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': 'old-invalid',
      _templatesKey: true,
      _runsKey: jsonEncode([
        {
          'id': 'legacy-run',
          'templateTitle': '장비 점검',
          'note': '',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
        },
      ]),
    });
    final first = await HanassikStore.load();
    expect(first.recoveredFromStorage, isTrue);
    expect(first.templates, isEmpty);
    final second = await HanassikStore.load();
    expect(second.recoveredFromStorage, isFalse);
    expect(second.runs.single.note, isEmpty);
    expect(second.runs.single.priority, RunPriority.normal);
    expect(await second.addHelpdeskTemplates(), helpdeskTemplates.length);
    expect(await second.addHelpdeskTemplates(), 0);
  });

  test(
      'backup restores evidence and edited presets without replacing local work',
      () async {
    final store = await HanassikStore.load();
    final preset = store.templates.first;
    await store.updateTemplate(preset.id, '회사 맞춤 절차', preset.steps);
    await store.startRun(
      preset,
      ticketId: 'INC-12',
      priority: RunPriority.high,
    );
    final id = store.runs.single.id;
    await store.setRunWaiting(id, true);
    await store.addAttachments(id, [
      WorkAttachment(
        id: 'evidence',
        name: 'test.txt',
        dataBase64: base64Encode([1, 2, 3]),
      ),
    ]);
    final backup = store.exportBackup();

    SharedPreferences.setMockInitialValues({});
    final target = await HanassikStore.load();
    expect(
      await target.importBackup(backup),
      (templates: 1, runs: 1, staff: 0, assets: 0),
    );
    await target.updateRunDetails(id, title: '기기에서 편집', note: '기기 메모');
    expect(
      await target.importBackup(backup),
      (templates: 0, runs: 0, staff: 0, assets: 0),
    );
    final saved = await HanassikStore.load();
    expect(saved.templates.first.title, '회사 맞춤 절차');
    expect(saved.runs.single.title, '기기에서 편집');
    expect(saved.runs.single.ticketId, 'INC-12');
    expect(saved.runs.single.isWaiting, isTrue);
    expect(saved.runs.single.attachments.single.bytes, [1, 2, 3]);

    final invalid = jsonDecode(utf8.decode(backup)) as Map<String, dynamic>;
    (invalid['runs'] as List).add({'id': 42});
    await expectLater(
      target.importBackup(utf8.encode(jsonEncode(invalid))),
      throwsFormatException,
    );
    await expectLater(
      target.importBackup(Uint8List.fromList([0xff])),
      throwsFormatException,
    );
    expect(target.runs.single.id, id);
  });

  test('troubleshooting history survives completion and backup', () async {
    final source = await HanassikStore.load();
    final plan = source.templates.first;
    await source.startRun(plan, ticketId: 'HELP-202');
    final id = source.runs.single.id;
    await expectLater(
      source.addTroubleshootingEntry(id, TroubleshootingStage.symptom, ' '),
      throwsA(isA<OperationsException>()),
    );
    await Future.wait([
      source.addTroubleshootingEntry(
        id,
        TroubleshootingStage.symptom,
        ' 연결 오류 ',
      ),
      source.addTroubleshootingEntry(
        id,
        TroubleshootingStage.diagnosis,
        '다른 장비와 비교',
      ),
      source.addTroubleshootingEntry(
        id,
        TroubleshootingStage.action,
        '승인된 설정 복구',
      ),
    ]);
    for (var index = 0; index < plan.steps.length; index++) {
      await source.toggleStep(id, index, true);
    }
    await source.addTroubleshootingEntry(
      id,
      TroubleshootingStage.outcome,
      '사용자 확인 완료',
    );
    final backup = source.exportBackup();

    SharedPreferences.setMockInitialValues({});
    final target = await HanassikStore.load();
    await target.importBackup(backup);
    final recovered = await HanassikStore.load();
    expect(recovered.recoveredFromStorage, isFalse);
    final run = recovered.runs.single;
    expect(run.isDone, isTrue);
    expect(
      run.troubleshooting.map((entry) => entry.stage),
      TroubleshootingStage.values,
    );
    expect(
      run.troubleshooting.map((entry) => entry.text),
      ['연결 오류', '다른 장비와 비교', '승인된 설정 복구', '사용자 확인 완료'],
    );
    expect(run.troubleshooting.map((entry) => entry.id).toSet(), hasLength(4));
  });

  test('deleteCompletedRuns removes only completed runs', () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);

    await store.startRun(
      WorkTemplate(id: 'done', title: '완료 업무', steps: ['마무리']),
    );
    await store.startRun(
      WorkTemplate(id: 'active', title: '진행 업무', steps: ['확인']),
    );

    final doneRun = store.runs.firstWhere(
      (run) => run.templateTitle == '완료 업무',
    );
    await store.toggleStep(doneRun.id, 0, true);

    final deletedCount = await store.deleteCompletedRuns();

    expect(deletedCount, 1);
    expect(store.runs, hasLength(1));
    expect(store.runs.single.templateTitle, '진행 업무');
    expect(store.runs.single.isDone, isFalse);

    final secondDeleteCount = await store.deleteCompletedRuns();

    expect(secondDeleteCount, 0);
    expect(store.runs, hasLength(1));
  });

  test('toggleStep records and clears run end time', () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);
    await store.startRun(
      WorkTemplate(id: 'timed', title: '시간 기록 업무', steps: ['마무리']),
    );

    final runId = store.runs.single.id;

    await store.toggleStep(runId, 0, true);

    expect(store.runs.single.isDone, isTrue);
    expect(store.runs.single.endedAt, isNotNull);

    final savedRuns = jsonDecode(preferences.getString(_runsKey)!) as List;
    expect(savedRuns.single, contains('endedAt'));
    expect(savedRuns.single['endedAt'], isA<String>());

    await store.toggleStep(runId, 0, false);

    expect(store.runs.single.isDone, isFalse);
    expect(store.runs.single.endedAt, isNull);
  });

  test('addAttachments stores valid run attachments and applies limits',
      () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);
    await store.startRun(
      WorkTemplate(id: 'attached', title: '첨부 업무', steps: ['확인']),
    );

    final runId = store.runs.single.id;
    final saved = await store.addAttachments(
      runId,
      [
        WorkAttachment(
          id: 'image',
          name: '  현장 사진.png  ',
          dataBase64: _oneByOnePngBase64,
          mimeType: ' image/png ',
        ),
        WorkAttachment(
          id: 'empty',
          name: '빈 파일',
          dataBase64: '',
        ),
        WorkAttachment(
          id: 'oversized',
          name: 'large.bin',
          dataBase64: base64Encode(List.filled(
            HanassikStore.maxAttachmentBytes + 1,
            0,
          )),
        ),
        for (var index = 0; index < 10; index++)
          WorkAttachment(
            id: 'extra-$index',
            name: '추가 $index.txt',
            dataBase64: base64Encode([index]),
            mimeType: 'text/plain',
          ),
      ],
    );

    expect(saved, isTrue);
    expect(store.runs.single.attachments,
        hasLength(HanassikStore.maxAttachmentsPerRun));
    expect(store.runs.single.attachments.first.name, '현장 사진.png');
    expect(store.runs.single.attachments.first.mimeType, 'image/png');
    expect(store.runs.single.attachments.any((item) => item.id == 'oversized'),
        isFalse);

    final savedRuns = jsonDecode(preferences.getString(_runsKey)!) as List;
    expect(savedRuns.single['attachments'], isA<List>());
    expect(savedRuns.single['attachments'],
        hasLength(HanassikStore.maxAttachmentsPerRun));
  });

  test('attachment total limit preserves existing data', () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);
    await store.startRun(
      WorkTemplate(id: 'attached', title: '첨부 업무', steps: ['확인']),
    );
    final run = store.runs.single;
    final existing = WorkAttachment(
      id: 'existing',
      name: 'existing.bin',
      dataBase64: 'A' * HanassikStore.maxTotalAttachmentEncodedBytes,
    );
    store.runs[0] = run.copyWith(attachments: [existing]);

    final saved = await store.addAttachments(run.id, [
      WorkAttachment(id: 'new', name: 'new.txt', dataBase64: 'AA=='),
    ]);

    expect(saved, isFalse);
    expect(store.runs.single.attachments.single.id, 'existing');
  });

  test('load enforces total attachment storage budget across runs', () async {
    final chunkBase64 = base64Encode(Uint8List(2097150));
    SharedPreferences.setMockInitialValues({
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        for (var index = 0; index < 11; index++)
          {
            'id': 'run-$index',
            'templateTitle': '첨부 예산 $index',
            'steps': ['확인'],
            'checked': [false],
            'startedAt': '2026-06-24T00:00:00.000Z',
            'attachments': [
              {
                'id': 'att-$index',
                'name': 'file-$index.bin',
                'dataBase64': chunkBase64,
              },
            ],
          },
      ]),
    });

    final store = await HanassikStore.load();

    expect(store.recoveredFromStorage, isTrue);
    expect(store.runs, hasLength(11));
    for (var index = 0; index < 10; index++) {
      expect(store.runs[index].attachments, hasLength(1));
    }
    expect(store.runs[10].attachments, isEmpty);

    final cleared = store.runs.first.attachments.single
        .copyWith(mimeType: 'text/plain')
        .copyWith(clearMimeType: true);
    expect(cleared.mimeType, isNull);
  });

  test('load recovers invalid attachments and removeAttachment deletes one',
      () async {
    SharedPreferences.setMockInitialValues({
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'run',
          'templateTitle': '첨부 복구',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            {
              'id': 'valid',
              'name': '사진.jpg',
              'dataBase64': base64Encode(_minimalJpeg(1, 1)),
              'mimeType': 'image/jpeg',
            },
            {
              'id': 'spoofed-image',
              'name': 'fake.png',
              'dataBase64': base64Encode([1, 2, 3]),
              'mimeType': 'image/png',
            },
            {
              'id': 'huge-png',
              'name': 'bomb.png',
              'dataBase64': base64Encode(_minimalPng(5000, 1)),
              'mimeType': 'image/png',
            },
            {
              'id': 'broken',
              'name': '깨진 파일',
              'dataBase64': 'not-base64',
            },
          ],
        },
      ]),
    });

    final store = await HanassikStore.load();

    expect(store.recoveredFromStorage, isTrue);
    expect(store.runs.single.attachments, hasLength(1));
    expect(store.runs.single.attachments.single.id, 'valid');

    final removed = await store.removeAttachment('run', 'valid');

    expect(removed, isTrue);
    expect(store.runs.single.attachments, isEmpty);
  });

  test('inspectImageBytes validates headers, dimensions, animation, and types',
      () {
    final validPng = HanassikStore.inspectImageBytes(_minimalPng(100, 200));
    expect(validPng.isValid, isTrue);
    expect(validPng.mimeType, 'image/png');
    expect(validPng.pixelCount, 20000);

    expect(
        HanassikStore.inspectImageBytes(_minimalPng(4097, 1)).isValid, isFalse);
    expect(HanassikStore.inspectImageBytes(_minimalPng(4096, 4096)).isValid,
        isFalse);
    expect(
      HanassikStore.inspectImageBytes(
        _minimalPng(10, 10, apngFrames: HanassikStore.maxImageFrames + 1),
      ).isValid,
      isFalse,
    );

    final validJpeg = HanassikStore.inspectImageBytes(_minimalJpeg(640, 480));
    expect(validJpeg.isValid, isTrue);
    expect(validJpeg.mimeType, 'image/jpeg');
    expect(HanassikStore.inspectImageBytes(_minimalJpeg(5000, 10)).isValid,
        isFalse);

    final validGif =
        HanassikStore.inspectImageBytes(_minimalGif(10, 10, frames: 2));
    expect(validGif.isValid, isTrue);
    expect(validGif.mimeType, 'image/gif');
    expect(validGif.frameCount, 2);
    expect(
      HanassikStore.inspectImageBytes(
        _minimalGif(10, 10, frames: HanassikStore.maxImageFrames + 1),
      ).isValid,
      isFalse,
    );
    expect(
      HanassikStore.inspectImageBytes(
        _minimalGif(10, 10, frames: 2, delayCs: 1000),
      ).isValid,
      isFalse,
    );

    final validWebp = HanassikStore.inspectImageBytes(_minimalWebpVp8l(32, 16));
    expect(validWebp.isValid, isTrue);
    expect(validWebp.mimeType, 'image/webp');
    expect(
      HanassikStore.inspectImageBytes(
        _minimalAnimatedWebp(10, 10, frames: HanassikStore.maxImageFrames + 1),
      ).isValid,
      isFalse,
    );

    final validBmp = HanassikStore.inspectImageBytes(_minimalBmp(16, 16));
    expect(validBmp.isValid, isTrue);
    expect(validBmp.mimeType, 'image/bmp');
    expect(
        HanassikStore.inspectImageBytes(_minimalBmp(5000, 1)).isValid, isFalse);

    final plainText =
        HanassikStore.inspectImageBytes(Uint8List.fromList(utf8.encode('hi')));
    expect(plainText.isRecognizedImage, isFalse);
    expect(plainText.isValid, isFalse);
  });

  test('addAttachments enforces image validation and per-run pixel budget',
      () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);
    await store.startRun(
      WorkTemplate(id: 'img-budget', title: '이미지 제한', steps: ['확인']),
    );
    final runId = store.runs.single.id;

    // 4000x4000 = 16M pixels; two fit within 32M per-run budget, third is rejected.
    final bigValidPng = base64Encode(_minimalPng(4000, 4000));
    final saved = await store.addAttachments(runId, [
      WorkAttachment(
        id: 'spoof',
        name: 'spoof.png',
        dataBase64: base64Encode([1, 2, 3]),
        mimeType: 'image/png',
      ),
      WorkAttachment(
        id: 'mislabeled',
        name: 'actually-png.jpg',
        dataBase64: bigValidPng,
        mimeType: 'image/jpeg',
      ),
      WorkAttachment(
        id: 'second',
        name: 'second.png',
        dataBase64: bigValidPng,
        mimeType: 'image/png',
      ),
      WorkAttachment(
        id: 'third-over-budget',
        name: 'third.png',
        dataBase64: _oneByOnePngBase64,
        mimeType: 'image/png',
      ),
    ]);

    expect(saved, isTrue);
    expect(store.runs.single.attachments, hasLength(2));
    expect(store.runs.single.attachments.first.id, 'mislabeled');
    expect(store.runs.single.attachments.first.mimeType, 'image/png');
    expect(
      store.runs.single.attachments.any((a) => a.id == 'third-over-budget'),
      isFalse,
    );
  });

  test('load enforces total attachment encoded byte limit across runs',
      () async {
    final chunkBase64 = base64Encode(
      List<int>.filled(HanassikStore.maxAttachmentBytes, 1),
    );
    SharedPreferences.setMockInitialValues({
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        for (var runIndex = 0; runIndex < 3; runIndex++)
          {
            'id': 'run-$runIndex',
            'templateTitle': '대용량 복구 $runIndex',
            'steps': ['확인'],
            'checked': [false],
            'startedAt': '2026-06-24T00:00:00.000Z',
            'attachments': [
              for (var fileIndex = 0;
                  fileIndex < HanassikStore.maxAttachmentsPerRun;
                  fileIndex++)
                {
                  'id': 'att-$runIndex-$fileIndex',
                  'name': 'file-$runIndex-$fileIndex.bin',
                  'dataBase64': chunkBase64,
                },
            ],
          },
      ]),
    });

    final store = await HanassikStore.load();

    expect(store.recoveredFromStorage, isTrue);
    expect(
      store.totalAttachmentEncodedBytes,
      lessThanOrEqualTo(HanassikStore.maxTotalAttachmentEncodedBytes),
    );
    final totalCount = store.runs.fold<int>(
      0,
      (sum, run) => sum + run.attachments.length,
    );
    expect(totalCount, 9);
  });

  test('addAttachments sanitizes path traversal attachment names', () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);
    await store.startRun(
      WorkTemplate(id: 'attached', title: '이름 정리', steps: ['확인']),
    );

    final saved = await store.addAttachments(store.runs.single.id, [
      WorkAttachment(
        id: 'trav',
        name: '../../file_picker_evil/report.pdf',
        dataBase64: base64Encode([1, 2, 3]),
        mimeType: 'application/pdf',
      ),
      WorkAttachment(
        id: 'trav-valid-pdf',
        name: '../../file_picker_evil/valid.pdf',
        dataBase64: base64Encode(utf8.encode('%PDF-1.4\n')),
        mimeType: 'application/pdf',
      ),
      WorkAttachment(
        id: 'dots',
        name: '..',
        dataBase64: base64Encode([4, 5, 6]),
      ),
    ]);

    expect(saved, isTrue);
    expect(store.runs.single.attachments, hasLength(2));
    expect(store.runs.single.attachments[0].name, 'report.pdf');
    expect(store.runs.single.attachments[0].mimeType, isNull);
    expect(store.runs.single.attachments[1].name, 'valid.pdf');
    expect(store.runs.single.attachments[1].mimeType, 'application/pdf');
  });

  test('WorkRun exposes remaining count and next unchecked step', () {
    final run = WorkRun(
      id: 'run',
      title: '점검',
      templateTitle: '점검',
      steps: ['첫 번째', '두 번째', '세 번째'],
      checked: [true, false, false],
      startedAt: DateTime(2026, 6, 24),
    );

    expect(run.completedCount, 1);
    expect(run.remainingCount, 2);
    expect(run.nextUncheckedIndex, 1);

    final doneRun = run.copyWith(checked: [true, true, true]);

    expect(doneRun.remainingCount, 0);
    expect(doneRun.nextUncheckedIndex, isNull);
  });

  test('load bounds JSON depth, object field count, list scan, and ID length',
      () async {
    final deeplyNested = '${'[' * 2000}${']' * 2000}';
    SharedPreferences.setMockInitialValues({
      _templatesKey: deeplyNested,
      _runsKey: deeplyNested,
    });

    final nestedStore = await HanassikStore.load();
    expect(nestedStore.recoveredFromStorage, isTrue);
    expect(nestedStore.templates, isEmpty);
    expect(nestedStore.runs, isEmpty);

    final bloatedObject = <String, dynamic>{
      'id': 'bloated',
      'title': '과다 필드',
      'steps': ['단계'],
      for (var i = 0; i < HanassikStore.maxJsonObjectFields + 5; i++)
        'extra_$i': i,
    };
    const bracketTitle = '[[[[[[[[[[[[[[[[[[[[제목]]]]]]]]]]]]]]]]]]]]';
    SharedPreferences.setMockInitialValues({
      _templatesKey: jsonEncode([
        bloatedObject,
        {
          'id': 'x' * (HanassikStore.maxIdLength + 10),
          'title': bracketTitle,
          'steps': ['단계\u202E1'],
        },
        for (var i = 0; i < HanassikStore.maxDecodedListItems + 20; i++)
          'invalid-$i',
      ]),
      _runsKey: '[]',
    });

    final store = await HanassikStore.load();
    expect(store.recoveredFromStorage, isTrue);
    expect(store.templates, hasLength(1));
    expect(store.templates.single.title, bracketTitle);
    expect(store.templates.single.steps, ['단계1']);
    expect(
      store.templates.single.id.length,
      lessThanOrEqualTo(HanassikStore.maxIdLength),
    );
  });

  test('sanitizes attachment names, MIME allowlist, and text hygiene',
      () async {
    expect(
      HanassikStore.sanitizeAttachmentName('../../etc/passwd'),
      'passwd',
    );
    expect(
      HanassikStore.sanitizeAttachmentName(r'..\Windows\System32\cmd.exe'),
      'cmd.exe',
    );
    expect(
      HanassikStore.sanitizeAttachmentName('invoice_\u202Egnp.exe'),
      'invoice_gnp.exe',
    );
    expect(
      HanassikStore.sanitizeAttachmentName('evil.exe\x00.png'),
      'evil.exe.png',
    );
    expect(HanassikStore.sanitizeAttachmentName('..'), isNull);
    expect(HanassikStore.sanitizeAttachmentName('.'), isNull);
    expect(HanassikStore.sanitizeAttachmentName('folder/..'), isNull);
    expect(HanassikStore.sanitizeAttachmentName('folder/'), isNull);
    expect(HanassikStore.sanitizeAttachmentName('\x00\u202E'), isNull);

    final svgBytes = Uint8List.fromList(utf8.encode('<svg><script/></svg>'));
    final htmlBytes = Uint8List.fromList(utf8.encode('<html><script/></html>'));
    final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.7\n'));

    expect(HanassikStore.detectNonImageMimeType('fake.pdf', htmlBytes), isNull);
    expect(
      HanassikStore.detectNonImageMimeType('real.pdf', pdfBytes),
      'application/pdf',
    );
    expect(HanassikStore.detectNonImageMimeType('evil.svg', svgBytes), isNull);
    expect(
      HanassikStore.detectNonImageMimeType('evil.html', htmlBytes),
      isNull,
    );

    SharedPreferences.setMockInitialValues({
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'run-1',
          'title': '업무\u202E제목\x00',
          'templateTitle': '템플릿',
          'note': '첫째 줄\r\n둘째 줄\x00\u202E',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            {
              'id': 'svg-rejected',
              'name': 'vector.svg',
              'dataBase64': base64Encode(svgBytes),
              'mimeType': 'IMAGE/SVG+XML',
            },
            {
              'id': 'traversal-rejected',
              'name': '../..',
              'dataBase64': base64Encode([1, 2, 3]),
              'mimeType': 'text/plain',
            },
            {
              'id': 'html-stripped',
              'name': '../../report.html',
              'dataBase64': base64Encode(htmlBytes),
              'mimeType': 'text/html',
            },
            {
              'id': 'fake-pdf-stripped',
              'name': 'fake.pdf',
              'dataBase64': base64Encode(htmlBytes),
              'mimeType': 'application/pdf',
            },
            {
              'id': 'real-pdf-kept',
              'name': 'real.pdf',
              'dataBase64': base64Encode(pdfBytes),
              'mimeType': 'APPLICATION/PDF',
            },
            {
              'id': 'upper-png-normalized',
              'name': 'photo.png',
              'dataBase64': _oneByOnePngBase64,
              'mimeType': 'IMAGE/PNG',
            },
          ],
        },
      ]),
    });

    final store = await HanassikStore.load();
    expect(store.recoveredFromStorage, isTrue);
    final run = store.runs.single;
    expect(run.title, '업무제목');
    expect(run.note, '첫째 줄\n둘째 줄');
    expect(run.attachments.map((a) => a.id), [
      'html-stripped',
      'fake-pdf-stripped',
      'real-pdf-kept',
      'upper-png-normalized',
    ]);
    expect(run.attachments[0].name, 'report.html');
    expect(run.attachments[0].mimeType, isNull);
    expect(run.attachments[1].mimeType, isNull);
    expect(run.attachments[2].mimeType, 'application/pdf');
    expect(run.attachments[3].mimeType, 'image/png');
  });

  test('inspectImageBytes blocks malformed header and animation bypasses', () {
    // 1. PNG with >512 ancillary chunks smuggling acTL past scan cap
    final smuggledApng = BytesBuilder()
      ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    final ihdr = ByteData(13)
      ..setUint32(0, 10, Endian.big)
      ..setUint32(4, 10, Endian.big)
      ..setUint8(8, 8)
      ..setUint8(9, 2);
    _addPngChunk(smuggledApng, 'IHDR', ihdr.buffer.asUint8List());
    for (var i = 0; i < 515; i++) {
      _addPngChunk(smuggledApng, 'tEXt', const []);
    }
    final hugeActl = ByteData(8)
      ..setUint32(0, 999, Endian.big)
      ..setUint32(4, 0, Endian.big);
    _addPngChunk(smuggledApng, 'acTL', hugeActl.buffer.asUint8List());
    _addPngChunk(smuggledApng, 'IEND', const []);
    expect(
      HanassikStore.inspectImageBytes(smuggledApng.takeBytes()).isValid,
      isFalse,
    );

    // 2. PNG with fcTL frame larger than IHDR canvas
    final badFctlPng = BytesBuilder()
      ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    _addPngChunk(badFctlPng, 'IHDR', ihdr.buffer.asUint8List());
    final oneFrameActl = ByteData(8)
      ..setUint32(0, 1, Endian.big)
      ..setUint32(4, 0, Endian.big);
    _addPngChunk(badFctlPng, 'acTL', oneFrameActl.buffer.asUint8List());
    final oversizedFctl = ByteData(26)
      ..setUint32(4, 20, Endian.big)
      ..setUint32(8, 10, Endian.big);
    _addPngChunk(badFctlPng, 'fcTL', oversizedFctl.buffer.asUint8List());
    _addPngChunk(badFctlPng, 'IEND', const []);
    expect(
      HanassikStore.inspectImageBytes(badFctlPng.takeBytes()).isValid,
      isFalse,
    );

    // 3. Truncated PNG missing IDAT/IEND
    final truncatedPng = BytesBuilder()
      ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    _addPngChunk(truncatedPng, 'IHDR', ihdr.buffer.asUint8List());
    expect(
      HanassikStore.inspectImageBytes(truncatedPng.takeBytes()).isValid,
      isFalse,
    );

    // 4. JPEG with non-0xFF garbage before SOF
    final badJpeg = Uint8List.fromList([
      0xFF,
      0xD8,
      0xFF,
      0xE0,
      0x00,
      0x02,
      0x41, // Stray garbage byte instead of 0xFF marker
      ..._minimalJpeg(10, 10).sublist(2),
    ]);
    expect(HanassikStore.inspectImageBytes(badJpeg).isValid, isFalse);

    // 5. WebP VP8X with animation flag cleared smuggling ANMF chunk
    final smuggledWebp = _minimalAnimatedWebp(10, 10, frames: 2);
    smuggledWebp[20] = 0x00; // Clear animation flag
    expect(HanassikStore.inspectImageBytes(smuggledWebp).isValid, isFalse);

    // 6. WebP VP8X animated with oversized ANMF frame dimensions (5000x10)
    final bombAnmfWebp = _minimalAnimatedWebp(10, 10, frames: 1);
    const anmfPayloadStart = 30 + 8;
    const hugeFrameWidth = 5000 - 1;
    bombAnmfWebp[anmfPayloadStart + 6] = hugeFrameWidth & 0xFF;
    bombAnmfWebp[anmfPayloadStart + 7] = (hugeFrameWidth >> 8) & 0xFF;
    bombAnmfWebp[anmfPayloadStart + 8] = (hugeFrameWidth >> 16) & 0xFF;
    expect(HanassikStore.inspectImageBytes(bombAnmfWebp).isValid, isFalse);

    // 7. Truncated BMP claiming 40-byte DIB header in 30 bytes
    final truncatedBmp = _minimalBmp(16, 16).sublist(0, 30);
    expect(HanassikStore.inspectImageBytes(truncatedBmp).isValid, isFalse);
  });

  test(
      'inspectImageBytes enforces cumulative animation pixel budgets and header bounds',
      () async {
    // 1. APNG cumulative pixel flood: 4000x4000 x 2 frames = 32M > 16M
    expect(
      HanassikStore.inspectImageBytes(
        _minimalPng(4000, 4000, apngFrames: 2),
      ).isValid,
      isFalse,
    );
    expect(
      HanassikStore.inspectImageBytes(
        _minimalPng(1000, 1000, apngFrames: 17),
      ).isValid,
      isFalse,
    );
    final validApng = HanassikStore.inspectImageBytes(
      _minimalPng(1000, 1000, apngFrames: 16),
    );
    expect(validApng.isValid, isTrue);
    expect(validApng.totalPixels, 16000000);

    // 2. GIF cumulative pixel flood & per-run budget accounting
    expect(
      HanassikStore.inspectImageBytes(
        _minimalGif(4000, 4000, frames: 2),
      ).isValid,
      isFalse,
    );
    final budgetGifBytes = _minimalGif(1000, 1000, frames: 16);
    final validBudgetGif = HanassikStore.inspectImageBytes(budgetGifBytes);
    expect(validBudgetGif.isValid, isTrue);
    expect(validBudgetGif.totalPixels, 16000000);

    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);
    await store.startRun(
      WorkTemplate(id: 'anim-budget', title: '애니메이션 예산', steps: ['확인']),
    );
    final runId = store.runs.single.id;
    final budgetGifBase64 = base64Encode(budgetGifBytes);
    final saved = await store.addAttachments(runId, [
      WorkAttachment(
        id: 'gif-1',
        name: 'a.gif',
        dataBase64: budgetGifBase64,
        mimeType: 'image/gif',
      ),
      WorkAttachment(
        id: 'gif-2',
        name: 'b.gif',
        dataBase64: budgetGifBase64,
        mimeType: 'image/gif',
      ),
      WorkAttachment(
        id: 'gif-3-over-budget',
        name: 'c.gif',
        dataBase64: _oneByOnePngBase64,
        mimeType: 'image/png',
      ),
    ]);
    expect(saved, isTrue);
    expect(store.runs.single.attachments.map((a) => a.id), ['gif-1', 'gif-2']);

    // 3. WebP animated cumulative pixel flood, out-of-canvas ANMF, and inner VP8L smuggling
    expect(
      HanassikStore.inspectImageBytes(
        _minimalAnimatedWebp(4000, 4000, frames: 2),
      ).isValid,
      isFalse,
    );
    final offsetOverflowWebp = _minimalAnimatedWebp(10, 10, frames: 1);
    const anmfPayloadStart = 30 + 8;
    offsetOverflowWebp[anmfPayloadStart] =
        5; // frameX = 2 * 5 = 10 -> 10 + 1 > 10
    expect(
      HanassikStore.inspectImageBytes(offsetOverflowWebp).isValid,
      isFalse,
    );
    final smuggledInnerVp8lWebp = _animatedWebpWithInnerVp8l(
      canvasWidth: 10,
      canvasHeight: 10,
      frameWidth: 10,
      frameHeight: 10,
      innerWidth: 20,
      innerHeight: 10,
    );
    expect(
      HanassikStore.inspectImageBytes(smuggledInnerVp8lWebp).isValid,
      isFalse,
    );

    // 4. JPEG duplicate SOF smuggling
    final singleSof = _minimalJpeg(10, 10);
    final sofBody = singleSof.sublist(2, singleSof.length - 2);
    final dupSofJpeg = Uint8List.fromList([
      0xFF,
      0xD8,
      ...sofBody,
      ...sofBody,
      0xFF,
      0xD9,
    ]);
    expect(HanassikStore.inspectImageBytes(dupSofJpeg).isValid, isFalse);

    // 5. BMP pixel offset past end of file
    final badOffsetBmp = _minimalBmp(16, 16);
    ByteData.sublistView(badOffsetBmp).setUint32(10, 100, Endian.little);
    expect(HanassikStore.inspectImageBytes(badOffsetBmp).isValid, isFalse);
  });

  test(
      'inspectImageBytes enforces GIF trailer, frame bounds, GCE format, and sub-block cap',
      () {
    // Missing 0x3B trailer
    final fullGif = _minimalGif(10, 10, frames: 1);
    final noTrailerGif = fullGif.sublist(0, fullGif.length - 1);
    expect(HanassikStore.inspectImageBytes(noTrailerGif).isValid, isFalse);

    // Frame larger than logical screen (1x1 canvas, 10x10 frame)
    final oversizedFrameGif = _minimalGif(10, 10, frames: 1);
    ByteData.sublistView(oversizedFrameGif)
      ..setUint16(6, 1, Endian.little)
      ..setUint16(8, 1, Endian.little);
    expect(HanassikStore.inspectImageBytes(oversizedFrameGif).isValid, isFalse);

    // Invalid LZW minimum code size (0)
    final badLzwGif = _minimalGif(10, 10, frames: 1);
    // Header (13) + GCE (8) + Image Descriptor (10) = offset 31 is LZW min code size
    badLzwGif[31] = 0;
    expect(HanassikStore.inspectImageBytes(badLzwGif).isValid, isFalse);

    // Malformed GCE (missing 0x00 terminator)
    final badGceGif = _minimalGif(10, 10, frames: 1);
    badGceGif[13 + 7] = 1;
    expect(HanassikStore.inspectImageBytes(badGceGif).isValid, isFalse);

    // Sub-block cap exceeded (> maxGifSubBlocks)
    final subBlockStorm = BytesBuilder()..add(ascii.encode('GIF89a'));
    final lsd = ByteData(7)
      ..setUint16(0, 10, Endian.little)
      ..setUint16(2, 10, Endian.little);
    subBlockStorm.add(lsd.buffer.asUint8List());
    final desc = ByteData(10)
      ..setUint8(0, 0x2C)
      ..setUint16(5, 10, Endian.little)
      ..setUint16(7, 10, Endian.little);
    subBlockStorm
      ..add(desc.buffer.asUint8List())
      ..addByte(2); // LZW min code size
    for (var i = 0; i <= HanassikStore.maxGifSubBlocks; i++) {
      subBlockStorm
        ..addByte(1)
        ..addByte(0x4C);
    }
    subBlockStorm
      ..addByte(0)
      ..addByte(0x3B);
    expect(
      HanassikStore.inspectImageBytes(subBlockStorm.takeBytes()).isValid,
      isFalse,
    );
  });

  test('validates canonical base64 and decoded length before decoding', () {
    expect(HanassikStore.encodedBase64Length(0), 0);
    expect(HanassikStore.encodedBase64Length(-5), 0);
    expect(HanassikStore.encodedBase64Length(1), 4);
    expect(HanassikStore.encodedBase64Length(3), 4);
    expect(HanassikStore.encodedBase64Length(4), 8);

    expect(WorkAttachment.validatedDecodedLength('AA=='), 1);
    expect(WorkAttachment.validatedDecodedLength('AAA='), 2);
    expect(WorkAttachment.validatedDecodedLength('AAAA'), 3);

    // Rejects malformed / non-canonical encodings
    expect(WorkAttachment.validatedDecodedLength(''), isNull);
    expect(WorkAttachment.validatedDecodedLength('AAA'), isNull);
    expect(WorkAttachment.validatedDecodedLength('AA =='), isNull);
    expect(WorkAttachment.validatedDecodedLength('AA\n=='), isNull);
    expect(WorkAttachment.validatedDecodedLength('AA-_'), isNull);
    expect(WorkAttachment.validatedDecodedLength('AA=A'), isNull);
    expect(WorkAttachment.validatedDecodedLength('A==='), isNull);
    expect(WorkAttachment.validatedDecodedLength('AB=='), isNull);
    expect(WorkAttachment.validatedDecodedLength('AAB='), isNull);

    // Boundary: maxAttachmentBytes = 2 MiB (2097152 % 3 == 2 -> 1 '=' padding)
    final oneByteTooLarge = 'A' * HanassikStore.maxAttachmentEncodedLength;
    expect(
      WorkAttachment.validatedDecodedLength(
        oneByteTooLarge,
        maxDecodedBytes: HanassikStore.maxAttachmentBytes,
      ),
      isNull,
    );
    expect(HanassikStore.tryDecodeAttachmentBase64(oneByteTooLarge), isNull);

    final exactMax = '${'A' * (HanassikStore.maxAttachmentEncodedLength - 1)}=';
    expect(
      WorkAttachment.validatedDecodedLength(
        exactMax,
        maxDecodedBytes: HanassikStore.maxAttachmentBytes,
      ),
      HanassikStore.maxAttachmentBytes,
    );

    final nonCanonicalAttachment = WorkAttachment(
      id: 'bad-b64',
      name: 'bad.txt',
      dataBase64: 'AB==',
    );
    expect(() => nonCanonicalAttachment.byteLength, throwsFormatException);
    expect(() => nonCanonicalAttachment.bytes, throwsFormatException);

    final validAttachment = WorkAttachment(
      id: 'ok-b64',
      name: 'ok.txt',
      dataBase64: 'AA==',
    );
    expect(validAttachment.byteLength, 1);
    expect(validAttachment.bytes, Uint8List.fromList([0]));
  });

  test(
      'prevents duplicate ID shadowing across invalid entries and repairs run/attachment state',
      () async {
    final bigValidPng = base64Encode(_minimalPng(4000, 4000));
    SharedPreferences.setMockInitialValues({
      _templatesKey: jsonEncode([
        {
          'id': 'keep-tpl',
          'title': '   ', // invalid template attempting to shadow keep-tpl
          'steps': ['단계'],
        },
        {
          'id': 'keep-tpl',
          'title': '유효 템플릿',
          'steps': ['단계'],
        },
        {
          'id': 'keep-tpl', // duplicate valid template ID must be reassigned
          'title': '중복 템플릿',
          'steps': ['단계'],
        },
      ]),
      _runsKey: jsonEncode([
        {
          'id': 'keep-run',
          'templateTitle': '', // invalid run attempting to shadow keep-run
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T10:00:00.000Z',
        },
        {
          'id': 'keep-run',
          'title': '진행 업무',
          'templateTitle': '유효 템플릿',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T10:00:00.000Z',
          'endedAt': '2026-06-24T11:00:00.000Z', // invalid on incomplete run
          'attachments': [
            {
              'id': 'keep-att',
              'name': 'broken.txt',
              'dataBase64':
                  'AB==', // non-canonical base64 attempting to shadow keep-att
            },
            {
              'id': 'keep-att',
              'name': '  valid.txt  ',
              'dataBase64': '  AA==  ',
              'mimeType': 123, // corrupt non-string mimeType
            },
            {
              'id': 'img-1',
              'name': 'a.png',
              'dataBase64': bigValidPng,
              'mimeType': 'image/png',
            },
            {
              'id': 'img-2',
              'name': 'b.png',
              'dataBase64': bigValidPng,
              'mimeType': 'image/png',
            },
            {
              'id': 'after-budget',
              'name': 'over-budget.png',
              'dataBase64': _oneByOnePngBase64,
              'mimeType': 'image/png',
            },
            {
              'id': 'after-budget',
              'name': 'note.txt',
              'dataBase64': 'AA==',
              'mimeType': 'text/plain',
            },
          ],
        },
        {
          'id': 'done-run',
          'title': '완료 업무',
          'templateTitle': '유효 템플릿',
          'steps': ['확인'],
          'checked': [true],
          'startedAt': '2026-06-24T10:00:00.000Z',
          'endedAt': '2026-06-24T09:00:00.000Z', // before startedAt -> clamped
        },
      ]),
    });

    final store = await HanassikStore.load();
    expect(store.recoveredFromStorage, isTrue);

    expect(store.templates, hasLength(2));
    expect(store.templates[0].id, 'keep-tpl');
    expect(store.templates[1].id, isNot('keep-tpl'));

    expect(store.runs, hasLength(2));
    final activeRun = store.runs[0];
    expect(activeRun.id, 'keep-run');
    expect(activeRun.endedAt, isNull);
    expect(
      activeRun.attachments.map((a) => a.id),
      ['keep-att', 'img-1', 'img-2', 'after-budget'],
    );
    expect(activeRun.attachments[0].name, 'valid.txt');
    expect(activeRun.attachments[0].dataBase64, 'AA==');
    expect(activeRun.attachments[0].mimeType, isNull);

    final doneRun = store.runs[1];
    expect(doneRun.endedAt, DateTime.parse('2026-06-24T10:00:00.000Z'));

    // WorkRun.fromJson safely ignores non-string-keyed maps and deduplicates IDs
    final parsedRun = WorkRun.fromJson({
      'id': 'direct',
      'templateTitle': '직접 파싱',
      'steps': ['확인'],
      'checked': [false],
      'startedAt': '2026-06-24T10:00:00.000Z',
      'endedAt': '2026-06-24T11:00:00.000Z',
      'attachments': [
        {1: 'non-string-key'},
        {'id': 'bad-b64', 'name': 'broken.txt', 'dataBase64': 'AB=='},
        {'id': 'dup', 'name': 'first.txt', 'dataBase64': 'AA=='},
        {'id': 'dup', 'name': 'second.txt', 'dataBase64': 'AA=='},
      ],
    });
    expect(parsedRun.endedAt, isNull);
    expect(parsedRun.attachments, hasLength(1));
    expect(parsedRun.attachments.single.name, 'first.txt');

    final clampedDoneRun = WorkRun.fromJson({
      'id': 'clamped',
      'templateTitle': '종료 보정',
      'steps': ['확인'],
      'checked': [true],
      'startedAt': '2026-06-24T10:00:00.000Z',
      'endedAt': '2026-06-24T09:00:00.000Z',
    });
    expect(clampedDoneRun.endedAt, DateTime.parse('2026-06-24T10:00:00.000Z'));

    // Standalone endedAt < startedAt in storage clamps to startedAt and flags recovery.
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'clamped-only',
          'title': '종료 시각 보정',
          'templateTitle': '종료 시각 보정',
          'note': '',
          'steps': ['확인'],
          'checked': [true],
          'startedAt': '2026-06-24T10:00:00.000Z',
          'endedAt': '2026-06-24T09:00:00.000Z',
        },
      ]),
    });
    final clampedStore = await HanassikStore.load();
    expect(clampedStore.recoveredFromStorage, isTrue);
    expect(
      clampedStore.runs.single.endedAt,
      DateTime.parse('2026-06-24T10:00:00.000Z'),
    );
    final reloadedClamped = await HanassikStore.load();
    expect(reloadedClamped.recoveredFromStorage, isFalse);
  });

  test(
      'enforces serialized payload budget before setString and recovers oversized web storage',
      () async {
    expect(HanassikStore.utf8ByteLength('abc'), utf8.encode('abc').length);
    expect(
      HanassikStore.utf8ByteLength('하나씩😀'),
      utf8.encode('하나씩😀').length,
    );

    final basePrefs = await SharedPreferences.getInstance();
    final spyPrefs = _SpySharedPreferences(basePrefs);
    final webStore = HanassikStore(
      spyPrefs,
      maxTotalStorageBytes: HanassikStore.maxWebTotalStorageBytes,
    );

    await webStore.startRun(
      WorkTemplate(id: 'web-run', title: '웹 저장소 테스트', steps: ['확인']),
    );
    final runId = webStore.runs.single.id;
    final twoMiBBase64 = base64Encode(Uint8List(2 * 1024 * 1024));

    final firstSaved = await webStore.addAttachments(runId, [
      WorkAttachment(
        id: 'att-1',
        name: 'first.bin',
        dataBase64: twoMiBBase64,
      ),
    ]);
    expect(firstSaved, isTrue);

    final callsBeforeRejected = spyPrefs.setStringCalls;
    final secondSaved = await webStore.addAttachments(runId, [
      WorkAttachment(
        id: 'att-2',
        name: 'second.bin',
        dataBase64: twoMiBBase64,
      ),
    ]);
    expect(secondSaved, isFalse);
    expect(spyPrefs.setStringCalls, callsBeforeRejected);
    expect(webStore.runs.single.attachments, hasLength(1));

    // Combined templates + runs budget rejects growth before setString,
    // rolls back memory, and still permits shrinking/deleting items.
    SharedPreferences.setMockInitialValues({});
    final tightBasePrefs = await SharedPreferences.getInstance();
    final tightSpyPrefs = _SpySharedPreferences(tightBasePrefs);
    final tightStore = HanassikStore(
      tightSpyPrefs,
      maxTotalStorageBytes: 512,
    );
    await tightStore.addTemplate('짧은 템플릿', ['단계 1']);
    final persistedBefore = tightBasePrefs.getString(_templatesKey);
    final writesBefore = tightSpyPrefs.setStringCalls;

    await expectLater(
      tightStore.addTemplate(
        _repeat('가', 60),
        [_repeat('나', 120), _repeat('다', 120)],
      ),
      throwsStateError,
    );
    expect(tightSpyPrefs.setStringCalls, writesBefore);
    expect(tightStore.templates, hasLength(1));
    expect(tightBasePrefs.getString(_templatesKey), persistedBefore);

    // Load under web 4 MiB budget trims excess legacy attachments cleanly.
    SharedPreferences.setMockInitialValues({
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        for (var i = 0; i < 3; i++)
          {
            'id': 'legacy-$i',
            'templateTitle': '웹 복구 $i',
            'steps': ['확인'],
            'checked': [false],
            'startedAt': '2026-06-24T00:00:00.000Z',
            'attachments': [
              {
                'id': 'legacy-att-$i',
                'name': 'blob-$i.bin',
                'dataBase64': twoMiBBase64,
              },
            ],
          },
      ]),
    });

    final recoveredWebStore = await HanassikStore.load(
      maxTotalStorageBytes: HanassikStore.maxWebTotalStorageBytes,
    );
    final reloadedPrefs = await SharedPreferences.getInstance();
    final savedRunsJson = reloadedPrefs.getString(_runsKey)!;

    expect(recoveredWebStore.recoveredFromStorage, isTrue);
    expect(recoveredWebStore.runs, hasLength(3));
    expect(
      HanassikStore.utf8ByteLength(savedRunsJson),
      lessThanOrEqualTo(HanassikStore.maxWebTotalStorageBytes),
    );
    expect(recoveredWebStore.runs[0].attachments, hasLength(1));
    expect(recoveredWebStore.runs[1].attachments, isEmpty);
    expect(recoveredWebStore.runs[2].attachments, isEmpty);

    // Deleting/shrinking still works even if storage already exceeds budget.
    final alreadyOverBasePrefs = await SharedPreferences.getInstance();
    await alreadyOverBasePrefs.setString(
      _runsKey,
      jsonEncode([
        WorkRun(
          id: 'over-1',
          title: '초과 1',
          templateTitle: '초과 1',
          steps: const ['확인'],
          checked: const [false],
          startedAt: DateTime(2026, 6, 24),
          attachments: [
            WorkAttachment(
              id: 'a1',
              name: 'a1.txt',
              dataBase64: base64Encode(Uint8List(300)),
            ),
            WorkAttachment(
              id: 'a2',
              name: 'a2.txt',
              dataBase64: base64Encode(Uint8List(300)),
            ),
          ],
        ).toJson(),
      ]),
    );
    final shrinkingStore = HanassikStore(
      alreadyOverBasePrefs,
      maxTotalStorageBytes: 700,
    );
    shrinkingStore.runs.add(
      WorkRun(
        id: 'over-1',
        title: '초과 1',
        templateTitle: '초과 1',
        steps: const ['확인'],
        checked: const [false],
        startedAt: DateTime(2026, 6, 24),
        attachments: [
          WorkAttachment(
            id: 'a1',
            name: 'a1.txt',
            dataBase64: base64Encode(Uint8List(300)),
          ),
          WorkAttachment(
            id: 'a2',
            name: 'a2.txt',
            dataBase64: base64Encode(Uint8List(300)),
          ),
        ],
      ),
    );
    expect(await shrinkingStore.removeAttachment('over-1', 'a2'), isTrue);
    expect(shrinkingStore.runs.single.attachments, hasLength(1));
  });

  test(
      'preserves atomic rollback on storage failure and serializes concurrent mutations',
      () async {
    final basePrefs = await SharedPreferences.getInstance();
    final spyPrefs = _SpySharedPreferences(basePrefs);
    final store = HanassikStore(spyPrefs);

    await store.addTemplate('원본 템플릿', ['단계 1', '단계 2', '단계 3']);
    final template = store.templates.single;
    await store.startRun(template);
    final runId = store.runs.single.id;

    // 1. Storage write exception rolls back memory atomically and leaves queue usable.
    spyPrefs.throwOnSetString = StateError('QuotaExceededError');
    await expectLater(
      store.updateRunDetails(runId, title: '실패할 수정', note: '메모'),
      throwsStateError,
    );
    expect(store.runs.single.title, '원본 템플릿');
    expect(store.runs.single.note, isEmpty);

    // 2. setString returning false also rolls back atomically.
    spyPrefs
      ..throwOnSetString = null
      ..failSetString = true;
    await expectLater(
      store.updateTemplate(template.id, '실패할 템플릿', ['단계']),
      throwsStateError,
    );
    expect(store.templates.single.title, '원본 템플릿');

    // 3. setBool failure after setString succeeds does not desync memory from disk.
    spyPrefs
      ..failSetString = false
      ..throwOnSetBool = StateError('flag failed');
    final updated = await store.updateTemplate(template.id, '성공 템플릿', ['단계 1']);
    expect(updated, isTrue);
    expect(store.templates.single.title, '성공 템플릿');

    // 4. Concurrent mutations under delayed persistence preserve all updates.
    spyPrefs
      ..throwOnSetBool = null
      ..setStringDelay = const Duration(milliseconds: 10);
    await Future.wait([
      store.toggleStep(runId, 0, true),
      store.toggleStep(runId, 1, true),
      store.toggleStep(runId, 2, true),
    ]);
    expect(store.runs.single.checked, [true, true, true]);
    expect(store.runs.single.isDone, isTrue);
    final persistedRuns = jsonDecode(basePrefs.getString(_runsKey)!) as List;
    expect(
      (persistedRuns.single as Map<String, dynamic>)['checked'],
      [true, true, true],
    );
  });

  test(
      'bounds oversized raw text/filename/MIME sanitization and freezes model lists',
      () async {
    final hugeNullPrefix = '${'\x00' * 20000}정상제목';
    expect(
      HanassikStore.sanitizeSingleLineText(
        hugeNullPrefix,
        maxLength: HanassikStore.maxTitleLength,
      ),
      isEmpty,
    );
    expect(
      HanassikStore.sanitizeSingleLineText(
        '제목\u0085\u2028\u2029\u202E끝',
        maxLength: HanassikStore.maxTitleLength,
      ),
      '제목끝',
    );
    // Preserves surrogate pairs without splitting at maxLength boundary
    final emojiBoundary = '${'a' * 79}😀';
    expect(
      HanassikStore.sanitizeSingleLineText(
        emojiBoundary,
        maxLength: HanassikStore.maxTitleLength,
      ),
      'a' * 79,
    );
    expect(
      HanassikStore.sanitizeAttachmentName('${'/' * 50000}report\u2028.pdf'),
      'report.pdf',
    );

    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);
    expect(await store.addTemplate('\u202E\x00', ['단계']), isFalse);
    expect(store.templates, isEmpty);

    // Oversized raw MIME type in storage is stripped cleanly without DoS
    SharedPreferences.setMockInitialValues({
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'mime-bound',
          'templateTitle': '테스트',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            {
              'id': 'long-mime',
              'name': 'note.txt',
              'dataBase64': 'AA==',
              'mimeType': 'text/${'x' * 1000}',
            },
          ],
        },
      ]),
    });
    final loaded = await HanassikStore.load();
    expect(loaded.recoveredFromStorage, isTrue);
    expect(loaded.runs.single.attachments.single.mimeType, isNull);

    // Model step/checked lists are unmodifiable snapshots
    final mutableSteps = ['하나'];
    final mutableChecked = [false];
    final tpl = WorkTemplate(id: 't1', title: '템플릿', steps: mutableSteps);
    final run = WorkRun(
      id: 'r1',
      title: '실행',
      templateTitle: '템플릿',
      steps: mutableSteps,
      checked: mutableChecked,
      startedAt: DateTime(2026, 6, 24),
    );
    mutableSteps.add('둘');
    mutableChecked.add(true);
    expect(tpl.steps, ['하나']);
    expect(run.steps, ['하나']);
    expect(run.checked, [false]);
    expect(() => tpl.steps.add('x'), throwsUnsupportedError);
    expect(() => run.steps.add('x'), throwsUnsupportedError);
    expect(() => run.checked.add(true), throwsUnsupportedError);
  });

  test(
      'recovers from wrong-typed SharedPreferences entries without throwing TypeError',
      () async {
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': 'not-a-bool',
      _templatesKey: 12345,
      _runsKey: true,
    });

    final store = await HanassikStore.load();
    final preferences = await SharedPreferences.getInstance();

    expect(store.recoveredFromStorage, isTrue);
    expect(store.templates, isEmpty);
    expect(store.runs, isEmpty);
    expect(preferences.getString(_templatesKey), '[]');
    expect(preferences.getString(_runsKey), '[]');
    expect(preferences.getBool('hanassik.hasSeededDefaults'), isTrue);

    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);

    expect(await store.addTemplate('복구 후 템플릿', ['확인']), isTrue);
    expect(store.templates, hasLength(1));
  });

  test(
      'recovers multi-key budget conflicts and default seeding when runs fill storage',
      () async {
    final twoMiBBase64 = base64Encode(Uint8List(2 * 1024 * 1024));
    final oversizedRuns = jsonEncode([
      for (var i = 0; i < 3; i++)
        {
          'id': 'run-$i',
          'templateTitle': '초과 업무 $i',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            {
              'id': 'att-$i',
              'name': 'blob-$i.bin',
              'dataBase64': twoMiBBase64,
            },
          ],
        },
    ]);

    // 1. Empty malformed templates (0 bytes -> 2 bytes "[]") + oversized runs
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: '',
      _runsKey: oversizedRuns,
    });
    final emptyTplStore = await HanassikStore.load(
      maxTotalStorageBytes: HanassikStore.maxWebTotalStorageBytes,
    );
    expect(emptyTplStore.recoveredFromStorage, isTrue);
    expect(emptyTplStore.templates, isEmpty);
    expect(emptyTplStore.runs, hasLength(3));

    // 2. Template growing on ID regeneration + oversized runs under web budget
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: jsonEncode([
        {
          'id': '',
          'title': '아이디 생성',
          'steps': ['단계']
        },
      ]),
      _runsKey: oversizedRuns,
    });
    final grownTplStore = await HanassikStore.load(
      maxTotalStorageBytes: HanassikStore.maxWebTotalStorageBytes,
    );
    expect(grownTplStore.recoveredFromStorage, isTrue);
    expect(grownTplStore.templates, hasLength(1));
    expect(grownTplStore.templates.single.id, isNotEmpty);

    // 3. Default helpdesk preset seeding when runs already exceed total budget
    SharedPreferences.setMockInitialValues({
      _runsKey: oversizedRuns,
    });
    final seededStore = await HanassikStore.load(
      maxTotalStorageBytes: HanassikStore.maxWebTotalStorageBytes,
    );
    expect(seededStore.recoveredFromStorage, isTrue);
    expect(seededStore.templates, hasLength(helpdeskTemplates.length));
    expect(
      seededStore.templates.map((template) => template.id),
      helpdeskTemplates.map((template) => template.id),
    );
    final prefsAfterSeed = await SharedPreferences.getInstance();
    final combinedBytes =
        HanassikStore.utf8ByteLength(prefsAfterSeed.getString(_templatesKey)!) +
            HanassikStore.utf8ByteLength(prefsAfterSeed.getString(_runsKey)!);
    expect(
      combinedBytes,
      lessThanOrEqualTo(HanassikStore.maxWebTotalStorageBytes),
    );

    // 4. Tight maxTotalStorageBytes seeds the largest fitting prefix of helpdesk presets
    final twoPresetsBytes = HanassikStore.utf8ByteLength(
      jsonEncode(helpdeskTemplates.take(2).map((t) => t.toJson()).toList()),
    );
    final threePresetsBytes = HanassikStore.utf8ByteLength(
      jsonEncode(helpdeskTemplates.take(3).map((t) => t.toJson()).toList()),
    );
    final tightSeedBudget = twoPresetsBytes + 2;
    expect(tightSeedBudget, lessThan(threePresetsBytes + 2));
    SharedPreferences.setMockInitialValues({});
    final prefixStore = await HanassikStore.load(
      maxTotalStorageBytes: tightSeedBudget,
    );
    expect(prefixStore.recoveredFromStorage, isFalse);
    expect(prefixStore.templates, hasLength(2));
    expect(
      prefixStore.templates.map((template) => template.id),
      helpdeskTemplates.take(2).map((template) => template.id),
    );

    // 5. Three-key recovery writes shrinking operations/runs before growing templates
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _operationsKey: jsonEncode({
        'staff': [
          {
            'id': 'staff-1',
            'code': 'EMP-001',
            'name': '홍길동',
            'team': 'IT지원팀',
            'location': 'office',
            'status': 'active',
            'note': '',
          },
        ],
        'assets': <Object>[],
        'events': <Object>[],
        'junk': 'A' * 3000,
      }),
      _templatesKey: jsonEncode([
        {
          'id': '',
          'title': '아이디 생성',
          'steps': ['단계'],
        },
      ]),
      _runsKey: jsonEncode([
        {
          'id': 'run-3key',
          'title': '3키 복구 업무',
          'templateTitle': '3키 복구 업무',
          'note': '',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'junk': 'B' * 2000,
        },
      ]),
    });
    final threeKeyStore = await HanassikStore.load(maxTotalStorageBytes: 4096);
    final threeKeyPrefs = await SharedPreferences.getInstance();
    expect(threeKeyStore.recoveredFromStorage, isTrue);
    expect(threeKeyStore.staff, hasLength(1));
    expect(threeKeyStore.staff.single.id, 'staff-1');
    expect(threeKeyStore.templates, hasLength(1));
    expect(threeKeyStore.templates.single.id, isNotEmpty);
    expect(threeKeyStore.runs, hasLength(1));
    expect(threeKeyStore.runs.single.id, 'run-3key');
    expect(threeKeyPrefs.getString(_operationsKey), isNot(contains('junk')));
    expect(threeKeyPrefs.getString(_runsKey), isNot(contains('junk')));
    final threeKeyTotal =
        HanassikStore.utf8ByteLength(threeKeyPrefs.getString(_operationsKey)!) +
            HanassikStore.utf8ByteLength(
              threeKeyPrefs.getString(_templatesKey)!,
            ) +
            HanassikStore.utf8ByteLength(threeKeyPrefs.getString(_runsKey)!);
    expect(threeKeyTotal, lessThanOrEqualTo(4096));

    final reloadedThreeKey =
        await HanassikStore.load(maxTotalStorageBytes: 4096);
    expect(reloadedThreeKey.recoveredFromStorage, isFalse);
  });

  test(
      'compacts bloated raw JSON with whitespace or unknown fields so writes are not blocked',
      () async {
    // 1. Unknown field smuggling oversized payload in runs
    final bloatedRuns = jsonEncode([
      {
        'id': 'r1',
        'title': '정상 업무',
        'templateTitle': '정상 업무',
        'note': '',
        'steps': ['확인'],
        'checked': [false],
        'attachments': [
          {
            'id': 'a1',
            'name': 'note.txt',
            'dataBase64': 'AA==',
            'mimeType': 'text/plain',
            'smuggled': 'x' * 1000,
          },
        ],
        'startedAt': '2026-06-24T00:00:00.000Z',
        'endedAt': null,
        'junk': 'A' * (HanassikStore.maxWebTotalStorageBytes + 10000),
      },
    ]);
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: '[]',
      _runsKey: bloatedRuns,
    });

    final store = await HanassikStore.load(
      maxTotalStorageBytes: HanassikStore.maxWebTotalStorageBytes,
    );
    final prefs = await SharedPreferences.getInstance();

    expect(store.recoveredFromStorage, isTrue);
    expect(store.runs, hasLength(1));
    expect(prefs.getString(_runsKey), isNot(contains('junk')));
    expect(prefs.getString(_runsKey), isNot(contains('smuggled')));
    expect(await store.addTemplate('새 템플릿', ['단계']), isTrue);

    // 2. Oversized whitespace-padded empty runs array
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: '[]',
      _runsKey: '[${' ' * (HanassikStore.maxWebTotalStorageBytes + 1000)}]',
    });

    final paddedStore = await HanassikStore.load(
      maxTotalStorageBytes: HanassikStore.maxWebTotalStorageBytes,
    );
    final paddedPrefs = await SharedPreferences.getInstance();

    expect(paddedStore.recoveredFromStorage, isTrue);
    expect(paddedPrefs.getString(_runsKey), '[]');
    expect(await paddedStore.addTemplate('공백 복구 후 템플릿', ['단계']), isTrue);
  });

  test('load preserves normal runs without notes without false recovery notice',
      () async {
    final store = await HanassikStore.load();
    await store.startRun(store.templates.first);
    await store.startRun(
      store.templates.first,
      title: '메모 있는 업무',
      note: '정상 메모',
    );
    await store.toggleStep(store.runs.first.id, 0, true);

    final reloaded = await HanassikStore.load();

    expect(reloaded.recoveredFromStorage, isFalse);
    expect(reloaded.runs, hasLength(2));
    expect(reloaded.runs[1].note, '');
    expect(reloaded.runs[0].note, '정상 메모');
  });

  test('load clears stale endedAt on incomplete runs', () async {
    SharedPreferences.setMockInitialValues({
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'run-1',
          'title': '미완료 업무',
          'templateTitle': '미완료 업무',
          'note': '',
          'steps': ['1단계', '2단계'],
          'checked': [true],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'endedAt': '2026-06-24T01:00:00.000Z',
        },
      ]),
    });

    final store = await HanassikStore.load();

    expect(store.recoveredFromStorage, isTrue);
    expect(store.runs.single.isDone, isFalse);
    expect(store.runs.single.endedAt, isNull);
  });

  test('concurrent store mutations are serialized without losing updates',
      () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);
    await store.startRun(
      WorkTemplate(id: 't1', title: '동시성 업무', steps: ['1', '2', '3']),
    );
    final runId = store.runs.single.id;
    await store.addAttachments(runId, [
      WorkAttachment(id: 'a1', name: '1.txt', dataBase64: base64Encode([1])),
      WorkAttachment(id: 'a2', name: '2.txt', dataBase64: base64Encode([2])),
    ]);

    await Future.wait([
      store.toggleStep(runId, 0, true),
      store.toggleStep(runId, 1, true),
      store.removeAttachment(runId, 'a1'),
      store.removeAttachment(runId, 'a2'),
      store.addTemplate('템플릿 A', ['단계 A']),
      store.addTemplate('템플릿 B', ['단계 B']),
    ]);

    expect(store.runs.single.checked, [true, true, false]);
    expect(store.runs.single.attachments, isEmpty);
    expect(
      store.templates.map((template) => template.title),
      containsAll(['템플릿 A', '템플릿 B']),
    );
  });

  test('failed mutation does not poison subsequent queued mutations', () async {
    final inner = await SharedPreferences.getInstance();
    final spy = _SpySharedPreferences(inner);
    final store = HanassikStore(spy);
    await store.startRun(
      WorkTemplate(id: 't1', title: '오류 복구', steps: ['1', '2']),
    );
    final runId = store.runs.single.id;

    spy.failSetString = true;
    final first = store.toggleStep(runId, 0, true);
    await expectLater(first, throwsStateError);
    spy.failSetString = false;
    await store.toggleStep(runId, 1, true);

    expect(store.runs.single.checked, [false, true]);
  });

  test('addAttachments clears whitespace-only mimeType to null', () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);
    await store.startRun(
      WorkTemplate(id: 't1', title: '첨부', steps: ['확인']),
    );

    final saved = await store.addAttachments(store.runs.single.id, [
      WorkAttachment(
        id: 'att1',
        name: 'file.bin',
        dataBase64: base64Encode([1, 2, 3]),
        mimeType: '   ',
      ),
    ]);

    expect(saved, isTrue);
    expect(store.runs.single.attachments.single.mimeType, isNull);
    expect(
      WorkAttachment(
        id: 'a',
        name: 'a.png',
        dataBase64: _oneByOnePngBase64,
        mimeType: 'image/png',
      ).copyWith(clearMimeType: true).mimeType,
      isNull,
    );
  });

  test('truncating text preserves valid UTF-16 pairs and trims trailing space',
      () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);
    final titleWithBoundaryEmoji =
        '${'a' * (HanassikStore.maxTitleLength - 1)}😀';
    final stepWithBoundarySpace =
        '${'a' * (HanassikStore.maxStepLength - 1)} x';

    final saved = await store.addTemplate(
      titleWithBoundaryEmoji,
      [stepWithBoundarySpace],
    );

    expect(saved, isTrue);
    final storedTitle = store.templates.single.title;
    final lastUnit = storedTitle.codeUnitAt(storedTitle.length - 1);
    expect(lastUnit >= 0xD800 && lastUnit <= 0xDBFF, isFalse);
    expect(storedTitle.length, lessThanOrEqualTo(HanassikStore.maxTitleLength));

    final storedStep = store.templates.single.steps.single;
    expect(storedStep, storedStep.trim());
    expect(storedStep.length, lessThanOrEqualTo(HanassikStore.maxStepLength));

    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);
  });

  test(
      'addAttachments rejects truncated dot names and preserves UTF-16 safety across reloads',
      () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);
    await store.startRun(
      WorkTemplate(id: 't1', title: '첨부', steps: ['확인']),
    );

    final rejected = await store.addAttachments(store.runs.single.id, [
      WorkAttachment(
        id: 'dot-space',
        name: '..${' ' * (HanassikStore.maxAttachmentNameLength - 2)}x.txt',
        dataBase64: base64Encode([1, 2, 3]),
      ),
    ]);
    expect(rejected, isFalse);

    final saved = await store.addAttachments(store.runs.single.id, [
      WorkAttachment(
        id: 'emoji-name',
        name: '${'a' * (HanassikStore.maxAttachmentNameLength - 1)}😀.png',
        dataBase64: base64Encode([4, 5, 6]),
      ),
    ]);
    expect(saved, isTrue);

    final storedName = store.runs.single.attachments.single.name;
    final lastUnit = storedName.codeUnitAt(storedName.length - 1);
    expect(lastUnit >= 0xD800 && lastUnit <= 0xDBFF, isFalse);

    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);
    expect(reloaded.runs.single.attachments.single.name, storedName);
  });

  test('load does not let invalid runs or attachments pollute valid IDs',
      () async {
    SharedPreferences.setMockInitialValues({
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'run-1',
          'templateTitle': '',
          'steps': [],
        },
        {
          'id': 'run-1',
          'title': '정상 업무',
          'templateTitle': '정상 업무',
          'note': '',
          'steps': ['단계'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            {
              'id': 'att-1',
              'name': 'broken.bin',
              'dataBase64': 'not-valid-base64!!!',
            },
            {
              'id': 'att-1',
              'name': 'valid.txt',
              'dataBase64': base64Encode([1, 2, 3]),
            },
          ],
        },
      ]),
    });

    final store = await HanassikStore.load();

    expect(store.recoveredFromStorage, isTrue);
    expect(store.runs.single.id, 'run-1');
    expect(store.runs.single.attachments.single.id, 'att-1');
  });

  test('load flags wrong-typed attachment mimeType as recovered and cleans it',
      () async {
    SharedPreferences.setMockInitialValues({
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'run-1',
          'title': '업무',
          'templateTitle': '업무',
          'note': '',
          'steps': ['단계'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            {
              'id': 'att-1',
              'name': 'valid.txt',
              'dataBase64': base64Encode([1, 2, 3]),
              'mimeType': 12345,
            },
          ],
        },
      ]),
    });

    final store = await HanassikStore.load();

    expect(store.recoveredFromStorage, isTrue);
    expect(store.runs.single.attachments.single.mimeType, isNull);

    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);
  });

  test(
      'compacts many runs and attachments linearly to fit tight storage budget',
      () async {
    final payload = base64Encode(List<int>.filled(1024, 65));
    final rawRuns = [
      for (var r = 0; r < 20; r++)
        {
          'id': 'run-$r',
          'title': '업무 $r',
          'templateTitle': '템플릿 $r',
          'note': '',
          'steps': ['단계 1'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            for (var a = 0; a < 5; a++)
              {
                'id': 'att-$r-$a',
                'name': 'file-$r-$a.txt',
                'dataBase64': payload,
                'mimeType': 'text/plain',
              },
          ],
        },
    ];
    const tightBudget = 12 * 1024;
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: '[]',
      _runsKey: jsonEncode(rawRuns),
    });

    final store = await HanassikStore.load(maxTotalStorageBytes: tightBudget);
    final prefs = await SharedPreferences.getInstance();
    final storedRuns = prefs.getString(_runsKey)!;

    expect(store.recoveredFromStorage, isTrue);
    expect(HanassikStore.utf8ByteLength(storedRuns) + 2,
        lessThanOrEqualTo(tightBudget));
    expect(store.runs, isNotEmpty);
    expect(store.runs.first.id, 'run-0');
    expect(store.runs.first.attachments, isNotEmpty);
    expect(store.runs.last.attachments, isEmpty);

    final reloaded =
        await HanassikStore.load(maxTotalStorageBytes: tightBudget);
    expect(reloaded.recoveredFromStorage, isFalse);
    expect(reloaded.runs.length, store.runs.length);
  });

  test(
      'WorkAttachment null and omitted mimeType round-trip and reload without false recovery',
      () async {
    final encoded = base64Encode([1, 2, 3]);
    final created = WorkAttachment(
      id: 'att-null',
      name: 'note.bin',
      dataBase64: encoded,
    );
    final serialized = created.toJson();
    expect(serialized.containsKey('mimeType'), isTrue);
    expect(serialized['mimeType'], isNull);

    expect(WorkAttachment.fromJson(serialized).mimeType, isNull);
    final legacyJson = Map<String, dynamic>.from(serialized)
      ..remove('mimeType');
    expect(WorkAttachment.fromJson(legacyJson).mimeType, isNull);

    final store = await HanassikStore.load();
    await store.startRun(
      WorkTemplate(id: 't-null', title: '널 MIME 테스트', steps: ['확인']),
    );
    final added = await store.addAttachments(store.runs.single.id, [created]);
    expect(added, isTrue);

    final prefs = await SharedPreferences.getInstance();
    final savedRuns = jsonDecode(prefs.getString(_runsKey)!) as List;
    final savedAttachments = savedRuns.single['attachments'] as List;
    expect(savedAttachments.single.containsKey('mimeType'), isTrue);
    expect(savedAttachments.single['mimeType'], isNull);

    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);
    expect(reloaded.runs.single.attachments.single.mimeType, isNull);

    SharedPreferences.setMockInitialValues({
      _templatesKey: '[]',
      'hanassik.hasSeededDefaults': true,
      _runsKey: jsonEncode([
        {
          'id': 'legacy-run',
          'title': '레거시 업무',
          'templateTitle': '레거시 업무',
          'note': '',
          'steps': ['단계'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            {
              'id': 'legacy-att',
              'name': 'legacy.bin',
              'dataBase64': encoded,
            },
          ],
        },
      ]),
    });

    final legacyStore = await HanassikStore.load();
    expect(legacyStore.recoveredFromStorage, isFalse);
    expect(legacyStore.runs.single.attachments.single.id, 'legacy-att');
    expect(legacyStore.runs.single.attachments.single.mimeType, isNull);
  });

  test('addAttachments returns false when target run is missing', () async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(preferences);
    await store.startRun(
      WorkTemplate(id: 't1', title: '존재 업무', steps: ['확인']),
    );

    final saved = await store.addAttachments('missing-run-id', [
      WorkAttachment(
        id: 'att1',
        name: 'file.txt',
        dataBase64: base64Encode([1, 2, 3]),
      ),
    ]);

    expect(saved, isFalse);
    expect(store.runs.single.attachments, isEmpty);
  });

  test(
      'load preserves genuine legacy HEIC attachments as files while rejecting spoofed HEIC',
      () async {
    final standardHeic = _minimalIsoBmffHeic(
      majorBrand: 'heic',
      compatibleBrands: const ['mif1'],
    );
    final compatMif1Heic = _minimalIsoBmffHeic(
      majorBrand: 'iso6',
      compatibleBrands: const ['mif1'],
      useUnboundedBoxSize: true,
    );
    final extendedSizeHeic = _minimalIsoBmffHeic(
      majorBrand: 'heix',
      compatibleBrands: const ['heic'],
      useExtendedBoxSize: true,
    );
    final truncatedHeic = Uint8List.fromList([
      0, 0, 0, 24, // declares 24 bytes, only 16 provided
      ...ascii.encode('ftypheic'),
      0, 0, 0, 0,
    ]);
    final invalidSmallBoxHeic = Uint8List.fromList([
      0, 0, 0, 8, // invalid boxSize in 2..15
      ...ascii.encode('ftypheic'),
      0, 0, 0, 0,
    ]);
    final invalidExtendedSizeHeic = Uint8List.fromList([
      0, 0, 0, 1,
      ...ascii.encode('ftyp'),
      0, 0, 0, 0, 0, 0, 0, 16, // < 24
      ...ascii.encode('heic'),
    ]);

    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'heic-run',
          'title': '레거시 HEIC',
          'templateTitle': '레거시 HEIC',
          'note': '',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            {
              'id': 'legacy-heic',
              'name': 'photo.heic',
              'dataBase64': base64Encode(standardHeic),
              'mimeType': 'image/heic',
            },
            {
              'id': 'legacy-mif1',
              'name': 'compat.heic',
              'dataBase64': base64Encode(compatMif1Heic),
              'mimeType': 'image/heic',
            },
            {
              'id': 'legacy-ext64',
              'name': 'ext64.heic',
              'dataBase64': base64Encode(extendedSizeHeic),
              'mimeType': 'image/heic',
            },
            {
              'id': 'spoofed-heic',
              'name': 'fake.heic',
              'dataBase64': base64Encode(utf8.encode('not-heic-payload')),
              'mimeType': 'image/heic',
            },
            {
              'id': 'truncated-heic',
              'name': 'trunc.heic',
              'dataBase64': base64Encode(truncatedHeic),
              'mimeType': 'image/heic',
            },
            {
              'id': 'bad-box-heic',
              'name': 'badbox.heic',
              'dataBase64': base64Encode(invalidSmallBoxHeic),
              'mimeType': 'image/heic',
            },
            {
              'id': 'bad-ext-heic',
              'name': 'badext.heic',
              'dataBase64': base64Encode(invalidExtendedSizeHeic),
              'mimeType': 'image/heic',
            },
            {
              'id': 'wrong-mime-heic',
              'name': 'wrong.png',
              'dataBase64': base64Encode(standardHeic),
              'mimeType': 'image/png',
            },
          ],
        },
      ]),
    });

    final store = await HanassikStore.load();

    expect(store.recoveredFromStorage, isTrue);
    expect(
      store.runs.single.attachments.map((a) => a.id),
      ['legacy-heic', 'legacy-mif1', 'legacy-ext64'],
    );
    for (final attachment in store.runs.single.attachments) {
      expect(attachment.mimeType, isNull);
    }

    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);
    expect(
      reloaded.runs.single.attachments.map((a) => a.id),
      ['legacy-heic', 'legacy-mif1', 'legacy-ext64'],
    );
  });

  test(
      'load rejects legacy HEIC boxes with truncated minor_version or non-zero sizeHigh',
      () async {
    final truncated12ByteStandard = Uint8List.fromList([
      0,
      0,
      0,
      12,
      ...ascii.encode('ftypheic'),
    ]);
    final paddedBoxSize12 = Uint8List.fromList([
      0,
      0,
      0,
      12,
      ...ascii.encode('ftypheic'),
      0,
      0,
      0,
      0,
    ]);
    final truncated20ByteExtended = Uint8List.fromList([
      0,
      0,
      0,
      1,
      ...ascii.encode('ftyp'),
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      20,
      ...ascii.encode('heic'),
    ]);
    final paddedExtendedSize20 = Uint8List.fromList([
      0,
      0,
      0,
      1,
      ...ascii.encode('ftyp'),
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      20,
      ...ascii.encode('heic'),
      0,
      0,
      0,
      0,
    ]);
    final nonZeroSizeHigh = Uint8List.fromList([
      0,
      0,
      0,
      1,
      ...ascii.encode('ftyp'),
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      24,
      ...ascii.encode('heic'),
      0,
      0,
      0,
      0,
    ]);

    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'heic-truncated-minor-run',
          'title': '레거시 HEIC 검증',
          'templateTitle': '레거시 HEIC 검증',
          'note': '',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            {
              'id': 'trunc-12',
              'name': 'trunc12.heic',
              'dataBase64': base64Encode(truncated12ByteStandard),
              'mimeType': 'image/heic',
            },
            {
              'id': 'box-size-12',
              'name': 'boxsize12.heic',
              'dataBase64': base64Encode(paddedBoxSize12),
              'mimeType': 'image/heic',
            },
            {
              'id': 'trunc-ext-20',
              'name': 'truncext20.heic',
              'dataBase64': base64Encode(truncated20ByteExtended),
              'mimeType': 'image/heic',
            },
            {
              'id': 'ext-size-20',
              'name': 'extsize20.heic',
              'dataBase64': base64Encode(paddedExtendedSize20),
              'mimeType': 'image/heic',
            },
            {
              'id': 'nonzero-size-high',
              'name': 'sizehigh.heic',
              'dataBase64': base64Encode(nonZeroSizeHigh),
              'mimeType': 'image/heic',
            },
          ],
        },
      ]),
    });

    final store = await HanassikStore.load();

    expect(store.recoveredFromStorage, isTrue);
    expect(store.runs.single.attachments, isEmpty);
  });

  test('load enforces the 32 compatible-brand scan cap for legacy HEIC',
      () async {
    final heicAt32ndCompat = _minimalIsoBmffHeic(
      majorBrand: 'iso6',
      compatibleBrands: [...List.filled(31, 'iso6'), 'heic'],
    );
    final heicAt33rdCompat = _minimalIsoBmffHeic(
      majorBrand: 'iso6',
      compatibleBrands: [...List.filled(32, 'iso6'), 'heic'],
    );

    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'heic-compat-cap-run',
          'title': '레거시 HEIC 브랜드 제한',
          'templateTitle': '레거시 HEIC 브랜드 제한',
          'note': '',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            {
              'id': 'compat-32',
              'name': 'compat32.heic',
              'dataBase64': base64Encode(heicAt32ndCompat),
              'mimeType': 'image/heic',
            },
            {
              'id': 'compat-33',
              'name': 'compat33.heic',
              'dataBase64': base64Encode(heicAt33rdCompat),
              'mimeType': 'image/heic',
            },
          ],
        },
      ]),
    });

    final store = await HanassikStore.load();

    expect(store.recoveredFromStorage, isTrue);
    expect(store.runs.single.attachments.map((a) => a.id), ['compat-32']);
    expect(store.runs.single.attachments.single.mimeType, isNull);
  });

  test('inspectImageBytes accepts WebP VP8X with odd final top-level chunk',
      () {
    final oddFinalVp8x = _minimalVp8xStillWithOddFinalChunk(16, 12);
    final inspection = HanassikStore.inspectImageBytes(oddFinalVp8x);

    expect(inspection.isValid, isTrue);
    expect(inspection.mimeType, 'image/webp');
    expect(inspection.width, 16);
    expect(inspection.height, 12);

    final truncated = oddFinalVp8x.sublist(0, oddFinalVp8x.length - 1);
    expect(HanassikStore.inspectImageBytes(truncated).isValid, isFalse);
  });

  test(
      'load recovers partial wrong-typed templates key while preserving valid runs',
      () async {
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: 42,
      _runsKey: jsonEncode([
        {
          'id': 'valid-run',
          'title': '유지할 업무',
          'templateTitle': '유지할 업무',
          'note': '중요 메모',
          'steps': ['단계 1'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
        },
      ]),
    });

    final store = await HanassikStore.load();
    final preferences = await SharedPreferences.getInstance();

    expect(store.recoveredFromStorage, isTrue);
    expect(store.templates, isEmpty);
    expect(store.runs, hasLength(1));
    expect(store.runs.single.id, 'valid-run');
    expect(store.runs.single.note, '중요 메모');
    expect(preferences.getString(_templatesKey), '[]');

    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);
    expect(reloaded.runs, hasLength(1));
    expect(reloaded.runs.single.id, 'valid-run');
  });

  test(
      'in-flight concurrently queued rejected write leaves next queued edit usable',
      () async {
    final basePrefs = await SharedPreferences.getInstance();
    final spyPrefs = _SpySharedPreferences(basePrefs);
    final store = HanassikStore(spyPrefs);

    await store.startRun(
      WorkTemplate(id: 't1', title: '초기 업무', steps: ['확인']),
    );
    final runId = store.runs.single.id;

    spyPrefs
      ..setStringDelay = const Duration(milliseconds: 10)
      ..failNextSetStringCalls = 1;

    final firstEdit = store.updateRunDetails(
      runId,
      title: '실패할 제목',
      note: '실패 메모',
    );
    final secondEdit = store.updateRunDetails(
      runId,
      title: '성공할 제목',
      note: '성공 메모',
    );

    await expectLater(firstEdit, throwsStateError);
    expect(await secondEdit, isTrue);
    expect(store.runs.single.title, '성공할 제목');
    expect(store.runs.single.note, '성공 메모');

    final persistedRuns = jsonDecode(basePrefs.getString(_runsKey)!) as List;
    final persisted = persistedRuns.single as Map<String, dynamic>;
    expect(persisted['title'], '성공할 제목');
    expect(persisted['note'], '성공 메모');
  });

  test('deleteRun handles success, missing ID, and write failure rollback',
      () async {
    final basePrefs = await SharedPreferences.getInstance();
    final spyPrefs = _SpySharedPreferences(basePrefs);
    final store = HanassikStore(spyPrefs);

    await store.startRun(
      WorkTemplate(id: 't1', title: '첫 업무', steps: ['확인']),
    );
    await store.startRun(
      WorkTemplate(id: 't2', title: '둘째 업무', steps: ['확인']),
    );
    final firstRunId = store.runs.first.id;
    final secondRunId = store.runs.last.id;

    var notifications = 0;
    store.addListener(() => notifications++);

    // Missing ID is a no-op and does not write or notify.
    final writesBeforeMissing = spyPrefs.setStringCalls;
    expect(await store.deleteRun('missing-id'), isFalse);
    expect(store.runs, hasLength(2));
    expect(spyPrefs.setStringCalls, writesBeforeMissing);
    expect(notifications, 0);

    // Failed write preserves in-memory state and does not notify.
    spyPrefs.failSetString = true;
    await expectLater(store.deleteRun(firstRunId), throwsStateError);
    expect(store.runs, hasLength(2));
    expect(notifications, 0);

    // Successful delete removes run, persists, and notifies.
    spyPrefs.failSetString = false;
    expect(await store.deleteRun(firstRunId), isTrue);
    expect(store.runs.map((r) => r.id), [secondRunId]);
    expect(notifications, 1);
    final persistedRuns = jsonDecode(basePrefs.getString(_runsKey)!) as List;
    expect(persistedRuns, hasLength(1));
    expect((persistedRuns.single as Map<String, dynamic>)['id'], secondRunId);
  });

  test('dismissRecoveryNotice toggles once and ignores no-op calls', () async {
    SharedPreferences.setMockInitialValues({
      _templatesKey: '{broken',
      _runsKey: '[]',
    });
    final store = await HanassikStore.load();
    expect(store.recoveredFromStorage, isTrue);

    var notifications = 0;
    store.addListener(() => notifications++);

    store.dismissRecoveryNotice();
    expect(store.recoveredFromStorage, isFalse);
    expect(notifications, 1);

    store.dismissRecoveryNotice();
    expect(store.recoveredFromStorage, isFalse);
    expect(notifications, 1);
  });

  test('toggleStep ignores missing runId and out-of-bounds indices', () async {
    final basePrefs = await SharedPreferences.getInstance();
    final spyPrefs = _SpySharedPreferences(basePrefs);
    final store = HanassikStore(spyPrefs);

    await store.startRun(
      WorkTemplate(id: 't1', title: '범위 검사', steps: ['단계 1', '단계 2']),
    );
    final runId = store.runs.single.id;

    var notifications = 0;
    store.addListener(() => notifications++);
    final writesBefore = spyPrefs.setStringCalls;

    await store.toggleStep('missing-run', 0, true);
    await store.toggleStep(runId, -1, true);
    await store.toggleStep(runId, 2, true);

    expect(store.runs.single.checked, [false, false]);
    expect(store.runs.single.endedAt, isNull);
    expect(spyPrefs.setStringCalls, writesBefore);
    expect(notifications, 0);
  });

  test(
      'importBackup rejects traversal names, bad mimeType, untrimmed logs, and over-budget attachments',
      () async {
    final target = await HanassikStore.load();
    Map<String, dynamic> buildBackup(List<Map<String, dynamic>> runs) => {
          'format': 'hanassik',
          'version': 2,
          'templates': <Object>[],
          'runs': runs,
          'operations': {
            'staff': <Object>[],
            'assets': <Object>[],
            'events': <Object>[],
          },
        };

    final traversalBackup = buildBackup([
      {
        'id': 'r-trav',
        'title': '업무',
        'templateTitle': '업무',
        'note': '',
        'steps': ['확인'],
        'checked': [false],
        'startedAt': '2026-06-24T00:00:00.000Z',
        'attachments': [
          {
            'id': 'a1',
            'name': '../../evil.txt',
            'dataBase64': base64Encode([1, 2, 3]),
            'mimeType': 'text/plain',
          },
        ],
      },
    ]);
    await expectLater(
      target.importBackup(utf8.encode(jsonEncode(traversalBackup))),
      throwsFormatException,
    );

    final badMimeBackup = buildBackup([
      {
        'id': 'r-mime',
        'title': '업무',
        'templateTitle': '업무',
        'note': '',
        'steps': ['확인'],
        'checked': [false],
        'startedAt': '2026-06-24T00:00:00.000Z',
        'attachments': [
          {
            'id': 'a1',
            'name': 'safe.txt',
            'dataBase64': base64Encode([1, 2, 3]),
            'mimeType': 123,
          },
        ],
      },
    ]);
    await expectLater(
      target.importBackup(utf8.encode(jsonEncode(badMimeBackup))),
      throwsFormatException,
    );

    final untrimmedLogBackup = buildBackup([
      {
        'id': 'r-log',
        'title': '업무',
        'templateTitle': '업무',
        'note': '',
        'steps': ['확인'],
        'checked': [false],
        'startedAt': '2026-06-24T00:00:00.000Z',
        'troubleshooting': [
          {
            'id': 'ts-1',
            'stage': 'symptom',
            'text': '  공백 포함  ',
            'at': '2026-06-24T00:00:00.000Z',
          },
        ],
      },
    ]);
    await expectLater(
      target.importBackup(utf8.encode(jsonEncode(untrimmedLogBackup))),
      throwsFormatException,
    );

    final chunkBase64 = base64Encode(
      List<int>.filled(HanassikStore.maxAttachmentBytes, 1),
    );
    final overBudgetBackup = buildBackup([
      for (var runIndex = 0; runIndex < 3; runIndex++)
        {
          'id': 'budget-run-$runIndex',
          'title': '대용량 $runIndex',
          'templateTitle': '대용량 $runIndex',
          'note': '',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            for (var fileIndex = 0;
                fileIndex < HanassikStore.maxAttachmentsPerRun;
                fileIndex++)
              {
                'id': 'att-$runIndex-$fileIndex',
                'name': 'file-$runIndex-$fileIndex.bin',
                'dataBase64': chunkBase64,
              },
          ],
        },
    ]);
    await expectLater(
      target.importBackup(utf8.encode(jsonEncode(overBudgetBackup))),
      throwsA(isA<HanassikCapacityException>()),
    );
    expect(target.runs, isEmpty);
  });

  test(
      'load flags untrimmed troubleshooting entries as recovered and cleans them',
      () async {
    SharedPreferences.setMockInitialValues({
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'run-ts',
          'title': '장애 기록 복구',
          'templateTitle': '장애 기록 복구',
          'note': '',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'troubleshooting': [
            {
              'id': 'ts-valid',
              'stage': 'symptom',
              'text': '  앞뒤 공백  ',
              'at': '2026-06-24T00:00:00.000Z',
            },
            {
              'id': 'ts-bad-at',
              'stage': 'diagnosis',
              'text': '잘못된 시각',
              'at': ' 2026-06-24T00:00:00.000Z ',
            },
          ],
        },
      ]),
    });

    final store = await HanassikStore.load();
    expect(store.recoveredFromStorage, isTrue);
    expect(store.runs.single.troubleshooting, hasLength(1));
    expect(store.runs.single.troubleshooting.single.text, '앞뒤 공백');

    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);
  });

  test('inspectImageBytes parses EXIF orientation for JPEG and WebP VP8X', () {
    // 1. JPEG APP1 Exif\0\0 orientation 1 (unrotated)
    final jpegOrientation1 = _minimalJpegWithApp1(
      640,
      480,
      [
        ...ascii.encode('Exif'),
        0,
        0,
        ..._buildTiffOrientation(1, endian: Endian.little),
      ],
    );
    final info1 = HanassikStore.inspectImageBytes(jpegOrientation1);
    expect(info1.isValid, isTrue);
    expect(info1.mimeType, 'image/jpeg');
    expect(info1.width, 640);
    expect(info1.height, 480);
    expect(info1.swapsDisplayDimensions, isFalse);
    expect(info1.displayWidth, 640);
    expect(info1.displayHeight, 480);

    // 2. JPEG APP1 Exif\0\0 orientation 6 (little-endian II)
    final jpegOrientation6 = _minimalJpegWithApp1(
      640,
      480,
      [
        ...ascii.encode('Exif'),
        0,
        0,
        ..._buildTiffOrientation(6, endian: Endian.little),
      ],
    );
    final info6 = HanassikStore.inspectImageBytes(jpegOrientation6);
    expect(info6.isValid, isTrue);
    expect(info6.mimeType, 'image/jpeg');
    expect(info6.width, 640);
    expect(info6.height, 480);
    expect(info6.swapsDisplayDimensions, isTrue);
    expect(info6.displayWidth, 480);
    expect(info6.displayHeight, 640);

    // 3. JPEG APP1 Exif\0\0 orientation 8 (big-endian MM)
    final jpegOrientation8 = _minimalJpegWithApp1(
      800,
      600,
      [
        ...ascii.encode('Exif'),
        0,
        0,
        ..._buildTiffOrientation(8, endian: Endian.big),
      ],
    );
    final info8 = HanassikStore.inspectImageBytes(jpegOrientation8);
    expect(info8.isValid, isTrue);
    expect(info8.mimeType, 'image/jpeg');
    expect(info8.width, 800);
    expect(info8.height, 600);
    expect(info8.swapsDisplayDimensions, isTrue);
    expect(info8.displayWidth, 600);
    expect(info8.displayHeight, 800);

    // 4. JPEG with malformed/truncated APP1 Exif\0\0 segment remains valid & unswapped
    final jpegTruncatedExif = _minimalJpegWithApp1(
      640,
      480,
      [...ascii.encode('Exif'), 0, 0, 0x49, 0x49, 0x2A],
    );
    final infoTruncated = HanassikStore.inspectImageBytes(jpegTruncatedExif);
    expect(infoTruncated.isValid, isTrue);
    expect(infoTruncated.mimeType, 'image/jpeg');
    expect(infoTruncated.width, 640);
    expect(infoTruncated.height, 480);
    expect(infoTruncated.swapsDisplayDimensions, isFalse);
    expect(infoTruncated.displayWidth, 640);
    expect(infoTruncated.displayHeight, 480);

    final jpegBadOrderExif = _minimalJpegWithApp1(
      640,
      480,
      [...ascii.encode('Exif'), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    );
    final infoBadOrder = HanassikStore.inspectImageBytes(jpegBadOrderExif);
    expect(infoBadOrder.isValid, isTrue);
    expect(infoBadOrder.swapsDisplayDimensions, isFalse);

    // 5. WebP VP8X + EXIF chunk with orientation 6 (without and with Exif\0\0 prefix)
    final webpRawTiff = _minimalVp8xWithExif(
      320,
      240,
      _buildTiffOrientation(6, endian: Endian.little),
    );
    final webpRawInfo = HanassikStore.inspectImageBytes(webpRawTiff);
    expect(webpRawInfo.isValid, isTrue);
    expect(webpRawInfo.mimeType, 'image/webp');
    expect(webpRawInfo.width, 320);
    expect(webpRawInfo.height, 240);
    expect(webpRawInfo.swapsDisplayDimensions, isTrue);
    expect(webpRawInfo.displayWidth, 240);
    expect(webpRawInfo.displayHeight, 320);

    final webpPrefixedTiff = _minimalVp8xWithExif(
      320,
      240,
      [
        ...ascii.encode('Exif'),
        0,
        0,
        ..._buildTiffOrientation(6, endian: Endian.big),
      ],
    );
    final webpPrefixedInfo = HanassikStore.inspectImageBytes(webpPrefixedTiff);
    expect(webpPrefixedInfo.isValid, isTrue);
    expect(webpPrefixedInfo.mimeType, 'image/webp');
    expect(webpPrefixedInfo.width, 320);
    expect(webpPrefixedInfo.height, 240);
    expect(webpPrefixedInfo.swapsDisplayDimensions, isTrue);
    expect(webpPrefixedInfo.displayWidth, 240);
    expect(webpPrefixedInfo.displayHeight, 320);
  });

  test(
      'remainingRunsPayloadBytes accounts for templates, operations, and runs under 4 MiB web budget',
      () async {
    final store = await HanassikStore.load(
      maxTotalStorageBytes: HanassikStore.maxWebTotalStorageBytes,
    );
    await store.startRun(store.templates.first);
    final runId = store.runs.single.id;

    final prefs = await SharedPreferences.getInstance();
    int expectedRemaining() {
      final templatesBytes =
          HanassikStore.utf8ByteLength(prefs.getString(_templatesKey)!);
      final operationsRaw = prefs.getString(_operationsKey);
      final operationsBytes = operationsRaw == null
          ? 0
          : HanassikStore.utf8ByteLength(operationsRaw);
      final runsBytes =
          HanassikStore.utf8ByteLength(prefs.getString(_runsKey)!);
      final remaining = HanassikStore.maxWebTotalStorageBytes -
          templatesBytes -
          operationsBytes -
          runsBytes;
      return remaining > 0 ? remaining : 0;
    }

    final remainingBeforeOps = store.remainingRunsPayloadBytes;
    expect(remainingBeforeOps, expectedRemaining());

    final staffNote = _repeat('운영메모', 120);
    for (var i = 0; i < 40; i++) {
      await store.saveStaff(
        code: 'EMP-${i.toString().padLeft(3, '0')}',
        name: '담당자 $i',
        team: 'IT지원팀',
        note: staffNote,
      );
    }
    final opsRaw = prefs.getString(_operationsKey);
    expect(opsRaw, isNotNull);
    final operationsBytes = HanassikStore.utf8ByteLength(opsRaw!);
    expect(operationsBytes, greaterThan(40 * 1024));

    final remainingAfterOps = store.remainingRunsPayloadBytes;
    expect(remainingAfterOps, expectedRemaining());
    expect(remainingAfterOps, remainingBeforeOps - operationsBytes);

    final twoMiBBase64 =
        base64Encode(Uint8List(HanassikStore.maxAttachmentBytes));
    expect(
      await store.addAttachments(runId, [
        WorkAttachment(
          id: 'att-base',
          name: 'base.bin',
          dataBase64: twoMiBBase64,
        ),
      ]),
      isTrue,
    );

    final remainingAfterBase = store.remainingRunsPayloadBytes;
    expect(remainingAfterBase, expectedRemaining());

    // Exceeds remaining budget specifically because _operationsKey is accounted for.
    final overBudgetRawBytes =
        ((remainingAfterBase + (operationsBytes ~/ 2)) * 3) ~/ 4;
    expect(
      overBudgetRawBytes,
      lessThanOrEqualTo(HanassikStore.maxAttachmentBytes),
    );
    expect(
      await store.addAttachments(runId, [
        WorkAttachment(
          id: 'att-over-3key',
          name: 'over.bin',
          dataBase64: base64Encode(Uint8List(overBudgetRawBytes)),
        ),
      ]),
      isFalse,
    );
    expect(store.runs.single.attachments, hasLength(1));
    expect(store.remainingRunsPayloadBytes, remainingAfterBase);

    // Fits comfortably inside the remaining 3-key budget.
    final fittingRawBytes = ((remainingAfterBase - 2048) * 3) ~/ 4;
    expect(fittingRawBytes, greaterThan(0));
    expect(
      fittingRawBytes,
      lessThanOrEqualTo(HanassikStore.maxAttachmentBytes),
    );
    expect(
      await store.addAttachments(runId, [
        WorkAttachment(
          id: 'att-fits-3key',
          name: 'fits.bin',
          dataBase64: base64Encode(Uint8List(fittingRawBytes)),
        ),
      ]),
      isTrue,
    );
    expect(store.runs.single.attachments, hasLength(2));
    expect(store.remainingRunsPayloadBytes, expectedRemaining());
    expect(store.remainingRunsPayloadBytes, lessThan(2048));
  });

  test(
      'importBackup enforces JSON depth, image magic, 3-key storage budget, strict keys, and v1 compatibility',
      () async {
    Map<String, dynamic> validV2Backup({
      List<Map<String, dynamic>> templates = const [],
      List<Map<String, dynamic>> runs = const [],
      Map<String, dynamic>? operations,
    }) =>
        {
          'format': 'hanassik',
          'version': 2,
          'templates': templates,
          'runs': runs,
          'operations': operations ??
              {
                'staff': <Object>[],
                'assets': <Object>[],
                'events': <Object>[],
              },
        };

    final target = await HanassikStore.load();

    // 1. Rejects backup JSON deeper than maxStorageJsonDepth.
    final nestedOpen = '[' * (HanassikStore.maxStorageJsonDepth + 4);
    final nestedClose = ']' * (HanassikStore.maxStorageJsonDepth + 4);
    final deepJson =
        '{"format":"hanassik","version":2,"templates":$nestedOpen$nestedClose,'
        '"runs":[],"operations":{"staff":[],"assets":[],"events":[]}}';
    await expectLater(
      target.importBackup(utf8.encode(deepJson)),
      throwsFormatException,
    );

    // 2. Rejects backup containing spoofed image attachment.
    final spoofedImageBackup = validV2Backup(
      runs: [
        {
          'id': 'spoof-run',
          'title': '위장 이미지',
          'templateTitle': '위장 이미지',
          'note': '',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            {
              'id': 'spoof-png',
              'name': 'fake.png',
              'dataBase64': base64Encode([1, 2, 3]),
              'mimeType': 'image/png',
            },
          ],
        },
      ],
    );
    await expectLater(
      target.importBackup(utf8.encode(jsonEncode(spoofedImageBackup))),
      throwsFormatException,
    );
    expect(target.runs, isEmpty);

    // 3. Rejects unknown keys on backup root, run, and troubleshooting entry.
    final unknownRootBackup = {
      ...validV2Backup(),
      'unexpectedRoot': true,
    };
    await expectLater(
      target.importBackup(utf8.encode(jsonEncode(unknownRootBackup))),
      throwsFormatException,
    );

    final unknownRunKeyBackup = validV2Backup(
      runs: [
        {
          'id': 'extra-run-key',
          'title': '알 수 없는 키',
          'templateTitle': '알 수 없는 키',
          'note': '',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'unexpectedRunKey': 'smuggled',
        },
      ],
    );
    await expectLater(
      target.importBackup(utf8.encode(jsonEncode(unknownRunKeyBackup))),
      throwsFormatException,
    );

    final unknownTroubleshootingKeyBackup = validV2Backup(
      runs: [
        {
          'id': 'extra-ts-key',
          'title': '장애 기록 키',
          'templateTitle': '장애 기록 키',
          'note': '',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'troubleshooting': [
            {
              'id': 'ts-1',
              'stage': 'symptom',
              'text': '오류 확인',
              'at': '2026-06-24T00:00:00.000Z',
              'unexpectedLogKey': 1,
            },
          ],
        },
      ],
    );
    await expectLater(
      target.importBackup(
        utf8.encode(jsonEncode(unknownTroubleshootingKeyBackup)),
      ),
      throwsFormatException,
    );
    expect(target.runs, isEmpty);

    // 4. Rejects backup whose combined 3-key UTF-8 payload exceeds maxTotalStorageBytes
    // without leaving partial writes.
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: '[]',
    });
    final tightPrefs = await SharedPreferences.getInstance();
    final spyPrefs = _SpySharedPreferences(tightPrefs);
    final tightStore = HanassikStore(spyPrefs, maxTotalStorageBytes: 4096);
    final writesBefore = spyPrefs.setStringCalls;

    final over3KeyBudgetBackup = validV2Backup(
      templates: [
        {
          'id': 'tpl-budget',
          'title': '예산 테스트 템플릿',
          'steps': ['단계 1', '단계 2'],
        },
      ],
      operations: {
        'staff': [
          {
            'id': 'staff-budget',
            'code': 'EMP-999',
            'name': '김담당',
            'team': 'IT운영팀',
            'location': 'office',
            'status': 'active',
            'note': _repeat('a', 500),
          },
        ],
        'assets': <Object>[],
        'events': <Object>[],
      },
      runs: [
        {
          'id': 'run-budget',
          'title': '예산 초과 업무',
          'templateTitle': '예산 테스트 템플릿',
          'note': '',
          'steps': ['단계 1'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'attachments': [
            {
              'id': 'att-budget',
              'name': 'payload.bin',
              'dataBase64': base64Encode(Uint8List(2600)),
            },
          ],
        },
      ],
    );

    await expectLater(
      tightStore.importBackup(utf8.encode(jsonEncode(over3KeyBudgetBackup))),
      throwsA(isA<HanassikCapacityException>()),
    );
    expect(spyPrefs.setStringCalls, writesBefore);
    expect(tightStore.templates, isEmpty);
    expect(tightStore.runs, isEmpty);
    expect(tightStore.staff, isEmpty);
    expect(tightStore.assets, isEmpty);
    expect(tightPrefs.getString(_templatesKey), '[]');
    expect(tightPrefs.getString(_runsKey), isNull);
    expect(tightPrefs.getString(_operationsKey), isNull);

    // 5. Still accepts valid v1 backup omitting optional v2 fields.
    SharedPreferences.setMockInitialValues({});
    final v1Target = await HanassikStore.load();
    final v1Backup = {
      'format': 'hanassik',
      'version': 1,
      'templates': [
        {
          'id': 'v1-tpl',
          'title': '레거시 v1 템플릿',
          'steps': ['확인 1', '확인 2'],
        },
      ],
      'runs': [
        {
          'id': 'v1-run',
          'title': '레거시 v1 업무',
          'templateTitle': '레거시 v1 템플릿',
          'note': '기존 메모',
          'steps': ['확인 1', '확인 2'],
          'checked': [true, false],
          'attachments': [
            {
              'id': 'v1-att',
              'name': 'capture.png',
              'dataBase64': _oneByOnePngBase64,
              'mimeType': 'image/png',
            },
          ],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'endedAt': null,
        },
      ],
    };

    expect(
      await v1Target.importBackup(utf8.encode(jsonEncode(v1Backup))),
      (templates: 1, runs: 1, staff: 0, assets: 0),
    );
    final importedRun = v1Target.runs.single;
    expect(importedRun.id, 'v1-run');
    expect(importedRun.ticketId, isEmpty);
    expect(importedRun.requester, isEmpty);
    expect(importedRun.asset, isEmpty);
    expect(importedRun.priority, RunPriority.normal);
    expect(importedRun.isWaiting, isFalse);
    expect(importedRun.troubleshooting, isEmpty);
    expect(importedRun.attachments.single.mimeType, 'image/png');

    final reloadedV1 = await HanassikStore.load();
    expect(reloadedV1.recoveredFromStorage, isFalse);
    expect(reloadedV1.runs.single.id, 'v1-run');
  });

  test(
      'importBackup and load reject wide JSON token bombs while ignoring delimiters inside strings',
      () async {
    final target = await HanassikStore.load();

    // 1. Flat wide array bomb inside operations.events exceeds maxBackupJsonTokens.
    final wideElements = List<String>.filled(
      HanassikStore.maxBackupJsonTokens + 1,
      '0',
    ).join(',');
    final wideArrayBackup =
        '{"format":"hanassik","version":2,"templates":[],"runs":[],'
        '"operations":{"staff":[],"assets":[],"events":[$wideElements]}}';
    await expectLater(
      target.importBackup(utf8.encode(wideArrayBackup)),
      throwsFormatException,
    );

    // 2. Flat wide object-key bomb exceeds maxBackupJsonTokens before jsonDecode.
    final wideFields = List<String>.generate(
      (HanassikStore.maxBackupJsonTokens ~/ 2) + 2,
      (index) => '"k$index":0',
    ).join(',');
    final wideObjectBackup = '{$wideFields}';
    await expectLater(
      target.importBackup(utf8.encode(wideObjectBackup)),
      throwsFormatException,
    );
    expect(target.runs, isEmpty);

    // 3. Structural characters inside string literals are not counted as tokens.
    final delimiterNote = _repeat(',:{}[]', 100);
    final stringSafeBackup = {
      'format': 'hanassik',
      'version': 2,
      'templates': <Object>[],
      'runs': <Object>[],
      'operations': {
        'staff': [
          for (var index = 0; index < 400; index++)
            {
              'id': 'staff-delim-$index',
              'code': 'D-$index',
              'name': '구분자 $index',
              'team': '운영',
              'location': 'office',
              'status': 'active',
              'note': delimiterNote,
            },
        ],
        'assets': <Object>[],
        'events': <Object>[],
      },
    };
    expect(
      await target.importBackup(utf8.encode(jsonEncode(stringSafeBackup))),
      (templates: 0, runs: 0, staff: 400, assets: 0),
    );

    // 4. Storage recovery resets wide JSON bombs across templates, runs, and operations.
    final storageWideElements = List<String>.filled(
      HanassikStore.maxStorageJsonTokens + 1,
      '0',
    ).join(',');
    final storageBombArray = '[$storageWideElements]';
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: storageBombArray,
      _runsKey: storageBombArray,
      _operationsKey: '{"staff":[],"assets":[],"events":$storageBombArray}',
    });

    final recovered = await HanassikStore.load();
    expect(recovered.recoveredFromStorage, isTrue);
    expect(recovered.templates, isEmpty);
    expect(recovered.runs, isEmpty);
    expect(recovered.staff, isEmpty);
    expect(recovered.assets, isEmpty);
    expect(recovered.assetEvents, isEmpty);
  });

  test(
      'trySanitizeText handles trailing spaces, surrogate boundaries, overflow, scan cap, and leading lone surrogates',
      () {
    // Trailing and leading whitespace within the limit are trimmed cleanly.
    expect(HanassikStore.trySanitizeText('abcde   ', maxLength: 5), 'abcde');
    expect(HanassikStore.trySanitizeText('   abcde   ', maxLength: 5), 'abcde');
    expect(
      HanassikStore.trySanitizeText('abcde${' ' * 20}', maxLength: 5),
      'abcde',
    );
    expect(HanassikStore.trySanitizeText('   ', maxLength: 5), '');

    // Surrogate pairs (2 UTF-16 code units) fit at the exact boundary and fail
    // when crossing the boundary.
    expect(HanassikStore.trySanitizeText('abc😀', maxLength: 5), 'abc😀');
    expect(HanassikStore.trySanitizeText('abcd😀', maxLength: 5), isNull);
    expect(HanassikStore.trySanitizeText('ab 😀', maxLength: 5), 'ab 😀');
    expect(HanassikStore.trySanitizeText('ab  😀', maxLength: 5), isNull);

    // Interior whitespace counts toward maxLength when followed by content.
    expect(HanassikStore.trySanitizeText('ab   cd', maxLength: 6), isNull);
    expect(HanassikStore.trySanitizeText('abcde  f', maxLength: 5), isNull);
    expect(
      HanassikStore.trySanitizeText('ab${' ' * 10}c', maxLength: 5),
      isNull,
    );

    // Inputs exceeding the scan cap or non-positive maxLength return null.
    expect(
      HanassikStore.trySanitizeText(
        ' ' * (HanassikStore.maxRawTextScanLength + 1),
        maxLength: 5,
      ),
      isNull,
    );
    expect(
      HanassikStore.trySanitizeText('${' ' * (600 * 8)}a', maxLength: 600),
      isNull,
    );
    expect(HanassikStore.trySanitizeText('a', maxLength: 0), isNull);

    // Leading lone surrogates followed by whitespace do not leak leading
    // whitespace or falsely overflow maxLength.
    expect(HanassikStore.trySanitizeText('\uD800 abc', maxLength: 10), 'abc');
    expect(
      HanassikStore.trySanitizeText(
        '\uDC00\n\tabc',
        maxLength: 10,
        allowNewlines: true,
      ),
      'abc',
    );
    expect(
      HanassikStore.trySanitizeText('\uD800${' ' * 10}a', maxLength: 10),
      'a',
    );
    expect(
      HanassikStore.sanitizeSingleLineText('\uD800${' ' * 8}abc', maxLength: 8),
      'abc',
    );
  });

  test(
      'addTroubleshootingEntry and _normalizeId reject over-length text with whitespace or surrogates at boundary',
      () async {
    final store = await HanassikStore.load();
    await store.startRun(store.templates.first);
    final runId = store.runs.single.id;

    final overEntry =
        '${'가' * HanassikStore.maxTroubleshootingTextLength}  초과내용';
    await expectLater(
      store.addTroubleshootingEntry(
        runId,
        TroubleshootingStage.symptom,
        overEntry,
      ),
      throwsA(isA<OperationsException>()),
    );
    expect(store.runs.single.troubleshooting, isEmpty);

    // Surrogate pair crossing the maxTroubleshootingTextLength boundary fails.
    final surrogateOverEntry =
        '${'가' * (HanassikStore.maxTroubleshootingTextLength - 1)}😀';
    await expectLater(
      store.addTroubleshootingEntry(
        runId,
        TroubleshootingStage.symptom,
        surrogateOverEntry,
      ),
      throwsA(isA<OperationsException>()),
    );
    expect(store.runs.single.troubleshooting, isEmpty);

    // Trailing whitespace alone within the limit still succeeds.
    await store.addTroubleshootingEntry(
      runId,
      TroubleshootingStage.symptom,
      '${'가' * HanassikStore.maxTroubleshootingTextLength}   ',
    );
    expect(
      store.runs.single.troubleshooting.single.text,
      '가' * HanassikStore.maxTroubleshootingTextLength,
    );

    // Surrogate pair fitting at the exact boundary and lone surrogate + leading
    // whitespace both sanitize cleanly.
    final exactSurrogateEntry =
        '${'가' * (HanassikStore.maxTroubleshootingTextLength - 2)}😀';
    await store.addTroubleshootingEntry(
      runId,
      TroubleshootingStage.diagnosis,
      exactSurrogateEntry,
    );
    await store.addTroubleshootingEntry(
      runId,
      TroubleshootingStage.action,
      '\uD800  장애 확인',
    );
    expect(store.runs.single.troubleshooting[1].text, exactSurrogateEntry);
    expect(store.runs.single.troubleshooting[2].text, '장애 확인');

    // Storage recovery replaces an over-length ID that has whitespace at the
    // boundary rather than truncating it to maxIdLength.
    final overId = '${'x' * HanassikStore.maxIdLength}  suffix';
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: jsonEncode([
        {
          'id': overId,
          'title': '경계 ID 템플릿',
          'steps': ['확인'],
        },
      ]),
    });
    final recovered = await HanassikStore.load();
    expect(recovered.recoveredFromStorage, isTrue);
    expect(
      recovered.templates.single.id,
      isNot('x' * HanassikStore.maxIdLength),
    );
  });

  test(
      'completing a run with future startedAt clamps endedAt for clean reload and backup round-trip',
      () async {
    final futureStart = DateTime.now().toUtc().add(const Duration(minutes: 10));
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'run-clock-skew',
          'title': '시계 오차 업무',
          'templateTitle': '시계 오차 업무',
          'note': '',
          'ticketId': '',
          'requester': '',
          'asset': '',
          'priority': 'normal',
          'isWaiting': false,
          'steps': ['단계 1'],
          'checked': [false],
          'attachments': <Object>[],
          'startedAt': futureStart.toIso8601String(),
          'endedAt': null,
        },
      ]),
    });

    final store = await HanassikStore.load();
    expect(store.recoveredFromStorage, isFalse);

    await store.toggleStep('run-clock-skew', 0, true);
    final completed = store.runs.single;
    expect(completed.isDone, isTrue);
    expect(completed.endedAt, completed.startedAt);
    expect(completed.endedAt!.isBefore(completed.startedAt), isFalse);

    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);

    final backup = store.exportBackup();
    SharedPreferences.setMockInitialValues({});
    final restored = await HanassikStore.load();
    expect(
      await restored.importBackup(backup),
      (templates: 0, runs: 1, staff: 0, assets: 0),
    );
    expect(restored.runs.single.id, 'run-clock-skew');
  });

  test(
      'importBackup accepts genuine legacy HEIC attachments while rejecting spoofed HEIC',
      () async {
    final genuineHeic = _minimalIsoBmffHeic(
      majorBrand: 'heic',
      compatibleBrands: const ['mif1'],
    );
    Map<String, dynamic> buildBackup(
      String runId,
      List<Map<String, dynamic>> attachments,
    ) =>
        {
          'format': 'hanassik',
          'version': 2,
          'templates': <Object>[],
          'runs': [
            {
              'id': runId,
              'title': '레거시 HEIC 가져오기',
              'templateTitle': '레거시 HEIC 가져오기',
              'note': '',
              'steps': ['확인'],
              'checked': [false],
              'startedAt': '2026-06-24T00:00:00.000Z',
              'attachments': attachments,
            },
          ],
          'operations': {
            'staff': <Object>[],
            'assets': <Object>[],
            'events': <Object>[],
          },
        };

    final validTarget = await HanassikStore.load();
    expect(
      await validTarget.importBackup(utf8.encode(jsonEncode(buildBackup(
        'heic-import-run',
        [
          {
            'id': 'legacy-heic',
            'name': 'photo.heic',
            'dataBase64': base64Encode(genuineHeic),
            'mimeType': 'image/heic',
          },
        ],
      )))),
      (templates: 0, runs: 1, staff: 0, assets: 0),
    );
    expect(validTarget.runs.single.attachments.single.id, 'legacy-heic');
    expect(validTarget.runs.single.attachments.single.mimeType, isNull);
    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);
    expect(reloaded.runs.single.attachments.single.mimeType, isNull);

    SharedPreferences.setMockInitialValues({});
    final spoofedTarget = await HanassikStore.load();
    await expectLater(
      spoofedTarget.importBackup(utf8.encode(jsonEncode(buildBackup(
        'spoof-heic-run',
        [
          {
            'id': 'spoof-heic',
            'name': 'fake.heic',
            'dataBase64': base64Encode(utf8.encode('not-heic-payload')),
            'mimeType': 'image/heic',
          },
        ],
      )))),
      throwsFormatException,
    );
    expect(spoofedTarget.runs, isEmpty);
  });

  test(
      'importBackup merges new events for existing assets and rejects conflicting or mismatched run links',
      () async {
    final store = await HanassikStore.load();
    final staff = await store.saveStaff(code: 'E-MERGE', name: '담당자');
    final asset = await store.saveAsset(tag: 'PC-MERGE', name: '자산');
    final otherAsset = await store.saveAsset(tag: 'PC-MERGE-2', name: '다른 자산');
    await store.startRun(
      WorkTemplate(id: 'merge-run', title: '자산 점검', steps: ['확인']),
      assetId: asset.id,
    );
    final run = store.runs.single;
    final existingEvent = store.assetEvents
        .firstWhere((event) => event.assetId == asset.id)
        .toJson();
    final newEvent = {
      'id': 'ev-merged-existing-asset',
      'assetId': asset.id,
      'staffId': staff.id,
      'runId': run.id,
      'kind': 'assigned',
      'at': '2026-06-24T00:00:00.000Z',
      'note': '백업에서 복구한 이력',
    };
    Map<String, dynamic> buildBackup({
      List<Map<String, dynamic>> events = const [],
      List<Map<String, dynamic>> assets = const [],
    }) =>
        {
          'format': 'hanassik',
          'version': 2,
          'templates': <Object>[],
          'runs': [run.toJson()],
          'operations': {
            'staff': [staff.toJson()],
            'assets':
                assets.isEmpty ? [asset.toJson(), otherAsset.toJson()] : assets,
            'events': events,
          },
        };

    expect(
      await store.importBackup(utf8.encode(jsonEncode(buildBackup(
        events: [existingEvent, newEvent],
      )))),
      (templates: 0, runs: 0, staff: 0, assets: 0),
    );
    expect(
      store.assetEvents.map((event) => event.id),
      contains('ev-merged-existing-asset'),
    );

    final savedPrefs = await SharedPreferences.getInstance();
    final reloaded = await HanassikStore.load();
    expect(
      reloaded.assetEvents.map((event) => event.id),
      contains('ev-merged-existing-asset'),
    );
    expect(
      savedPrefs.getString(_operationsKey),
      contains('ev-merged-existing-asset'),
    );

    final conflictEvent = {
      ...newEvent,
      'note': '같은 ID 다른 내용',
    };
    await expectLater(
      store.importBackup(utf8.encode(jsonEncode(buildBackup(
        events: [conflictEvent],
      )))),
      throwsA(isA<OperationsException>()),
    );

    final danglingEvent = {
      'id': 'ev-dangling-run-link',
      'assetId': asset.id,
      'staffId': null,
      'runId': 'missing-run',
      'kind': 'assigned',
      'at': '2026-06-24T00:00:01.000Z',
      'note': '',
    };
    await expectLater(
      store.importBackup(utf8.encode(jsonEncode(buildBackup(
        events: [danglingEvent],
      )))),
      throwsFormatException,
    );

    final mismatchedEvent = {
      'id': 'ev-mismatched-run-link',
      'assetId': otherAsset.id,
      'staffId': null,
      'runId': run.id,
      'kind': 'assigned',
      'at': '2026-06-24T00:00:02.000Z',
      'note': '',
    };
    await expectLater(
      store.importBackup(utf8.encode(jsonEncode(buildBackup(
        events: [mismatchedEvent],
      )))),
      throwsFormatException,
    );
    expect(
      store.assetEvents.map((event) => event.id),
      isNot(contains('ev-dangling-run-link')),
    );
    expect(
      store.assetEvents.map((event) => event.id),
      isNot(contains('ev-mismatched-run-link')),
    );
  });

  test(
      'load clears dangling or mismatched asset event run links and persists recovery',
      () async {
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'run-1',
          'title': '점검 업무',
          'templateTitle': '점검 업무',
          'note': '',
          'steps': ['확인'],
          'checked': [false],
          'startedAt': '2026-06-24T00:00:00.000Z',
          'assetId': 'asset-1',
        },
      ]),
      _operationsKey: jsonEncode({
        'staff': <Object>[],
        'assets': [
          {
            'id': 'asset-1',
            'tag': 'A-1',
            'name': '자산 1',
            'serial': '',
            'note': '',
            'condition': 'available',
            'assignedStaffId': null,
          },
          {
            'id': 'asset-2',
            'tag': 'A-2',
            'name': '자산 2',
            'serial': '',
            'note': '',
            'condition': 'available',
            'assignedStaffId': null,
          },
        ],
        'events': [
          {
            'id': 'ev-valid',
            'assetId': 'asset-1',
            'staffId': null,
            'runId': 'run-1',
            'kind': 'registered',
            'at': '2026-06-24T00:00:00.000Z',
            'note': '',
          },
          {
            'id': 'ev-missing-run',
            'assetId': 'asset-1',
            'staffId': null,
            'runId': 'missing-run',
            'kind': 'assigned',
            'at': '2026-06-24T00:00:01.000Z',
            'note': '',
          },
          {
            'id': 'ev-mismatched-run',
            'assetId': 'asset-2',
            'staffId': null,
            'runId': 'run-1',
            'kind': 'assigned',
            'at': '2026-06-24T00:00:02.000Z',
            'note': '',
          },
        ],
      }),
    });

    final store = await HanassikStore.load();
    expect(store.recoveredFromStorage, isTrue);
    expect(
      store.assetEvents.map((event) => event.runId),
      ['run-1', null, null],
    );
    final preferences = await SharedPreferences.getInstance();
    final saved = jsonDecode(preferences.getString(_operationsKey)!)
        as Map<String, dynamic>;
    final savedEvents = saved['events'] as List<dynamic>;
    expect(
      savedEvents
          .map((event) => (event as Map<String, dynamic>)['runId'])
          .toList(),
      ['run-1', null, null],
    );

    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);
    expect(
      reloaded.assetEvents.map((event) => event.runId),
      ['run-1', null, null],
    );
  });

  test('load repairs completed runs missing endedAt to startedAt', () async {
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: '[]',
      _runsKey: jsonEncode([
        {
          'id': 'done-missing-ended',
          'title': '종료 시각 없는 완료 업무',
          'templateTitle': '종료 시각 없는 완료 업무',
          'note': '',
          'steps': ['확인'],
          'checked': [true],
          'startedAt': '2026-06-24T10:00:00.000Z',
        },
      ]),
    });

    final store = await HanassikStore.load();
    expect(store.recoveredFromStorage, isTrue);
    expect(store.runs.single.isDone, isTrue);
    expect(
      store.runs.single.endedAt,
      DateTime.parse('2026-06-24T10:00:00.000Z'),
    );

    final reloaded = await HanassikStore.load();
    expect(reloaded.recoveredFromStorage, isFalse);
    expect(
      reloaded.runs.single.endedAt,
      DateTime.parse('2026-06-24T10:00:00.000Z'),
    );

    final parsed = WorkRun.fromJson({
      'id': 'parsed-done',
      'templateTitle': '직접 파싱',
      'steps': ['확인'],
      'checked': [true],
      'startedAt': '2026-06-24T10:00:00.000Z',
    });
    expect(parsed.endedAt, DateTime.parse('2026-06-24T10:00:00.000Z'));
  });

  test(
      'updateRunDetails, deleteRun, and deleteCompletedRuns clear stale AssetEvent.runId links and preserve backup round-trip',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = await HanassikStore.load();
    addTearDown(store.dispose);

    final staff = await store.saveStaff(
      code: 'IT-501',
      name: '김연결',
    );
    final assetA = await store.saveAsset(tag: 'NB-501', name: '노트북 A');
    final assetB = await store.saveAsset(tag: 'NB-502', name: '노트북 B');
    final template = WorkTemplate(
      id: 't-link-clean',
      title: '자산 점검',
      steps: ['확인'],
    );

    // 1. updateRunDetails changing assetId clears mismatched event.runId
    await store.startRun(template, title: '업무 1', assetId: assetA.id);
    final run1 = store.runs.first;
    await store.assignAsset(assetA.id, staff.id, runId: run1.id);
    expect(
      store.assetEvents.where((e) => e.runId == run1.id),
      hasLength(1),
    );

    await store.updateRunDetails(
      run1.id,
      title: run1.title,
      note: '',
      assetId: assetB.id,
    );
    expect(store.assetEvents.where((e) => e.runId == run1.id), isEmpty);

    // 2. deleteRun clears deleted run's event.runId
    await store.startRun(template, title: '업무 2', assetId: assetA.id);
    final run2 = store.runs.first;
    await store.checkInAsset(assetA.id, runId: run2.id);
    expect(
      store.assetEvents.where((e) => e.runId == run2.id),
      hasLength(1),
    );
    expect(await store.deleteRun(run2.id), isTrue);
    expect(store.assetEvents.where((e) => e.runId == run2.id), isEmpty);

    // 3. deleteCompletedRuns clears completed run's event.runId
    await store.startRun(template, title: '업무 3', assetId: assetA.id);
    final run3 = store.runs.first;
    await store.finishInspection(assetA.id, runId: run3.id);
    await store.toggleStep(run3.id, 0, true);
    expect(await store.deleteCompletedRuns(), 1);
    expect(store.assetEvents.where((e) => e.runId == run3.id), isEmpty);

    // 4. Reload must not report false corruption, and backup must round-trip.
    final reloaded = await HanassikStore.load();
    addTearDown(reloaded.dispose);
    expect(reloaded.recoveredFromStorage, isFalse);

    final backupBytes = reloaded.exportBackup();
    SharedPreferences.setMockInitialValues({});
    final restored = await HanassikStore.load();
    addTearDown(restored.dispose);
    final imported = await restored.importBackup(backupBytes);
    expect(imported.assets, 2);
    expect(imported.staff, 1);
  });

  test(
      'load compacts operations instead of throwing when repairing dangling runId expands payload past total budget',
      () async {
    final minimalOps = jsonEncode({
      'staff': [
        for (var i = 0; i < 8; i++)
          {
            'id': 's$i',
            'code': 'E$i',
            'name': '직원$i',
          },
      ],
      'assets': [
        {
          'id': 'a0',
          'tag': 'NB-0',
          'name': '노트북',
        },
      ],
      'events': [
        for (var i = 0; i < 4; i++)
          {
            'id': 'e$i',
            'assetId': 'a0',
            'runId': 'r',
            'kind': 'registered',
            'at': '2026-06-24T00:00:00.000Z',
          },
      ],
    });
    final templatesRaw = '[]';
    final runsRaw = '[]';
    // Budget fits the raw compact JSON with omitted default keys, but NOT the
    // expanded re-serialized JSON emitted after _repairWorkLinks() clears runId.
    final rawTotalBytes = HanassikStore.utf8ByteLength(minimalOps) +
        HanassikStore.utf8ByteLength(templatesRaw) +
        HanassikStore.utf8ByteLength(runsRaw);
    SharedPreferences.setMockInitialValues({
      'hanassik.hasSeededDefaults': true,
      _templatesKey: templatesRaw,
      _runsKey: runsRaw,
      _operationsKey: minimalOps,
    });

    final store = await HanassikStore.load(
      maxTotalStorageBytes: rawTotalBytes + 20,
    );
    addTearDown(store.dispose);
    expect(store.recoveredFromStorage, isTrue);
    expect(store.assetEvents.every((event) => event.runId == null), isTrue);

    final reloaded = await HanassikStore.load(
      maxTotalStorageBytes: rawTotalBytes + 20,
    );
    addTearDown(reloaded.dispose);
    expect(reloaded.recoveredFromStorage, isFalse);
  });

  test(
      'inspectImageBytes parses PNG post-IDAT eXIf orientation, WebP RIFF/chunk bounds, and JPEG marker cap',
      () {
    // 1. PNG with post-IDAT eXIf orientation 6 (90 deg rotation swaps display dimensions)
    final tiffOrient6 = _buildTiffOrientation(6, endian: Endian.little);
    Uint8List pngChunk(String type, List<int> payload) {
      final header = ByteData(8)
        ..setUint32(0, payload.length, Endian.big)
        ..setUint32(
          4,
          (type.codeUnitAt(0) << 24) |
              (type.codeUnitAt(1) << 16) |
              (type.codeUnitAt(2) << 8) |
              type.codeUnitAt(3),
          Endian.big,
        );
      return Uint8List.fromList([
        ...header.buffer.asUint8List(),
        ...payload,
        0,
        0,
        0,
        0,
      ]);
    }

    final ihdrData = ByteData(13)
      ..setUint32(0, 640, Endian.big)
      ..setUint32(4, 480, Endian.big)
      ..setUint8(8, 8)
      ..setUint8(9, 2);
    final pngWithPostIdatExif = Uint8List.fromList([
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      ...pngChunk('IHDR', ihdrData.buffer.asUint8List()),
      ...pngChunk(
          'IDAT', const [0x78, 0x9C, 0x03, 0x00, 0x00, 0x00, 0x00, 0x01]),
      ...pngChunk('eXIf', tiffOrient6),
      ...pngChunk('IEND', const []),
    ]);
    final pngInfo = HanassikStore.inspectImageBytes(pngWithPostIdatExif);
    expect(pngInfo.isValid, isTrue);
    expect(pngInfo.mimeType, 'image/png');
    expect(pngInfo.width, 640);
    expect(pngInfo.height, 480);
    expect(pngInfo.swapsDisplayDimensions, isTrue);
    expect(pngInfo.displayWidth, 480);
    expect(pngInfo.displayHeight, 640);

    // 2. WebP with forged RIFF length or bad VP8L chunkSize must fail closed
    final vp8lPayload = ByteData(5)
      ..setUint8(0, 0x2F)
      ..setUint32(1, 0, Endian.little);
    final badRiffWebp = (BytesBuilder()
          ..add(ascii.encode('RIFF'))
          ..add((ByteData(4)..setUint32(0, 9999, Endian.little))
              .buffer
              .asUint8List())
          ..add(ascii.encode('WEBP'))
          ..add(ascii.encode('VP8L'))
          ..add((ByteData(4)..setUint32(0, 5, Endian.little))
              .buffer
              .asUint8List())
          ..add(vp8lPayload.buffer.asUint8List()))
        .takeBytes();
    expect(HanassikStore.inspectImageBytes(badRiffWebp).isValid, isFalse);

    final badChunkWebp = (BytesBuilder()
          ..add(ascii.encode('RIFF'))
          ..add((ByteData(4)..setUint32(0, 17, Endian.little))
              .buffer
              .asUint8List())
          ..add(ascii.encode('WEBP'))
          ..add(ascii.encode('VP8L'))
          ..add((ByteData(4)..setUint32(0, 999, Endian.little))
              .buffer
              .asUint8List())
          ..add(vp8lPayload.buffer.asUint8List()))
        .takeBytes();
    expect(HanassikStore.inspectImageBytes(badChunkWebp).isValid, isFalse);

    // 3. JPEG exceeding 512 markers before SOS/EOI must fail closed
    final baseJpeg = _minimalJpeg(100, 100);
    final paddedJpeg = BytesBuilder()
      ..add(baseJpeg.sublist(0, baseJpeg.length - 2));
    for (var i = 0; i < 515; i++) {
      paddedJpeg.add(const [0xFF, 0xFE, 0x00, 0x02]); // empty COM marker
    }
    paddedJpeg.add(const [0xFF, 0xD9]);
    expect(
      HanassikStore.inspectImageBytes(paddedJpeg.takeBytes()).isValid,
      isFalse,
    );
  });
}

class _SpySharedPreferences implements SharedPreferences {
  _SpySharedPreferences(this._inner);

  final SharedPreferences _inner;
  int setStringCalls = 0;
  bool failSetString = false;
  int failNextSetStringCalls = 0;
  Object? throwOnSetString;
  Object? throwOnSetBool;
  Duration setStringDelay = Duration.zero;

  @override
  Future<bool> setString(String key, String value) async {
    setStringCalls++;
    if (setStringDelay > Duration.zero) {
      await Future<void>.delayed(setStringDelay);
    }
    if (throwOnSetString != null) {
      throw throwOnSetString!;
    }
    if (failNextSetStringCalls > 0) {
      failNextSetStringCalls--;
      return false;
    }
    if (failSetString) {
      return false;
    }
    return _inner.setString(key, value);
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    if (throwOnSetBool != null) {
      throw throwOnSetBool!;
    }
    return _inner.setBool(key, value);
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

String _repeat(String value, int count) {
  return List<String>.filled(count, value).join();
}

Uint8List _minimalPng(int width, int height, {int? apngFrames}) {
  final builder = BytesBuilder()
    ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  final ihdr = ByteData(13)
    ..setUint32(0, width, Endian.big)
    ..setUint32(4, height, Endian.big)
    ..setUint8(8, 8)
    ..setUint8(9, 2);
  _addPngChunk(builder, 'IHDR', ihdr.buffer.asUint8List());
  if (apngFrames != null) {
    final actl = ByteData(8)
      ..setUint32(0, apngFrames, Endian.big)
      ..setUint32(4, 0, Endian.big);
    _addPngChunk(builder, 'acTL', actl.buffer.asUint8List());
  }
  _addPngChunk(builder, 'IEND', const []);
  return builder.takeBytes();
}

void _addPngChunk(BytesBuilder builder, String type, List<int> data) {
  final header = ByteData(4)..setUint32(0, data.length, Endian.big);
  builder
    ..add(header.buffer.asUint8List())
    ..add(ascii.encode(type))
    ..add(data)
    ..add(const [0, 0, 0, 0]);
}

Uint8List _minimalJpeg(int width, int height) {
  final sof = ByteData(13)
    ..setUint8(0, 0xFF)
    ..setUint8(1, 0xC0)
    ..setUint16(2, 11, Endian.big)
    ..setUint8(4, 8)
    ..setUint16(5, height, Endian.big)
    ..setUint16(7, width, Endian.big)
    ..setUint8(9, 1)
    ..setUint8(10, 1)
    ..setUint8(11, 0x11)
    ..setUint8(12, 0);
  return Uint8List.fromList([
    0xFF,
    0xD8,
    ...sof.buffer.asUint8List(),
    0xFF,
    0xD9,
  ]);
}

Uint8List _minimalGif(
  int width,
  int height, {
  int frames = 1,
  int delayCs = 10,
}) {
  final builder = BytesBuilder()..add(ascii.encode('GIF89a'));
  final lsd = ByteData(7)
    ..setUint16(0, width, Endian.little)
    ..setUint16(2, height, Endian.little);
  builder.add(lsd.buffer.asUint8List());
  for (var i = 0; i < frames; i++) {
    final gce = ByteData(8)
      ..setUint8(0, 0x21)
      ..setUint8(1, 0xF9)
      ..setUint8(2, 4)
      ..setUint8(3, 0)
      ..setUint16(4, delayCs, Endian.little)
      ..setUint8(6, 0)
      ..setUint8(7, 0);
    builder.add(gce.buffer.asUint8List());
    final desc = ByteData(10)
      ..setUint8(0, 0x2C)
      ..setUint16(5, width, Endian.little)
      ..setUint16(7, height, Endian.little);
    builder
      ..add(desc.buffer.asUint8List())
      ..add(const [2, 2, 0x4C, 0x01, 0]);
  }
  builder.addByte(0x3B);
  return builder.takeBytes();
}

Uint8List _minimalWebpVp8l(int width, int height) {
  final bits = ((width - 1) & 0x3FFF) | (((height - 1) & 0x3FFF) << 14);
  final payload = ByteData(5)
    ..setUint8(0, 0x2F)
    ..setUint32(1, bits, Endian.little);
  final bytes = BytesBuilder()
    ..add(ascii.encode('RIFF'))
    ..add((ByteData(4)..setUint32(0, 17, Endian.little)).buffer.asUint8List())
    ..add(ascii.encode('WEBP'))
    ..add(ascii.encode('VP8L'))
    ..add((ByteData(4)..setUint32(0, 5, Endian.little)).buffer.asUint8List())
    ..add(payload.buffer.asUint8List());
  return bytes.takeBytes();
}

Uint8List _minimalAnimatedWebp(int width, int height, {required int frames}) {
  final body = BytesBuilder()
    ..add(ascii.encode('WEBP'))
    ..add(ascii.encode('VP8X'))
    ..add((ByteData(4)..setUint32(0, 10, Endian.little)).buffer.asUint8List())
    ..add([
      0x02,
      0,
      0,
      0,
      (width - 1) & 0xFF,
      ((width - 1) >> 8) & 0xFF,
      ((width - 1) >> 16) & 0xFF,
      (height - 1) & 0xFF,
      ((height - 1) >> 8) & 0xFF,
      ((height - 1) >> 16) & 0xFF,
    ]);
  for (var i = 0; i < frames; i++) {
    body
      ..add(ascii.encode('ANMF'))
      ..add((ByteData(4)..setUint32(0, 16, Endian.little)).buffer.asUint8List())
      ..add(List<int>.filled(16, 0));
  }
  final bodyBytes = body.takeBytes();
  return (BytesBuilder()
        ..add(ascii.encode('RIFF'))
        ..add(
          (ByteData(4)..setUint32(0, bodyBytes.length, Endian.little))
              .buffer
              .asUint8List(),
        )
        ..add(bodyBytes))
      .takeBytes();
}

Uint8List _animatedWebpWithInnerVp8l({
  required int canvasWidth,
  required int canvasHeight,
  required int frameWidth,
  required int frameHeight,
  required int innerWidth,
  required int innerHeight,
}) {
  final innerBits =
      ((innerWidth - 1) & 0x3FFF) | (((innerHeight - 1) & 0x3FFF) << 14);
  final vp8lPayload = ByteData(5)
    ..setUint8(0, 0x2F)
    ..setUint32(1, innerBits, Endian.little);
  final anmfPayload = BytesBuilder()
    ..add([
      0,
      0,
      0,
      0,
      0,
      0,
      (frameWidth - 1) & 0xFF,
      ((frameWidth - 1) >> 8) & 0xFF,
      ((frameWidth - 1) >> 16) & 0xFF,
      (frameHeight - 1) & 0xFF,
      ((frameHeight - 1) >> 8) & 0xFF,
      ((frameHeight - 1) >> 16) & 0xFF,
      10,
      0,
      0,
      0,
    ])
    ..add(ascii.encode('VP8L'))
    ..add((ByteData(4)..setUint32(0, 5, Endian.little)).buffer.asUint8List())
    ..add(vp8lPayload.buffer.asUint8List())
    ..addByte(0); // pad odd chunk length
  final anmfBytes = anmfPayload.takeBytes();
  final body = BytesBuilder()
    ..add(ascii.encode('WEBP'))
    ..add(ascii.encode('VP8X'))
    ..add((ByteData(4)..setUint32(0, 10, Endian.little)).buffer.asUint8List())
    ..add([
      0x02,
      0,
      0,
      0,
      (canvasWidth - 1) & 0xFF,
      ((canvasWidth - 1) >> 8) & 0xFF,
      ((canvasWidth - 1) >> 16) & 0xFF,
      (canvasHeight - 1) & 0xFF,
      ((canvasHeight - 1) >> 8) & 0xFF,
      ((canvasHeight - 1) >> 16) & 0xFF,
    ])
    ..add(ascii.encode('ANMF'))
    ..add(
      (ByteData(4)..setUint32(0, anmfBytes.length, Endian.little))
          .buffer
          .asUint8List(),
    )
    ..add(anmfBytes);
  final bodyBytes = body.takeBytes();
  return (BytesBuilder()
        ..add(ascii.encode('RIFF'))
        ..add(
          (ByteData(4)..setUint32(0, bodyBytes.length, Endian.little))
              .buffer
              .asUint8List(),
        )
        ..add(bodyBytes))
      .takeBytes();
}

Uint8List _minimalBmp(int width, int height) {
  final header = ByteData(54)
    ..setUint8(0, 0x42)
    ..setUint8(1, 0x4D)
    ..setUint32(2, 54, Endian.little)
    ..setUint32(10, 54, Endian.little)
    ..setUint32(14, 40, Endian.little)
    ..setInt32(18, width, Endian.little)
    ..setInt32(22, height, Endian.little)
    ..setUint16(26, 1, Endian.little)
    ..setUint16(28, 24, Endian.little);
  return header.buffer.asUint8List();
}

Uint8List _minimalIsoBmffHeic({
  required String majorBrand,
  List<String> compatibleBrands = const [],
  bool useUnboundedBoxSize = false,
  bool useExtendedBoxSize = false,
}) {
  final body = BytesBuilder()
    ..add(ascii.encode(majorBrand))
    ..add(const [0, 0, 0, 0]);
  for (final brand in compatibleBrands) {
    body.add(ascii.encode(brand));
  }
  final bodyBytes = body.takeBytes();
  final builder = BytesBuilder();
  if (useExtendedBoxSize) {
    final totalSize = 16 + bodyBytes.length;
    builder
      ..add((ByteData(4)..setUint32(0, 1, Endian.big)).buffer.asUint8List())
      ..add(ascii.encode('ftyp'))
      ..add(
        (ByteData(8)
              ..setUint32(0, 0, Endian.big)
              ..setUint32(4, totalSize, Endian.big))
            .buffer
            .asUint8List(),
      )
      ..add(bodyBytes);
  } else {
    final boxSize = useUnboundedBoxSize ? 0 : 8 + bodyBytes.length;
    builder
      ..add(
        (ByteData(4)..setUint32(0, boxSize, Endian.big)).buffer.asUint8List(),
      )
      ..add(ascii.encode('ftyp'))
      ..add(bodyBytes);
  }
  return builder.takeBytes();
}

Uint8List _minimalVp8xStillWithOddFinalChunk(int width, int height) {
  final bits = ((width - 1) & 0x3FFF) | (((height - 1) & 0x3FFF) << 14);
  final vp8lPayload = ByteData(5)
    ..setUint8(0, 0x2F)
    ..setUint32(1, bits, Endian.little);
  final body = BytesBuilder()
    ..add(ascii.encode('WEBP'))
    ..add(ascii.encode('VP8X'))
    ..add((ByteData(4)..setUint32(0, 10, Endian.little)).buffer.asUint8List())
    ..add([
      0x00,
      0,
      0,
      0,
      (width - 1) & 0xFF,
      ((width - 1) >> 8) & 0xFF,
      ((width - 1) >> 16) & 0xFF,
      (height - 1) & 0xFF,
      ((height - 1) >> 8) & 0xFF,
      ((height - 1) >> 16) & 0xFF,
    ])
    ..add(ascii.encode('VP8L'))
    ..add((ByteData(4)..setUint32(0, 5, Endian.little)).buffer.asUint8List())
    ..add(vp8lPayload.buffer.asUint8List());
  final bodyBytes = body.takeBytes();
  return (BytesBuilder()
        ..add(ascii.encode('RIFF'))
        ..add(
          (ByteData(4)..setUint32(0, bodyBytes.length, Endian.little))
              .buffer
              .asUint8List(),
        )
        ..add(bodyBytes))
      .takeBytes();
}

Uint8List _buildTiffOrientation(int orientation, {required Endian endian}) {
  final data = ByteData(26);
  if (endian == Endian.little) {
    data
      ..setUint8(0, 0x49)
      ..setUint8(1, 0x49);
  } else {
    data
      ..setUint8(0, 0x4D)
      ..setUint8(1, 0x4D);
  }
  data
    ..setUint16(2, 42, endian)
    ..setUint32(4, 8, endian)
    ..setUint16(8, 1, endian)
    ..setUint16(10, 0x0112, endian)
    ..setUint16(12, 3, endian)
    ..setUint32(14, 1, endian)
    ..setUint16(18, orientation, endian)
    ..setUint16(20, 0, endian)
    ..setUint32(22, 0, endian);
  return data.buffer.asUint8List();
}

Uint8List _minimalJpegWithApp1(
  int width,
  int height,
  List<int> app1Payload,
) {
  final jpeg = _minimalJpeg(width, height);
  final app1Header = ByteData(4)
    ..setUint8(0, 0xFF)
    ..setUint8(1, 0xE1)
    ..setUint16(2, 2 + app1Payload.length, Endian.big);
  return Uint8List.fromList([
    0xFF,
    0xD8,
    ...app1Header.buffer.asUint8List(),
    ...app1Payload,
    ...jpeg.sublist(2),
  ]);
}

Uint8List _minimalVp8xWithExif(
  int width,
  int height,
  List<int> exifPayload,
) {
  final bits = ((width - 1) & 0x3FFF) | (((height - 1) & 0x3FFF) << 14);
  final vp8lPayload = ByteData(5)
    ..setUint8(0, 0x2F)
    ..setUint32(1, bits, Endian.little);
  final body = BytesBuilder()
    ..add(ascii.encode('WEBP'))
    ..add(ascii.encode('VP8X'))
    ..add((ByteData(4)..setUint32(0, 10, Endian.little)).buffer.asUint8List())
    ..add([
      0x08, // EXIF flag
      0,
      0,
      0,
      (width - 1) & 0xFF,
      ((width - 1) >> 8) & 0xFF,
      ((width - 1) >> 16) & 0xFF,
      (height - 1) & 0xFF,
      ((height - 1) >> 8) & 0xFF,
      ((height - 1) >> 16) & 0xFF,
    ])
    ..add(ascii.encode('VP8L'))
    ..add((ByteData(4)..setUint32(0, 5, Endian.little)).buffer.asUint8List())
    ..add(vp8lPayload.buffer.asUint8List())
    ..addByte(0) // pad odd VP8L chunk length before EXIF chunk
    ..add(ascii.encode('EXIF'))
    ..add(
      (ByteData(4)..setUint32(0, exifPayload.length, Endian.little))
          .buffer
          .asUint8List(),
    )
    ..add(exifPayload);
  if (exifPayload.length.isOdd) {
    body.addByte(0);
  }
  final bodyBytes = body.takeBytes();
  return (BytesBuilder()
        ..add(ascii.encode('RIFF'))
        ..add(
          (ByteData(4)..setUint32(0, bodyBytes.length, Endian.little))
              .buffer
              .asUint8List(),
        )
        ..add(bodyBytes))
      .takeBytes();
}
