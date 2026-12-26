import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanassik/hanassik_store.dart';
import 'package:hanassik/home_screen.dart';
import 'package:hanassik/models.dart';
import 'package:hanassik/troubleshooting_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('keeps a failed draft and appends the retry to a completed run',
      (tester) async {
    final firstSave = Completer<void>();
    var attempts = 0;
    var run = WorkRun(
      id: 'run',
      title: '프린터 연결 점검',
      templateTitle: 'PC · 주변기기 장애',
      steps: const ['동작 확인'],
      checked: const [true],
      startedAt: DateTime(2026, 11, 25, 9),
      endedAt: DateTime(2026, 11, 25, 9, 30),
      troubleshooting: [
        TroubleshootingEntry(
          id: 'symptom',
          stage: TroubleshootingStage.symptom,
          text: '인쇄 요청이 대기열에 멈춤',
          at: DateTime(2026, 11, 25, 9, 10),
        ),
      ],
    );
    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: StatefulBuilder(
            builder: (context, setState) => ListView(
              children: [
                TroubleshootingSection(
                  run: run,
                  onAdd: (stage, text) async {
                    if (++attempts == 1) await firstSave.future;
                    setState(() {
                      run = run.copyWith(troubleshooting: [
                        ...run.troubleshooting,
                        TroubleshootingEntry(
                          id: 'follow-up',
                          stage: stage,
                          text: text,
                          at: DateTime(2026, 11, 25, 10, 5),
                        ),
                      ]);
                    });
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final addButton = find.byKey(const ValueKey('troubleshooting_add'));
    final textField = find.byKey(const ValueKey('troubleshooting_text'));
    final saveButton = find.byKey(const ValueKey('troubleshooting_save'));
    final firstEntry = find.text('증상 · 2026.11.25 09:10');
    expect(firstEntry, findsOneWidget);
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
    expect(find.text('장애 기록은 1~600자로 입력하세요.'), findsOneWidget);

    await tester.tap(find.text('결과'));
    await tester.enterText(textField, '  사용자와 인쇄 정상 확인  ');
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pump();
    expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
    expect(tester.widget<CupertinoButton>(saveButton).onPressed, isNull);

    firstSave.completeError(StateError('unavailable'));
    await tester.pumpAndSettle();
    expect(find.text('기록을 저장하지 못했습니다.'), findsOneWidget);
    expect(
      tester.widget<CupertinoTextField>(textField).controller!.text,
      '  사용자와 인쇄 정상 확인  ',
    );
    expect(run.troubleshooting, hasLength(1));

    await tester.tap(saveButton);
    await tester.pumpAndSettle();
    final secondEntry = find.text('결과 · 2026.11.25 10:05');
    expect(secondEntry, findsOneWidget);
    expect(tester.getTopLeft(firstEntry).dy,
        lessThan(tester.getTopLeft(secondEntry).dy));
    expect(find.text('사용자와 인쇄 정상 확인'), findsOneWidget);
    expect(textField, findsNothing);
    expect(attempts, 2);
  });

  testWidgets(
      'appends and persists a follow-up entry on a completed run inside HanassikHome',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await HanassikStore.load();
    addTearDown(store.dispose);

    await store.startRun(
      WorkTemplate(
        id: 'tpl-troubleshooting',
        title: '프린터 장애 점검',
        steps: const ['케이블 및 전원 확인'],
      ),
      title: '3층 프린터 출력 불가',
      ticketId: 'HD-777',
    );
    final runId = store.runs.single.id;
    await store.addTroubleshootingEntry(
      runId,
      TroubleshootingStage.symptom,
      '인쇄 대기열에 작업이 멈춤',
    );
    await store.toggleStep(runId, 0, true);
    expect(store.runs.single.isDone, isTrue);

    await tester.pumpWidget(
      CupertinoApp(
        home: AnimatedBuilder(
          animation: store,
          builder: (context, _) => HanassikHome(store: store),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final runCard = find.byType(RunCard);
    expect(runCard, findsOneWidget);
    final section = find.descendant(
      of: runCard,
      matching: find.byKey(ValueKey('troubleshooting_$runId')),
    );
    expect(section, findsOneWidget);
    expect(
      find.descendant(
        of: runCard,
        matching: find.byType(TroubleshootingSection),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: section, matching: find.text('인쇄 대기열에 작업이 멈춤')),
      findsOneWidget,
    );

    final addButton = find.descendant(
      of: section,
      matching: find.byKey(const ValueKey('troubleshooting_add')),
    );
    await tester.ensureVisible(addButton);
    await tester.pumpAndSettle();
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    final outcomeStage = find.descendant(
      of: section,
      matching: find.text('결과'),
    );
    await tester.ensureVisible(outcomeStage);
    await tester.tap(outcomeStage);
    await tester.pumpAndSettle();

    final textField = find.descendant(
      of: section,
      matching: find.byKey(const ValueKey('troubleshooting_text')),
    );
    await tester.ensureVisible(textField);
    await tester.enterText(textField, '  스풀러 재시작 후 정상 출력 확인  ');
    await tester.pumpAndSettle();

    final saveButton = find.descendant(
      of: section,
      matching: find.byKey(const ValueKey('troubleshooting_save')),
    );
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    final entries = store.runs.single.troubleshooting;
    expect(entries, hasLength(2));
    expect(store.runs.single.isDone, isTrue);
    final followUp = entries.last;
    expect(followUp.stage, TroubleshootingStage.outcome);
    expect(followUp.text, '스풀러 재시작 후 정상 출력 확인');

    final expectedHeader =
        '${followUp.stage.label} · ${_formatLocalTime(followUp.at)}';
    expect(
      find.descendant(
        of: section,
        matching: find.byKey(ValueKey(followUp.id)),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: section, matching: find.text(expectedHeader)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: section,
        matching: find.text('스풀러 재시작 후 정상 출력 확인'),
      ),
      findsOneWidget,
    );
    expect(textField, findsNothing);

    final reloaded = await HanassikStore.load();
    addTearDown(reloaded.dispose);
    expect(reloaded.runs.single.troubleshooting, hasLength(2));
    expect(
      reloaded.runs.single.troubleshooting.last.stage,
      TroubleshootingStage.outcome,
    );
    expect(
      reloaded.runs.single.troubleshooting.last.text,
      '스풀러 재시작 후 정상 출력 확인',
    );
  });

  testWidgets(
      'resets draft editor and ignores stale save completion when run changes',
      (tester) async {
    final staleSave = Completer<void>();
    var activeRun = WorkRun(
      id: 'run-a',
      title: '첫 번째 업무',
      templateTitle: '장애 대응',
      steps: const ['확인'],
      checked: const [false],
      startedAt: DateTime(2026, 11, 25, 9),
    );
    final nextRun = WorkRun(
      id: 'run-b',
      title: '두 번째 업무',
      templateTitle: '장애 대응',
      steps: const ['확인'],
      checked: const [false],
      startedAt: DateTime(2026, 11, 25, 10),
    );
    late StateSetter rebuildParent;

    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: StatefulBuilder(
            builder: (context, setState) {
              rebuildParent = setState;
              return ListView(
                children: [
                  TroubleshootingSection(
                    run: activeRun,
                    onAdd: (_, __) => staleSave.future,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('troubleshooting_add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('troubleshooting_text')),
      '첫 번째 업무 임시 초안',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('troubleshooting_save')));
    await tester.pump();

    // Switch to another run while the previous save is still in flight.
    rebuildParent(() => activeRun = nextRun);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('troubleshooting_text')), findsNothing);
    expect(find.byKey(const ValueKey('troubleshooting_add')), findsOneWidget);

    // Open the editor on run-b and type a new draft; stale error from run-a
    // must not overwrite run-b's state.
    await tester.tap(find.byKey(const ValueKey('troubleshooting_add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('troubleshooting_text')),
      '두 번째 업무 초안',
    );
    await tester.pumpAndSettle();

    staleSave.completeError(StateError('stale failure'));
    await tester.pumpAndSettle();

    expect(find.text('기록을 저장하지 못했습니다.'), findsNothing);
    expect(
      tester
          .widget<CupertinoTextField>(
            find.byKey(const ValueKey('troubleshooting_text')),
          )
          .controller!
          .text,
      '두 번째 업무 초안',
    );
  });

  testWidgets(
      'rejects control and BiDi-only text locally without calling onAdd',
      (tester) async {
    var addCalls = 0;
    final run = WorkRun(
      id: 'run-bidi',
      title: '제어문자 확인',
      templateTitle: '장애 대응',
      steps: const ['확인'],
      checked: const [false],
      startedAt: DateTime(2026, 11, 25, 9),
    );

    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: ListView(
            children: [
              TroubleshootingSection(
                run: run,
                onAdd: (_, __) async {
                  addCalls++;
                },
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('troubleshooting_add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('troubleshooting_text')),
      '\u200E\u202E   ',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('troubleshooting_save')));
    await tester.pumpAndSettle();

    expect(find.text('장애 기록은 1~600자로 입력하세요.'), findsOneWidget);
    expect(addCalls, 0);
  });

  testWidgets(
      'accepts 600-char text containing CRLF and passes normalized LF text to onAdd',
      (tester) async {
    TroubleshootingStage? capturedStage;
    String? capturedText;
    final run = WorkRun(
      id: 'run-crlf',
      title: '줄바꿈 정규화 확인',
      templateTitle: '장애 대응',
      steps: const ['확인'],
      checked: const [false],
      startedAt: DateTime(2026, 11, 25, 9),
    );

    final rawText =
        '${'a' * (HanassikStore.maxTroubleshootingTextLength - 2)}\r\nb';
    final expectedText =
        '${'a' * (HanassikStore.maxTroubleshootingTextLength - 2)}\nb';
    expect(rawText.length, HanassikStore.maxTroubleshootingTextLength + 1);
    expect(expectedText.length, HanassikStore.maxTroubleshootingTextLength);

    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: ListView(
            children: [
              TroubleshootingSection(
                run: run,
                onAdd: (stage, text) async {
                  capturedStage = stage;
                  capturedText = text;
                },
              ),
            ],
          ),
        ),
      ),
    );

    final textField = find.byKey(const ValueKey('troubleshooting_text'));
    await tester.tap(find.byKey(const ValueKey('troubleshooting_add')));
    await tester.pumpAndSettle();
    await tester.enterText(textField, rawText);
    await tester.pumpAndSettle();
    expect(
      tester.widget<CupertinoTextField>(textField).controller!.text,
      rawText,
    );

    await tester.tap(find.byKey(const ValueKey('troubleshooting_save')));
    await tester.pumpAndSettle();

    expect(find.text('장애 기록은 1~600자로 입력하세요.'), findsNothing);
    expect(capturedStage, TroubleshootingStage.symptom);
    expect(capturedText, expectedText);
    expect(textField, findsNothing);
  });

  testWidgets(
      'uses label color for saving activity indicator in light and dark mode',
      (tester) async {
    for (final brightness in const [Brightness.light, Brightness.dark]) {
      final pendingSave = Completer<void>();
      final run = WorkRun(
        id: 'run-${brightness.name}',
        title: brightness == Brightness.dark ? '다크 모드 확인' : '라이트 모드 확인',
        templateTitle: '장애 대응',
        steps: const ['확인'],
        checked: const [false],
        startedAt: DateTime(2026, 11, 25, 9),
      );

      await tester.pumpWidget(
        CupertinoApp(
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
            child: ListView(
              children: [
                TroubleshootingSection(
                  run: run,
                  onAdd: (_, __) => pendingSave.future,
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('troubleshooting_add')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('troubleshooting_text')),
        brightness == Brightness.dark ? '다크 모드 저장 확인' : '라이트 모드 저장 확인',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('troubleshooting_save')));
      await tester.pump();

      final indicator = tester.widget<CupertinoActivityIndicator>(
        find.byType(CupertinoActivityIndicator),
      );
      expect(
        indicator.color?.toARGB32(),
        brightness == Brightness.dark ? 0xFFFFFFFF : 0xFF000000,
      );

      pendingSave.complete();
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
      'renders TroubleshootingSection editor at 360x640 with 2x text scale without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final run = WorkRun(
      id: 'run-scale',
      title: '고배율 점검',
      templateTitle: '장애 대응',
      steps: const ['확인'],
      checked: const [false],
      startedAt: DateTime(2026, 11, 25, 9),
      troubleshooting: [
        TroubleshootingEntry(
          id: 'entry-1',
          stage: TroubleshootingStage.symptom,
          text: '네트워크 연결이 간헐적으로 끊김',
          at: DateTime(2026, 11, 25, 9, 15),
        ),
      ],
    );

    await tester.pumpWidget(
      CupertinoApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2.0),
          ),
          child: child!,
        ),
        home: CupertinoPageScaffold(
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TroubleshootingSection(
                  run: run,
                  onAdd: (_, __) async {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('네트워크 연결이 간헐적으로 끊김'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('troubleshooting_add')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final segmented =
        find.byType(CupertinoSlidingSegmentedControl<TroubleshootingStage>);
    expect(segmented, findsOneWidget);
    for (final stage in TroubleshootingStage.values) {
      final textFinder = find.descendant(
        of: segmented,
        matching: find.text(stage.label),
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
    expect(find.byKey(const ValueKey('troubleshooting_text')), findsOneWidget);
  });

  testWidgets(
      'preserves open troubleshooting draft across scrolling far offscreen and releases keep-alive on cancel',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final store = await HanassikStore.load();
    addTearDown(store.dispose);

    final template = WorkTemplate(
      id: 'tpl-scroll-keepalive',
      title: '스크롤 유지 점검',
      steps: const ['첫 번째 확인 항목', '두 번째 확인 항목'],
    );
    for (var i = 1; i <= 10; i++) {
      await store.startRun(
        template,
        title: '스크롤 업무 $i',
        ticketId: 'HD-${100 + i}',
      );
    }

    await tester.pumpWidget(
      CupertinoApp(
        home: AnimatedBuilder(
          animation: store,
          builder: (context, _) => HanassikHome(store: store),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final firstRun = tester.widget<RunCard>(find.byType(RunCard).first).run;
    final firstSection = find.byKey(ValueKey('troubleshooting_${firstRun.id}'));
    final draftField = find.byKey(const ValueKey('troubleshooting_text'));
    final runsScrollable = find
        .descendant(
          of: find.byKey(const PageStorageKey('runs_view')),
          matching: find.byType(Scrollable),
        )
        .first;

    final addButton = find.descendant(
      of: firstSection,
      matching: find.byKey(const ValueKey('troubleshooting_add')),
    );
    await tester.ensureVisible(addButton);
    await tester.pumpAndSettle();
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    final firstDraftField = find.descendant(
      of: firstSection,
      matching: draftField,
    );
    await tester.ensureVisible(firstDraftField);
    await tester.pumpAndSettle();
    await tester.enterText(firstDraftField, '스크롤 중 유지되는 초안');
    await tester.pumpAndSettle();

    // Scroll far down past ListView's 250px cacheExtent to the bottom run.
    final position = tester.state<ScrollableState>(runsScrollable).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(250));
    expect(find.text(firstRun.title), findsNothing);

    // Scroll back up to the first run and confirm the draft is still intact.
    position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.ensureVisible(draftField);
    await tester.pumpAndSettle();
    expect(draftField, findsOneWidget);
    expect(
      tester.widget<CupertinoTextField>(draftField).controller!.text,
      '스크롤 중 유지되는 초안',
    );

    // Cancel releases keep-alive; scrolling away and back must keep it closed.
    final cancelButton = find.descendant(
      of: firstSection,
      matching: find.widgetWithText(CupertinoButton, '취소'),
    );
    await tester.ensureVisible(cancelButton);
    await tester.tap(cancelButton);
    await tester.pumpAndSettle();
    expect(draftField, findsNothing);

    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(draftField, findsNothing);
    expect(tester.takeException(), isNull);
  });
}

String _formatLocalTime(DateTime value) {
  String twoDigits(int number) => number.toString().padLeft(2, '0');

  final date = value.toLocal();
  return '${date.year}.${twoDigits(date.month)}.${twoDigits(date.day)} '
      '${twoDigits(date.hour)}:${twoDigits(date.minute)}';
}
