import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
// Keep flutter/cupertino.dart for Flutter 3.41 compatibility while CI runs 3.50.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'attachment_guard.dart';
import 'hanassik_store.dart';
import 'helpdesk_templates.dart';
import 'models.dart';
import 'operations_view.dart';
import 'troubleshooting_view.dart';

@visibleForTesting
bool isDecodedPreviewWithinBounds(int width, int height) {
  if (width <= 0 || height <= 0) {
    return false;
  }
  final fitsNormal = width <= HanassikStore.maxPreviewWidth &&
      height <= HanassikStore.maxPreviewHeight;
  final fitsRotated = width <= HanassikStore.maxPreviewHeight &&
      height <= HanassikStore.maxPreviewWidth;
  return (fitsNormal || fitsRotated) &&
      width * height <=
          HanassikStore.maxPreviewWidth * HanassikStore.maxPreviewHeight;
}

@visibleForTesting
({int targetWidth, int targetHeight}) computePreviewTargetDimensions(
  int width,
  int height,
) {
  final scale = math.min(
    1.0,
    math.min(
      HanassikStore.maxPreviewWidth / width,
      HanassikStore.maxPreviewHeight / height,
    ),
  );
  final targetWidth = (width * scale)
      .round()
      .clamp(1, math.min(width, HanassikStore.maxPreviewWidth))
      .toInt();
  final targetHeight = (height * scale)
      .round()
      .clamp(1, math.min(height, HanassikStore.maxPreviewHeight))
      .toInt();
  return (targetWidth: targetWidth, targetHeight: targetHeight);
}

const _brandColor = CupertinoDynamicColor.withBrightness(
  color: Color(0xFF2F6B4F),
  darkColor: Color(0xFF78CDA2),
);
const _brandTint = CupertinoDynamicColor.withBrightness(
  color: Color(0xFFE7F0EA),
  darkColor: Color(0xFF193126),
);
const _brandContrastingColor = CupertinoDynamicColor.withBrightness(
  color: CupertinoColors.white,
  darkColor: Color(0xFF0D100E),
);

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, @visibleForTesting this.loadStore});

  @visibleForTesting
  final Future<HanassikStore> Function()? loadStore;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<HanassikStore> _storeFuture;
  bool _isReloading = false;

  @override
  void initState() {
    super.initState();
    _storeFuture = _loadStore();
  }

  Future<HanassikStore> _loadStore() async {
    _isReloading = true;
    try {
      return await (widget.loadStore ?? HanassikStore.load)();
    } finally {
      _isReloading = false;
    }
  }

  void _reloadStore() {
    if (_isReloading) {
      return;
    }
    setState(() {
      _storeFuture = _loadStore();
    });
  }

  @override
  Widget build(BuildContext context) {
    final overlayStyle = CupertinoTheme.brightnessOf(context) == Brightness.dark
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;
    return FutureBuilder<HanassikStore>(
      future: _storeFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlayStyle,
            child: CupertinoPageScaffold(
              child: Center(
                child: Semantics(
                  label: '데이터 불러오는 중',
                  child: const CupertinoActivityIndicator(radius: 14),
                ),
              ),
            ),
          );
        }

        if (snapshot.hasError) {
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlayStyle,
            child: CupertinoPageScaffold(
              child: SafeArea(child: LoadErrorState(onRetry: _reloadStore)),
            ),
          );
        }

        if (!snapshot.hasData) {
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlayStyle,
            child: CupertinoPageScaffold(
              child: Center(
                child: Semantics(
                  label: '데이터 불러오는 중',
                  child: const CupertinoActivityIndicator(radius: 14),
                ),
              ),
            ),
          );
        }

        return AnimatedBuilder(
          animation: snapshot.data!,
          builder: (context, _) => HanassikHome(store: snapshot.data!),
        );
      },
    );
  }
}

class LoadErrorState extends StatelessWidget {
  const LoadErrorState({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: CupertinoIcons.exclamationmark_triangle,
      title: '데이터를 불러오지 못했습니다',
      message: '기기의 저장 공간을 확인한 뒤 앱을 다시 열어주세요.',
      actionLabel: onRetry == null ? null : '다시 시도',
      onAction: onRetry,
    );
  }
}

class HanassikHome extends StatefulWidget {
  const HanassikHome({super.key, required this.store});

  final HanassikStore store;

  @override
  State<HanassikHome> createState() => _HanassikHomeState();
}

class _HanassikHomeState extends State<HanassikHome> {
  late final PageController _pageController;
  int _selectedTab = 0;
  int _queueRevision = 0;
  String? _queueStaffId;
  String? _queueAssetId;
  bool _isHandlingBackup = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isTemplatesTab = _selectedTab == 1;
    final canShowCreateButton =
        isTemplatesTab || (_selectedTab == 0 && widget.store.runs.isEmpty);
    final isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

    return _NoticeHost(
      child: Builder(
        builder: (context) => CupertinoPageScaffold(
          navigationBar: CupertinoNavigationBar(
            middle: const Text('하나씩'),
            trailing: canShowCreateButton
                ? _CupertinoIconAction(
                    key: const Key('create_template_button'),
                    label: '템플릿 만들기',
                    icon: CupertinoIcons.add,
                    onPressed: () => _showTemplateSheet(context),
                  )
                : null,
          ),
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    children: [
                      if (isAndroid) ...[
                        _CupertinoIconAction(
                          label: '데이터 백업 및 복원',
                          icon: CupertinoIcons.archivebox,
                          onPressed: _isHandlingBackup
                              ? null
                              : () => _showBackupActions(context),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: CupertinoSlidingSegmentedControl<int>(
                          groupValue: _selectedTab,
                          backgroundColor:
                              _resolved(CupertinoColors.systemGrey5, context),
                          thumbColor: _surfaceColor(context),
                          padding: const EdgeInsets.all(3),
                          children: {
                            0: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 6,
                                ),
                                child: Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '진행 업무',
                                      maxLines: 1,
                                      softWrap: false,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            1: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 6,
                                ),
                                child: Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '템플릿',
                                      maxLines: 1,
                                      softWrap: false,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            2: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 6,
                                ),
                                child: Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '직원·자산',
                                      maxLines: 1,
                                      softWrap: false,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          },
                          onValueChanged: (index) {
                            if (index != null) _selectTab(index);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.store.recoveredFromStorage)
                  _RecoveryNotice(
                    onDismiss: widget.store.dismissRecoveryNotice,
                  ),
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    onPageChanged: (index) {
                      if (_selectedTab != index) {
                        setState(() => _selectedTab = index);
                      }
                    },
                    children: [
                      RunsView(
                        key: ValueKey(_queueRevision),
                        store: widget.store,
                        onShowTemplates: () => _selectTab(1),
                        staffId: _queueStaffId,
                        assetId: _queueAssetId,
                        onClearWorkScope: () => _showWork(),
                      ),
                      TemplatesView(
                        store: widget.store,
                        onRunStarted: _showWork,
                      ),
                      OperationsView(
                        store: widget.store,
                        onStartWork: (templateId, {staffId, assetId}) =>
                            _startOperationsWork(
                                context, templateId, staffId, assetId),
                        onShowWork: _showWork,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showWork({String? staffId, String? assetId}) {
    final scopeChanged = _queueStaffId != staffId || _queueAssetId != assetId;
    setState(() {
      _queueStaffId = staffId;
      _queueAssetId = assetId;
      if (scopeChanged) {
        _queueRevision++;
      }
    });
    _selectTab(0);
  }

  Future<void> _startOperationsWork(
    BuildContext context,
    String templateId,
    String? staffId,
    String? assetId,
  ) async {
    final template = widget.store.templates
            .where((template) => template.id == templateId)
            .firstOrNull ??
        helpdeskTemplates
            .where((template) => template.id == templateId)
            .firstOrNull;
    if (template == null) {
      _showError(context, '업무 템플릿을 찾을 수 없습니다.');
      return;
    }
    final startedRun = await _showCupertinoSheet<_RunDetailsResult>(
      context,
      StartRunSheet(
        store: widget.store,
        template: template,
        staffId: staffId,
        assetId: assetId,
      ),
    );
    if (startedRun != null && context.mounted) {
      _showWork();
      _showNotice(context, '"${startedRun.title}" 업무를 시작했습니다.');
    }
  }

  void _selectTab(int index) {
    final previousTab = _selectedTab;
    if (previousTab != index) {
      setState(() => _selectedTab = index);
    }
    if (_pageController.hasClients) {
      if ((previousTab - index).abs() > 1) {
        _pageController.jumpToPage(index);
      } else {
        _pageController.animateToPage(
          index,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  Future<void> _showTemplateSheet(BuildContext context) async {
    await _showCupertinoSheet<void>(
      context,
      AddTemplateSheet(store: widget.store),
    );
  }

  Future<void> _showBackupActions(BuildContext context) async {
    if (_isHandlingBackup) return;
    setState(() => _isHandlingBackup = true);
    bool? export;

    try {
      export = await showCupertinoModalPopup<bool>(
        context: context,
        builder: (context) => CupertinoActionSheet(
          title: const Text('데이터 백업 및 복원'),
          message: const Text(
            '백업에는 직원·자산 정보, 업무와 첨부파일이 포함됩니다. 접근을 제한할 수 있는 위치에 저장하세요.',
          ),
          actions: [
            CupertinoActionSheetAction(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('백업 파일 저장'),
            ),
            CupertinoActionSheetAction(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('백업 파일에서 가져오기'),
            ),
          ],
          cancelButton: CupertinoActionSheetAction(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('취소'),
          ),
        ),
      );
      if (!context.mounted || export == null) return;

      if (export) {
        final Uint8List bytes;
        try {
          bytes = widget.store.exportBackup();
        } on FormatException catch (error) {
          throw _BackupUserException(error.message);
        }
        final savedUri = await _runSerializedPickerOperation(
          () => FilePicker.saveFile(
            fileName:
                'hanassik-${DateTime.now().toIso8601String().split('T').first}.json',
            bytes: bytes,
            mimeType: 'application/json',
          ),
        );
        if (savedUri != null && context.mounted) {
          _showNotice(context, '백업 파일을 저장했습니다.');
        }
        return;
      }

      String? noticeMessage;
      await _runSerializedPickerOperation(() async {
        final pickedPaths = <String>[];
        String? pickerCacheDir;
        try {
          final file = await FilePicker.pickFile();
          if (file == null) return;
          final extracted = _extractPickedFilePath(file);
          if (extracted.isInvalid) {
            throw const _BackupUserException('지원되는 하나씩 백업 파일을 선택하세요.');
          }
          final filePath = extracted.path;
          final enforceAndroidPickerBoundary =
              !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
          if (filePath != null && filePath.isNotEmpty) {
            pickedPaths.add(filePath);
            pickerCacheDir = await PickerCacheBridge.getPickerCacheDir();
            if (pickerCacheDir != null) {
              if (!isFilePathWithinDirectory(pickerCacheDir, filePath)) {
                throw const _BackupUserException('지원되는 하나씩 백업 파일을 선택하세요.');
              }
            } else if (enforceAndroidPickerBoundary) {
              throw const _BackupUserException('지원되는 하나씩 백업 파일을 선택하세요.');
            }
          }
          final knownLength = file.lengthSync() ?? await file.length();
          if (knownLength != null && knownLength <= 0) {
            throw const _BackupUserException('지원되는 하나씩 백업 파일을 선택하세요.');
          }
          if (knownLength != null &&
              knownLength > HanassikStore.maxBackupBytes) {
            throw const _BackupUserException('백업 파일 용량 한도를 초과했습니다.');
          }
          final bytes = await readBoundedStream(
            file.readAsByteStream(),
            maxBytes: HanassikStore.maxBackupBytes,
          );
          if (bytes == null || bytes.isEmpty) {
            throw const _BackupUserException('백업 파일을 읽을 수 없거나 용량 한도를 초과했습니다.');
          }
          if (!context.mounted) return;
          final ({int templates, int runs, int staff, int assets}) imported;
          try {
            imported = await widget.store.importBackup(bytes);
          } on FormatException catch (error) {
            throw _BackupUserException(error.message);
          }
          noticeMessage =
              '템플릿 ${imported.templates}개, 업무 ${imported.runs}개, 직원 ${imported.staff}명, 자산 ${imported.assets}개를 가져왔습니다.';
        } finally {
          await _cleanupPickerTemporaryFiles(
            pickedPaths: pickedPaths,
            pickerCacheDir: pickerCacheDir,
          );
        }
      });
      if (context.mounted && noticeMessage != null) {
        _showNotice(context, noticeMessage!);
      }
    } on _BackupUserException catch (error) {
      if (context.mounted) _showError(context, error.message);
    } on HanassikCapacityException catch (error) {
      if (context.mounted) _showError(context, error.message);
    } on OperationsException catch (error) {
      if (context.mounted) _showError(context, error.message);
    } on Object {
      if (context.mounted) {
        _showError(
          context,
          export == true ? '백업 파일을 저장하지 못했습니다.' : '가져오기를 완료하지 못했습니다. 다시 시도하세요.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isHandlingBackup = false);
      } else {
        _isHandlingBackup = false;
      }
    }
  }
}

class _BackupUserException implements Exception {
  const _BackupUserException(this.message);

  final String message;
}

class _RecoveryNotice extends StatelessWidget {
  const _RecoveryNotice({required this.onDismiss});

  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Container(
        decoration: BoxDecoration(
          color: _brandTint.resolveFrom(context),
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Icon(
              CupertinoIcons.info_circle,
              color: _brandColor.resolveFrom(context),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                '일부 저장 데이터가 손상되어 사용할 수 있는 항목만 복구했습니다.',
              ),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              minimumSize: const Size.square(48),
              onPressed: onDismiss,
              child: const Text('확인'),
            ),
          ],
        ),
      ),
    );
  }
}

class RunsView extends StatefulWidget {
  const RunsView({
    super.key,
    required this.store,
    required this.onShowTemplates,
    this.staffId,
    this.assetId,
    this.onClearWorkScope,
  });

  final HanassikStore store;
  final VoidCallback onShowTemplates;
  final String? staffId;
  final String? assetId;
  final VoidCallback? onClearWorkScope;

  @override
  State<RunsView> createState() => _RunsViewState();
}

class _RunsViewState extends State<RunsView>
    with AutomaticKeepAliveClientMixin<RunsView> {
  final _searchController = TextEditingController();
  final _resultsScroll = ScrollController(keepScrollOffset: false);
  _RunFilter _filter = _RunFilter.all;
  bool _isPickingAttachments = false;
  bool _isDeletingCompleted = false;
  final Set<String> _deletingRunIds = <String>{};
  final Set<String> _togglingSteps = <String>{};
  final Set<String> _removingAttachmentIds = <String>{};

  HanassikStore get store => widget.store;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _searchController.dispose();
    _resultsScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isScoped = widget.staffId != null || widget.assetId != null;
    if (store.runs.isEmpty && !isScoped) {
      return EmptyState(
        icon: CupertinoIcons.checkmark_rectangle,
        title: '진행 중인 업무가 없습니다',
        message: '템플릿이나 직원·자산 화면에서 업무를 시작할 수 있습니다.',
        actionLabel: '템플릿 보기',
        onAction: widget.onShowTemplates,
      );
    }

    final scopedRuns = store.runs
        .where((run) =>
            (widget.staffId == null || run.staffId == widget.staffId) &&
            (widget.assetId == null || run.assetId == widget.assetId))
        .toList();
    final activeCount = scopedRuns.where(_RunFilter.active.includes).length;
    final completedCount =
        scopedRuns.where(_RunFilter.completed.includes).length;
    final totalStepCount = scopedRuns.fold<int>(
      0,
      (total, run) => total + run.steps.length,
    );
    final completedStepCount = scopedRuns.fold<int>(
      0,
      (total, run) => total + run.completedCount,
    );
    final query = _searchController.text.trim().toLowerCase();
    final matchingRuns =
        scopedRuns.where((run) => _matches(run, query)).toList();
    final sections = {
      for (final status in _RunFilter.values.skip(1))
        if (_filter == _RunFilter.all || _filter == status)
          status: _orderedRuns(matchingRuns.where(status.includes), status),
    }..removeWhere((_, runs) => runs.isEmpty);

    final showSummary = !isScoped && query.isEmpty && _filter == _RunFilter.all;
    final listItems = <Object>[
      if (showSummary) const _RunsSummaryItem(),
      if (sections.isEmpty) const _RunsEmptyItem(),
      for (final section in sections.entries) ...[
        _RunSectionHeaderItem(section.key, section.value.length),
        ...section.value,
      ],
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isScoped)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    [
                      if (widget.staffId != null)
                        store.staffById(widget.staffId)?.name ?? '직원',
                      if (widget.assetId != null)
                        store.assetById(widget.assetId)?.tag ?? '자산',
                      '관련 업무',
                    ].join(' · '),
                    style: _subheadlineStyle(context),
                  ),
                ),
                CupertinoButton(
                  minimumSize: const Size.square(48),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  onPressed: widget.onClearWorkScope,
                  child: const Text('전체 업무'),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: CupertinoTextField(
              key: const Key('run_search_field'),
              controller: _searchController,
              placeholder: '티켓, 직원, 자산, 장애 기록 검색',
              textInputAction: TextInputAction.search,
              onChanged: (_) => _refreshResults(),
              prefix: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Icon(
                  CupertinoIcons.search,
                  size: 18,
                  color: _secondaryLabelColor(context),
                ),
              ),
              suffixMode: OverlayVisibilityMode.editing,
              suffix: Semantics(
                label: '검색어 지우기',
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size.square(48),
                  onPressed: () => _refreshResults(_searchController.clear),
                  child: const Icon(CupertinoIcons.xmark_circle_fill, size: 18),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: CupertinoSlidingSegmentedControl<_RunFilter>(
            groupValue: _filter,
            backgroundColor: _resolved(CupertinoColors.systemGrey5, context),
            thumbColor: _surfaceColor(context),
            children: {
              for (final filter in _RunFilter.values)
                filter: ConstrainedBox(
                  key: ValueKey<String>('run_filter_${filter.name}'),
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 6,
                    ),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          filter.label,
                          maxLines: 1,
                          softWrap: false,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ),
            },
            onValueChanged: (filter) {
              if (filter != null) {
                _refreshResults(() => _filter = filter);
              }
            },
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: _resultsScroll,
            key: const PageStorageKey('runs_view'),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            itemCount: listItems.length,
            itemBuilder: (context, index) {
              final item = listItems[index];
              if (item is _RunsSummaryItem) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: RunsSummary(
                    activeCount: activeCount,
                    completedCount: completedCount,
                    waitingCount:
                        scopedRuns.length - activeCount - completedCount,
                    progress: totalStepCount == 0
                        ? 0
                        : completedStepCount / totalStepCount,
                  ),
                );
              }
              if (item is _RunsEmptyItem) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    query.isNotEmpty
                        ? '검색 결과가 없습니다'
                        : (isScoped ? '연결된 업무가 없습니다' : '이 상태의 업무가 없습니다'),
                    textAlign: TextAlign.center,
                    style: _bodyStyle(context),
                  ),
                );
              }
              if (item is _RunSectionHeaderItem) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${item.status.heading} ${item.count}개',
                          style: _sectionTitleStyle(context),
                        ),
                      ),
                      if (!isScoped &&
                          item.status == _RunFilter.completed &&
                          query.isEmpty)
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size.square(48),
                          onPressed: () => _deleteCompletedRuns(completedCount),
                          child: const Text('완료 기록 정리'),
                        ),
                    ],
                  ),
                );
              }
              final run = item as WorkRun;
              return Padding(
                key: ValueKey(run.id),
                padding: const EdgeInsets.only(bottom: 12),
                child: Dismissible(
                  key: ValueKey('dismiss_run_${run.id}'),
                  direction: DismissDirection.endToStart,
                  background: const _DeleteBackground(),
                  confirmDismiss: (_) async {
                    await _deleteRun(run);
                    // The list removes the row only after the store saves.
                    return false;
                  },
                  child: RunCard(
                    run: run,
                    onToggle: (stepIndex, value) =>
                        _toggleRunStep(run, stepIndex, value),
                    onEditDetails: () => _editRunDetails(run),
                    onDelete: () => _deleteRun(run),
                    onToggleWaiting:
                        run.isDone ? null : () => _toggleWaiting(run),
                    onAddAttachments: () => _addAttachments(run),
                    onRemoveAttachment: (attachment) =>
                        _removeAttachment(run, attachment),
                    onAddTroubleshooting: (stage, text) =>
                        store.addTroubleshootingEntry(run.id, stage, text),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _refreshResults([VoidCallback? update]) {
    setState(() => update?.call());
    if (_resultsScroll.hasClients) _resultsScroll.jumpTo(0);
  }

  void _resetSearchAndFilter() {
    if (_searchController.text.isEmpty && _filter == _RunFilter.all) {
      return;
    }
    setState(() {
      _searchController.clear();
      _filter = _RunFilter.all;
    });
  }

  bool _matches(WorkRun run, String query) {
    if (query.isEmpty) return true;
    final person = store.staffById(run.staffId);
    final equipment = store.assetById(run.assetId);
    return [
      run.title,
      run.templateTitle,
      run.ticketId,
      run.requester,
      run.asset,
      run.note,
      if (person != null) ...[person.code, person.name],
      if (equipment != null) ...[
        equipment.tag,
        equipment.name,
        equipment.serial
      ],
      ...run.troubleshooting.map((entry) => entry.text),
    ].any((value) => value.toLowerCase().contains(query));
  }

  List<WorkRun> _orderedRuns(Iterable<WorkRun> runs, _RunFilter status) {
    return runs.toList()
      ..sort((first, second) {
        if (status == _RunFilter.completed) {
          return (second.endedAt ?? second.startedAt)
              .compareTo(first.endedAt ?? first.startedAt);
        }
        final priority = second.priority.index.compareTo(first.priority.index);
        return priority == 0
            ? second.startedAt.compareTo(first.startedAt)
            : priority;
      });
  }

  Future<void> _deleteRun(WorkRun run) async {
    if (!_deletingRunIds.add(run.id)) {
      return;
    }
    try {
      final confirmed = await _confirmDelete(
        context,
        title: '진행 업무 삭제',
        message: '"${run.title}" 업무와 첨부파일을 삭제할까요?',
      );
      if (!confirmed || !mounted) {
        return;
      }

      try {
        final deleted = await store.deleteRun(run.id);
        if (deleted && mounted) {
          if (store.runs.isEmpty) {
            _resetSearchAndFilter();
          }
          _showNotice(context, '"${run.title}" 업무를 삭제했습니다.');
        }
      } on Object {
        if (mounted) {
          _showError(context, '진행 업무를 삭제하지 못했습니다.');
        }
      }
    } finally {
      _deletingRunIds.remove(run.id);
    }
  }

  Future<void> _toggleWaiting(WorkRun run) async {
    try {
      final saved = await store.setRunWaiting(run.id, !run.isWaiting);
      if (mounted && !saved) {
        _showError(context, '업무 상태를 변경하지 못했습니다.');
      }
    } on Object {
      if (mounted) {
        _showError(context, '업무 상태를 변경하지 못했습니다.');
      }
    }
  }

  Future<void> _editRunDetails(WorkRun run) async {
    final updatedRun = await _showCupertinoSheet<_RunDetailsResult>(
      context,
      EditRunDetailsSheet(store: store, run: run),
    );
    if (updatedRun == null || !mounted) {
      return;
    }

    _showNotice(context, '"${updatedRun.title}" 업무 정보를 수정했습니다.');
  }

  Future<void> _toggleRunStep(
    WorkRun run,
    int index,
    bool value,
  ) async {
    final key = '${run.id}\u0000$index';
    if (!_togglingSteps.add(key)) {
      return;
    }
    try {
      await store.toggleStep(run.id, index, value);
    } on Object {
      if (mounted) {
        _showError(context, '체크 상태를 저장하지 못했습니다.');
      }
    } finally {
      _togglingSteps.remove(key);
    }
  }

  Future<void> _deleteCompletedRuns(int completedCount) async {
    if (_isDeletingCompleted) {
      return;
    }
    _isDeletingCompleted = true;
    try {
      final confirmed = await _confirmDelete(
        context,
        title: '완료된 업무 삭제',
        message: '완료된 업무 $completedCount개와 첨부파일을 삭제할까요?',
      );
      if (!confirmed || !mounted) {
        return;
      }

      try {
        final deletedCount = await store.deleteCompletedRuns();
        if (!mounted || deletedCount == 0) {
          return;
        }
        if (store.runs.isEmpty) {
          _resetSearchAndFilter();
        }

        _showNotice(context, '완료된 업무 $deletedCount개를 삭제했습니다.');
      } on Object {
        if (mounted) {
          _showError(context, '완료된 업무를 삭제하지 못했습니다.');
        }
      }
    } finally {
      _isDeletingCompleted = false;
    }
  }

  Future<void> _addAttachments(WorkRun run) async {
    if (_isPickingAttachments) {
      return;
    }

    final initialRemainingSlots =
        HanassikStore.maxAttachmentsPerRun - run.attachments.length;
    if (initialRemainingSlots <= 0) {
      _showError(
        context,
        '첨부파일은 업무당 최대 ${HanassikStore.maxAttachmentsPerRun}개까지 가능합니다.',
      );
      return;
    }

    if (store.remainingAttachmentEncodedBytes <= 0 ||
        store.remainingRunsPayloadBytes <= 0) {
      _showError(context, '첨부파일을 저장하지 못했습니다.');
      return;
    }

    _isPickingAttachments = true;
    try {
      String? errorMessage;
      String? noticeMessage;
      await _runSerializedPickerOperation(() async {
        final pickedPaths = <String>[];
        String? pickerCacheDir;

        try {
          final List<PlatformFile> files;
          try {
            files = await FilePicker.pickFiles();
          } on Object {
            errorMessage = '첨부파일을 선택하지 못했습니다.';
            return;
          }

          if (files.isEmpty) {
            return;
          }

          for (final file in files) {
            final extracted = _extractPickedFilePath(file);
            final path = extracted.path;
            if (path != null && path.isNotEmpty) {
              pickedPaths.add(path);
            }
          }

          if (pickedPaths.isNotEmpty) {
            pickerCacheDir = await PickerCacheBridge.getPickerCacheDir();
          }

          final currentRunIndex =
              store.runs.indexWhere((item) => item.id == run.id);
          if (currentRunIndex == -1) {
            errorMessage = '첨부파일을 저장하지 못했습니다.';
            return;
          }
          final currentRun = store.runs[currentRunIndex];
          final remainingSlots = HanassikStore.maxAttachmentsPerRun -
              currentRun.attachments.length;
          if (remainingSlots <= 0) {
            errorMessage =
                '첨부파일은 업무당 최대 ${HanassikStore.maxAttachmentsPerRun}개까지 가능합니다.';
            return;
          }

          var remainingEncodedBudget = store.remainingAttachmentEncodedBytes;
          var remainingPayloadBytes = store.remainingRunsPayloadBytes;
          var remainingImagePixels = HanassikStore.maxImagePixelsPerRun -
              HanassikStore.runImagePixelCount(currentRun.attachments);
          final attachments = <WorkAttachment>[];
          var skippedCount = 0;
          var hadReadError = false;
          final enforceAndroidPickerBoundary =
              !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
          for (final file
              in files.take(HanassikStore.maxRawAttachmentsPerEntry)) {
            if (attachments.length >= remainingSlots) {
              skippedCount++;
              continue;
            }

            final extracted = _extractPickedFilePath(file);
            if (extracted.isInvalid) {
              skippedCount++;
              continue;
            }
            final filePath = extracted.path;
            if (filePath != null && filePath.isNotEmpty) {
              if (pickerCacheDir != null) {
                var withinCache = false;
                try {
                  withinCache = isFilePathWithinDirectory(
                    pickerCacheDir,
                    filePath,
                  );
                } on Object {
                  withinCache = false;
                }
                if (!withinCache) {
                  skippedCount++;
                  continue;
                }
              } else if (enforceAndroidPickerBoundary) {
                skippedCount++;
                continue;
              }
            }

            final sanitizedName = sanitizeAttachmentFileName(
              file.name,
              maxLength: HanassikStore.maxAttachmentNameLength,
            );
            if (sanitizedName == null) {
              skippedCount++;
              continue;
            }

            final attachmentId = HanassikStore.newId();
            final hasLeadingComma =
                currentRun.attachments.isNotEmpty || attachments.isNotEmpty;
            final shellJsonBytes = HanassikStore.utf8ByteLength(
                  jsonEncode(
                    WorkAttachment(
                      id: attachmentId,
                      name: sanitizedName,
                      dataBase64: '',
                      mimeType: 'application/pdf',
                    ).toJson(),
                  ),
                ) +
                (hasLeadingComma ? 1 : 0);
            final effectiveEncodedBudget = math.min(
              remainingEncodedBudget,
              math.max(0, remainingPayloadBytes - shellJsonBytes),
            );
            final maxRawBytesByBudget = (effectiveEncodedBudget ~/ 4) * 3;
            final maxBytesForFile = math.min(
              HanassikStore.maxAttachmentBytes,
              maxRawBytesByBudget,
            );
            if (maxBytesForFile <= 0) {
              skippedCount++;
              continue;
            }

            int? knownLength;
            try {
              knownLength = file.lengthSync() ?? await file.length();
            } on Object {
              hadReadError = true;
              skippedCount++;
              continue;
            }
            if (knownLength != null &&
                (knownLength <= 0 || knownLength > maxBytesForFile)) {
              skippedCount++;
              continue;
            }

            Uint8List? bytes;
            try {
              bytes = await readBoundedStream(
                file.readAsByteStream(),
                maxBytes: maxBytesForFile,
              );
            } on Object {
              hadReadError = true;
              bytes = null;
            }
            if (bytes == null || bytes.isEmpty) {
              skippedCount++;
              continue;
            }

            final inspection = HanassikStore.inspectImageBytes(bytes);
            final String? mimeType;
            if (inspection.isRecognizedImage) {
              if (!inspection.isValid ||
                  inspection.totalPixels > remainingImagePixels) {
                skippedCount++;
                continue;
              }
              mimeType = inspection.mimeType;
            } else {
              mimeType =
                  HanassikStore.detectNonImageMimeType(sanitizedName, bytes);
            }

            final encoded = base64Encode(bytes);
            final candidate = WorkAttachment(
              id: attachmentId,
              name: sanitizedName,
              dataBase64: encoded,
              mimeType: mimeType,
            );
            final addedJsonBytes =
                HanassikStore.utf8ByteLength(jsonEncode(candidate.toJson())) +
                    (hasLeadingComma ? 1 : 0);
            if (encoded.length > remainingEncodedBudget ||
                addedJsonBytes > remainingPayloadBytes) {
              skippedCount++;
              continue;
            }

            remainingEncodedBudget -= encoded.length;
            remainingPayloadBytes -= addedJsonBytes;
            if (inspection.isRecognizedImage) {
              remainingImagePixels -= inspection.totalPixels;
            }

            attachments.add(candidate);
          }

          if (files.length > HanassikStore.maxRawAttachmentsPerEntry) {
            skippedCount +=
                files.length - HanassikStore.maxRawAttachmentsPerEntry;
          }

          if (attachments.isEmpty && hadReadError) {
            errorMessage = '첨부파일을 선택하지 못했습니다.';
            return;
          }
          if (attachments.isEmpty) {
            if (skippedCount > 0) {
              errorMessage = '첨부 가능한 파일이 없어 $skippedCount개를 제외했습니다.';
            }
            return;
          }
          if (!mounted) {
            return;
          }

          bool saved;
          try {
            saved = await store.addAttachments(run.id, attachments);
          } on Object {
            saved = false;
          }
          if (!mounted) {
            return;
          }
          if (!saved) {
            errorMessage = '첨부파일을 저장하지 못했습니다.';
            return;
          }

          noticeMessage = skippedCount == 0
              ? '첨부파일 ${attachments.length}개를 추가했습니다.'
              : '첨부파일 ${attachments.length}개를 추가하고 $skippedCount개는 제외했습니다.';
        } finally {
          await _cleanupPickerTemporaryFiles(
            pickedPaths: pickedPaths,
            pickerCacheDir: pickerCacheDir,
          );
        }
      });
      if (mounted) {
        if (errorMessage != null) {
          _showError(context, errorMessage!);
        } else if (noticeMessage != null) {
          _showNotice(context, noticeMessage!);
        }
      }
    } on Object {
      if (mounted) {
        _showError(context, '첨부파일을 선택하지 못했습니다.');
      }
    } finally {
      _isPickingAttachments = false;
    }
  }

  Future<void> _removeAttachment(
    WorkRun run,
    WorkAttachment attachment,
  ) async {
    final key = '${run.id}\u0000${attachment.id}';
    if (!_removingAttachmentIds.add(key)) {
      return;
    }

    try {
      final removed = await store.removeAttachment(run.id, attachment.id);
      if (!removed && mounted) {
        _showError(context, '첨부파일을 삭제하지 못했습니다.');
      }
    } on Object {
      if (mounted) {
        _showError(context, '첨부파일을 삭제하지 못했습니다.');
      }
    } finally {
      _removingAttachmentIds.remove(key);
    }
  }
}

class _RunsSummaryItem {
  const _RunsSummaryItem();
}

class _RunsEmptyItem {
  const _RunsEmptyItem();
}

class _RunSectionHeaderItem {
  const _RunSectionHeaderItem(this.status, this.count);

  final _RunFilter status;
  final int count;
}

enum _RunFilter {
  all('전체', '전체 업무'),
  active('진행 중', '진행 중'),
  waiting('대기', '대기 중'),
  completed('완료', '완료된 업무');

  const _RunFilter(this.label, this.heading);

  final String label;
  final String heading;

  bool includes(WorkRun run) => switch (this) {
        all => true,
        active => !run.isDone && !run.isWaiting,
        waiting => !run.isDone && run.isWaiting,
        completed => run.isDone,
      };
}

class RunsSummary extends StatelessWidget {
  const RunsSummary({
    super.key,
    required this.activeCount,
    required this.completedCount,
    required this.waitingCount,
    required this.progress,
  });

  final int activeCount;
  final int completedCount;
  final int waitingCount;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return _CupertinoCard(
      color: _brandTint.resolveFrom(context),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('현재 진행 상황', style: _sectionTitleStyle(context)),
            const SizedBox(height: 12),
            _CupertinoProgressBar(
              value: progress,
              semanticLabel: '전체 업무 진행률',
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _SummaryMetric(
                    icon: CupertinoIcons.play_circle,
                    label: '진행',
                    value: '$activeCount개',
                  ),
                ),
                const _MetricDivider(),
                Expanded(
                  child: _SummaryMetric(
                    icon: CupertinoIcons.pause_circle,
                    label: '대기',
                    value: '$waitingCount개',
                  ),
                ),
                const _MetricDivider(),
                Expanded(
                  child: _SummaryMetric(
                    icon: CupertinoIcons.checkmark_circle,
                    label: '완료',
                    value: '$completedCount개',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final primary = _brandColor.resolveFrom(context);

    return Column(
      children: [
        Icon(icon, size: 19, color: primary),
        const SizedBox(height: 6),
        Text(
          value,
          textAlign: TextAlign.center,
          style: _bodyStyle(context).copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          textAlign: TextAlign.center,
          style: _captionStyle(context),
        ),
      ],
    );
  }
}

class _MetricDivider extends StatelessWidget {
  const _MetricDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 0.5,
      height: 54,
      color: _separatorColor(context),
    );
  }
}

class RunCard extends StatelessWidget {
  const RunCard({
    super.key,
    required this.run,
    required this.onToggle,
    required this.onAddAttachments,
    required this.onRemoveAttachment,
    this.onEditDetails,
    this.onDelete,
    this.onToggleWaiting,
    this.onAddTroubleshooting,
  });

  final WorkRun run;
  final Future<void> Function(int index, bool value) onToggle;
  final Future<void> Function() onAddAttachments;
  final Future<void> Function(WorkAttachment attachment) onRemoveAttachment;
  final Future<void> Function()? onEditDetails;
  final VoidCallback? onDelete;
  final VoidCallback? onToggleWaiting;
  final Future<void> Function(TroubleshootingStage stage, String text)?
      onAddTroubleshooting;

  @override
  Widget build(BuildContext context) {
    final nextUncheckedIndex = run.nextUncheckedIndex;
    final metadata = [
      if (run.ticketId.isNotEmpty) '티켓 ${run.ticketId}',
      if (run.requester.isNotEmpty) '요청자 ${run.requester}',
      if (run.asset.isNotEmpty) '장비 ${run.asset}',
    ];

    return _CupertinoCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${run.statusLabel} · 우선순위 ${run.priority.label}',
                        style: _captionStyle(context).copyWith(
                          color: run.priority == RunPriority.urgent &&
                                  !run.isDone
                              ? _resolved(
                                  const CupertinoDynamicColor.withBrightness(
                                    color: Color(0xFFC62828),
                                    darkColor: Color(0xFFFF453A),
                                  ),
                                  context,
                                )
                              : _secondaryLabelColor(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(run.title, style: _sectionTitleStyle(context)),
                      const SizedBox(height: 4),
                      Text(
                        '템플릿: ${run.templateTitle}',
                        style: _captionStyle(context),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _formatRunTimes(run),
                        style: _captionStyle(context),
                      ),
                    ],
                  ),
                ),
                if (onEditDetails != null)
                  _CupertinoIconAction(
                    key: ValueKey('edit_run_${run.id}'),
                    label: '업무 정보 수정',
                    icon: CupertinoIcons.pencil,
                    onPressed: onEditDetails,
                  ),
                _CupertinoIconAction(
                  key: ValueKey('run_actions_${run.id}'),
                  label: '업무 작업',
                  icon: CupertinoIcons.ellipsis,
                  onPressed: () => _showActions(context),
                ),
              ],
            ),
            if (metadata.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(metadata.join(' · '), style: _bodyStyle(context)),
            ],
            const SizedBox(height: 12),
            _CupertinoProgressBar(
              value: run.progress,
              semanticLabel: '${run.title} 진행률',
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    '${run.completedCount}/${run.steps.length} 완료',
                    style: _captionStyle(context),
                  ),
                  if (!run.isDone)
                    Text(
                      '남은 항목 ${run.remainingCount}개',
                      style: _captionStyle(context),
                    ),
                ],
              ),
            ),
            if (run.note.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _secondarySurfaceColor(context),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(run.note, style: _bodyStyle(context)),
              ),
            ],
            if (nextUncheckedIndex != null && !run.isWaiting) ...[
              const SizedBox(height: 12),
              NextStepPanel(
                step: run.steps[nextUncheckedIndex],
                onComplete: () => onToggle(nextUncheckedIndex, true),
              ),
            ],
            const SizedBox(height: 12),
            if (onAddTroubleshooting case final onAdd?) ...[
              TroubleshootingSection(
                key: ValueKey('troubleshooting_${run.id}'),
                run: run,
                onAdd: onAdd,
              ),
              const SizedBox(height: 12),
            ],
            AttachmentsSection(
              attachments: run.attachments,
              onAdd: onAddAttachments,
              onRemove: onRemoveAttachment,
            ),
            const SizedBox(height: 12),
            _CupertinoDivider(color: _separatorColor(context)),
            for (var index = 0; index < run.steps.length; index++)
              _ChecklistRow(
                key: ValueKey('checklist_${run.id}_$index'),
                label: run.steps[index],
                value: run.checked[index],
                onChanged: (value) => onToggle(index, value),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showActions(BuildContext context) async {
    final action = await showCupertinoModalPopup<_RunAction>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(run.title),
        actions: [
          if (onToggleWaiting != null)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.of(context).pop(_RunAction.waiting),
              child: Text(run.isWaiting ? '진행 재개' : '대기로 전환'),
            ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.of(context).pop(_RunAction.copy),
            child: const Text('인수인계 내용 복사'),
          ),
          if (onDelete != null)
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () => Navigator.of(context).pop(_RunAction.delete),
              child: const Text('업무 삭제'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case _RunAction.waiting:
        onToggleWaiting?.call();
      case _RunAction.delete:
        onDelete?.call();
      case _RunAction.copy:
        await _copyHandoff(context);
      case null:
        break;
    }
  }

  Future<void> _copyHandoff(BuildContext context) async {
    final summary = [
      run.title,
      if (run.ticketId.isNotEmpty) '티켓 ${run.ticketId}',
      if (run.requester.isNotEmpty) '요청자 ${run.requester}',
      if (run.asset.isNotEmpty) '장비 ${run.asset}',
      '${run.statusLabel} · 우선순위 ${run.priority.label}',
      _formatRunTimes(run),
      '${run.completedCount}/${run.steps.length} 완료',
      '',
      for (var index = 0; index < run.steps.length; index++)
        '${run.checked[index] ? '[x]' : '[ ]'} ${run.steps[index]}',
      if (run.note.isNotEmpty) ...['', '메모', run.note],
      if (run.troubleshooting.isNotEmpty) ...[
        '',
        '장애 처리 기록',
        for (final entry in run.troubleshooting)
          '${_formatDateTime(entry.at.toLocal())} · ${entry.stage.label} · ${entry.text}',
      ],
      if (run.attachments.isNotEmpty) ...[
        '',
        '첨부파일',
        ...run.attachments.map((attachment) => attachment.name),
      ],
    ].join('\n');
    try {
      await Clipboard.setData(ClipboardData(text: summary));
      if (context.mounted) _showNotice(context, '인수인계 내용을 복사했습니다.');
    } on Object {
      if (context.mounted) _showError(context, '인수인계 내용을 복사하지 못했습니다.');
    }
  }
}

Widget _formPrefixLabel(String label, {double width = 74}) {
  return SizedBox(
    width: width,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(label, maxLines: 1, softWrap: false),
    ),
  );
}

enum _RunAction { waiting, copy, delete }

class _ChecklistRow extends StatelessWidget {
  const _ChecklistRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      checked: value,
      label: label,
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(vertical: 6),
        minimumSize: const Size.square(48),
        alignment: Alignment.centerLeft,
        onPressed: () => onChanged(!value),
        child: ExcludeSemantics(
          child: Row(
            children: [
              IgnorePointer(
                child: CupertinoCheckbox(
                  value: value,
                  activeColor: _brandColor.resolveFrom(context),
                  checkColor: _brandContrastingColor.resolveFrom(context),
                  onChanged: (_) {},
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: _bodyStyle(context).copyWith(
                    color: value
                        ? _secondaryLabelColor(context)
                        : _labelColor(context),
                    decoration: value ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AttachmentsSection extends StatelessWidget {
  const AttachmentsSection({
    super.key,
    required this.attachments,
    required this.onAdd,
    required this.onRemove,
  });

  final List<WorkAttachment> attachments;
  final Future<void> Function() onAdd;
  final Future<void> Function(WorkAttachment attachment) onRemove;

  @override
  Widget build(BuildContext context) {
    final canAdd = attachments.length < HanassikStore.maxAttachmentsPerRun;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '첨부파일 ${attachments.length}/${HanassikStore.maxAttachmentsPerRun}',
                style: _subheadlineStyle(context),
              ),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              minimumSize: const Size.square(48),
              onPressed: canAdd ? onAdd : null,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.paperclip, size: 18),
                  SizedBox(width: 5),
                  Text('첨부'),
                ],
              ),
            ),
          ],
        ),
        if (attachments.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final attachment in attachments)
                AttachmentTile(
                  key: ValueKey('attachment_${attachment.id}'),
                  attachment: attachment,
                  onRemove: () => onRemove(attachment),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class AttachmentTile extends StatefulWidget {
  const AttachmentTile({
    super.key,
    required this.attachment,
    required this.onRemove,
  });

  final WorkAttachment attachment;
  final Future<void> Function() onRemove;

  @override
  State<AttachmentTile> createState() => _AttachmentTileState();
}

class _AttachmentTileState extends State<AttachmentTile> {
  static final List<Future<void> Function()> _pendingDecodes = [];
  static bool _isDecoding = false;
  ui.Image? _preview;
  int _generation = 0;
  Future<void> Function()? _queuedDecode;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  @override
  void didUpdateWidget(AttachmentTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachment.id != widget.attachment.id ||
        oldWidget.attachment.dataBase64 != widget.attachment.dataBase64 ||
        oldWidget.attachment.mimeType != widget.attachment.mimeType) {
      _cancelQueuedDecode();
      _preview?.dispose();
      _preview = null;
      _loadPreview();
    }
  }

  void _cancelQueuedDecode() {
    final queued = _queuedDecode;
    if (queued != null) {
      _pendingDecodes.remove(queued);
      _queuedDecode = null;
    }
  }

  static Future<void> _drainDecodeQueue() async {
    if (_isDecoding) {
      return;
    }
    _isDecoding = true;
    try {
      while (_pendingDecodes.isNotEmpty) {
        final task = _pendingDecodes.removeAt(0);
        try {
          await task();
        } catch (_) {
          // Keep draining remaining previews if one fails unexpectedly.
        }
      }
    } finally {
      _isDecoding = false;
    }
  }

  void _loadPreview() {
    _cancelQueuedDecode();
    final generation = ++_generation;
    if (!widget.attachment.isImage) {
      return;
    }
    final attachment = widget.attachment;
    late final Future<void> Function() task;
    task = () async {
      if (_queuedDecode == task) {
        _queuedDecode = null;
      }
      if (!mounted || generation != _generation) {
        return;
      }
      ui.ImmutableBuffer? buffer;
      ui.ImageDescriptor? descriptor;
      ui.Codec? codec;
      try {
        final bytes =
            HanassikStore.tryDecodeAttachmentBase64(attachment.dataBase64);
        if (bytes == null) {
          return;
        }
        final inspection = HanassikStore.inspectImageBytes(bytes);
        if (!inspection.isValid) {
          return;
        }
        buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
        descriptor = await ui.ImageDescriptor.encoded(buffer);
        final width = kIsWeb ? inspection.displayWidth : descriptor.width;
        final height = kIsWeb ? inspection.displayHeight : descriptor.height;
        if (width <= 0 ||
            height <= 0 ||
            width > HanassikStore.maxImageDimension ||
            height > HanassikStore.maxImageDimension ||
            width * height > HanassikStore.maxImagePixels) {
          return;
        }
        final target = computePreviewTargetDimensions(width, height);
        codec = await descriptor.instantiateCodec(
          targetWidth: target.targetWidth,
          targetHeight: target.targetHeight,
        );
        final frameCount = math.max(1, codec.frameCount);
        if (frameCount > HanassikStore.maxImageFrames ||
            width * height * frameCount > HanassikStore.maxImagePixels) {
          return;
        }
        final image = (await codec.getNextFrame()).image;
        if (!mounted ||
            generation != _generation ||
            !isDecodedPreviewWithinBounds(image.width, image.height)) {
          image.dispose();
        } else {
          setState(() => _preview = image);
        }
      } catch (_) {
        // Leave the attachment removable if its preview cannot be decoded.
      } finally {
        codec?.dispose();
        descriptor?.dispose();
        buffer?.dispose();
      }
    };
    _queuedDecode = task;
    _pendingDecodes.add(task);
    _drainDecodeQueue();
  }

  Future<void> _saveAttachment(BuildContext context) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    final attachment = widget.attachment;
    try {
      final bytes = HanassikStore.tryDecodeAttachmentBase64(
        attachment.dataBase64,
      );
      if (bytes == null || bytes.isEmpty) {
        throw const FormatException('첨부파일 데이터가 손상되었습니다.');
      }
      final safeName = sanitizeAttachmentFileName(
            attachment.name,
            maxLength: HanassikStore.maxAttachmentNameLength,
          ) ??
          'attachment';
      final savedUri = await _runSerializedPickerOperation(
        () => FilePicker.saveFile(
          fileName: safeName,
          bytes: bytes,
          mimeType: attachment.mimeType ?? 'application/octet-stream',
        ),
      );
      if (savedUri != null && context.mounted) {
        _showNotice(context, '첨부파일을 저장했습니다.');
      }
    } on Object {
      if (context.mounted) {
        _showError(context, '첨부파일을 저장하지 못했습니다.');
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      } else {
        _isSaving = false;
      }
    }
  }

  @override
  void dispose() {
    _cancelQueuedDecode();
    _generation++;
    _preview?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final attachment = widget.attachment;
    final preview = SizedBox(
      height: 86,
      width: double.infinity,
      child: _preview != null
          ? RawImage(image: _preview, fit: BoxFit.cover)
          : ColoredBox(
              color: _secondarySurfaceColor(context),
              child: Center(
                child: Icon(
                  attachment.isImage
                      ? CupertinoIcons.photo
                      : CupertinoIcons.doc,
                  size: 30,
                ),
              ),
            ),
    );
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final tileWidth = textScale > 1.3 ? 210.0 : 140.0;
    return Semantics(
      container: true,
      label: '첨부파일 ${attachment.name}',
      child: Container(
        width: tileWidth,
        decoration: BoxDecoration(
          color: _surfaceColor(context),
          border: Border.all(color: _separatorColor(context), width: 0.5),
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
              Semantics(
                label: '첨부파일 ${attachment.name} 저장',
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  borderRadius: BorderRadius.zero,
                  onPressed: _isSaving ? null : () => _saveAttachment(context),
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      preview,
                      Container(
                        margin: const EdgeInsets.all(6),
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: _surfaceColor(context),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: _isSaving
                            ? CupertinoActivityIndicator(
                                radius: 8,
                                color:
                                    CupertinoColors.label.resolveFrom(context),
                              )
                            : const Icon(
                                CupertinoIcons.arrow_down_to_line,
                                size: 17,
                              ),
                      ),
                    ],
                  ),
                ),
              )
            else
              preview,
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 5, 2, 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      attachment.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _captionStyle(context),
                    ),
                  ),
                  _CupertinoIconAction(
                    key: ValueKey('remove_attachment_${attachment.id}'),
                    label: '첨부파일 삭제',
                    icon: CupertinoIcons.clear_circled_solid,
                    iconSize: 18,
                    onPressed: widget.onRemove,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NextStepPanel extends StatelessWidget {
  const NextStepPanel({
    super.key,
    required this.step,
    required this.onComplete,
  });

  final String step;
  final Future<void> Function() onComplete;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: _brandTint.resolveFrom(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                CupertinoIcons.flag,
                size: 18,
                color: _brandColor.resolveFrom(context),
              ),
              const SizedBox(width: 7),
              Text('다음 할 일', style: _subheadlineStyle(context)),
            ],
          ),
          const SizedBox(height: 7),
          Text(step, style: _bodyStyle(context)),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: CupertinoButton.filled(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              minimumSize: const Size.square(48),
              onPressed: onComplete,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.checkmark_alt, size: 18),
                  SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '다음 항목 완료',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TemplatesView extends StatelessWidget {
  const TemplatesView({
    super.key,
    required this.store,
    required this.onRunStarted,
  });

  final HanassikStore store;
  final VoidCallback onRunStarted;

  @override
  Widget build(BuildContext context) {
    final showCatalog = store.hasMissingHelpdeskTemplates;
    if (store.templates.isEmpty) {
      return EmptyState(
        icon: CupertinoIcons.square_list,
        title: '저장된 템플릿이 없습니다',
        message: '반복되는 업무 순서를 템플릿으로 먼저 저장하세요.',
        actionLabel: '헬프데스크 템플릿 추가',
        onAction: () => _addCatalog(context),
      );
    }

    return ListView.builder(
      key: const PageStorageKey('templates_view'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: store.templates.length + (showCatalog ? 1 : 0),
      itemBuilder: (context, index) {
        if (showCatalog && index == 0) {
          return CupertinoButton(
            minimumSize: const Size.square(48),
            onPressed: () => _addCatalog(context),
            child: const Text('헬프데스크 템플릿 추가'),
          );
        }
        final template = store.templates[index - (showCatalog ? 1 : 0)];

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Dismissible(
            key: ValueKey('dismiss_template_${template.id}'),
            direction: DismissDirection.endToStart,
            background: const _DeleteBackground(),
            confirmDismiss: (_) async {
              final confirmed = await _confirmDelete(
                context,
                title: '템플릿 삭제',
                message: '"${template.title}" 템플릿을 삭제할까요?',
              );
              if (!confirmed || !context.mounted) return false;
              try {
                await store.deleteTemplate(template.id);
              } on Object {
                if (context.mounted) {
                  _showError(context, '템플릿을 삭제하지 못했습니다.');
                }
              }
              return false;
            },
            child: _CupertinoCard(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            template.title,
                            style: _sectionTitleStyle(context),
                          ),
                        ),
                        _CupertinoIconAction(
                          key: ValueKey('edit_template_${template.id}'),
                          label: '수정',
                          icon: CupertinoIcons.pencil,
                          onPressed: () => _editTemplate(context, template),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (var stepIndex = 0;
                        stepIndex < template.steps.length;
                        stepIndex++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: Text(
                          '${stepIndex + 1}. ${template.steps[stepIndex]}',
                          style: _bodyStyle(context),
                        ),
                      ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoButton.filled(
                        minimumSize: const Size.square(48),
                        onPressed: () => _startRun(context, template),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(CupertinoIcons.play_arrow, size: 18),
                            SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                '이 템플릿으로 시작',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _addCatalog(BuildContext context) async {
    try {
      final count = await store.addHelpdeskTemplates();
      if (count > 0 && context.mounted) {
        _showNotice(context, '헬프데스크 템플릿 $count개를 추가했습니다.');
      }
    } on HanassikCapacityException catch (error) {
      if (context.mounted) _showError(context, error.message);
    } on Object {
      if (context.mounted) _showError(context, '템플릿을 추가하지 못했습니다.');
    }
  }

  Future<void> _startRun(BuildContext context, WorkTemplate template) async {
    final startedRun = await _showCupertinoSheet<_RunDetailsResult>(
      context,
      StartRunSheet(store: store, template: template),
    );
    if (startedRun == null || !context.mounted) {
      return;
    }

    onRunStarted();
    _showNotice(context, '"${startedRun.title}" 업무를 시작했습니다.');
  }

  Future<void> _editTemplate(
    BuildContext context,
    WorkTemplate template,
  ) async {
    await _showCupertinoSheet<void>(
      context,
      AddTemplateSheet(store: store, template: template),
    );
  }
}

class StartRunSheet extends StatelessWidget {
  const StartRunSheet({
    super.key,
    required this.store,
    required this.template,
    this.staffId,
    this.assetId,
  });

  final HanassikStore store;
  final WorkTemplate template;
  final String? staffId;
  final String? assetId;

  @override
  Widget build(BuildContext context) {
    return _RunDetailsSheet(
      store: store,
      title: '진행 업무 시작',
      initialTitle: template.title,
      initialNote: '',
      initialStaffId: staffId,
      initialAssetId: assetId,
      initialRequester: store.staffById(staffId)?.name ?? '',
      initialAsset: store.assetById(assetId)?.tag ?? '',
      actionLabel: '시작',
      savingLabel: '시작 중...',
      actionIcon: CupertinoIcons.play_arrow,
      errorMessage: '진행 업무를 시작하지 못했습니다.',
      onSave: (details) => store.startRun(
        template,
        title: details.title,
        note: details.note,
        ticketId: details.ticketId,
        requester: details.requester,
        asset: details.asset,
        staffId: details.staffId,
        assetId: details.assetId,
        priority: details.priority,
      ),
    );
  }
}

class EditRunDetailsSheet extends StatelessWidget {
  const EditRunDetailsSheet({
    super.key,
    required this.store,
    required this.run,
  });

  final HanassikStore store;
  final WorkRun run;

  @override
  Widget build(BuildContext context) {
    return _RunDetailsSheet(
      store: store,
      title: '진행 업무 수정',
      initialTitle: run.title,
      initialNote: run.note,
      initialTicketId: run.ticketId,
      initialRequester: run.requester,
      initialAsset: run.asset,
      initialStaffId: run.staffId,
      initialAssetId: run.assetId,
      initialPriority: run.priority,
      actionLabel: '저장',
      savingLabel: '저장 중...',
      actionIcon: CupertinoIcons.checkmark_alt,
      errorMessage: '업무 정보를 수정하지 못했습니다.',
      onSave: (details) => store.updateRunDetails(
        run.id,
        title: details.title,
        note: details.note,
        ticketId: details.ticketId,
        requester: details.requester,
        asset: details.asset,
        staffId: details.staffId,
        assetId: details.assetId,
        clearStaffLink: details.staffId == null,
        clearAssetLink: details.assetId == null,
        priority: details.priority,
      ),
    );
  }
}

class _RunDetailsSheet extends StatefulWidget {
  const _RunDetailsSheet({
    required this.title,
    required this.store,
    required this.initialTitle,
    required this.initialNote,
    this.initialTicketId = '',
    this.initialRequester = '',
    this.initialAsset = '',
    this.initialStaffId,
    this.initialAssetId,
    this.initialPriority = RunPriority.normal,
    required this.actionLabel,
    required this.savingLabel,
    required this.actionIcon,
    required this.errorMessage,
    required this.onSave,
  });

  final String title;
  final HanassikStore store;
  final String initialTitle;
  final String initialNote;
  final String initialTicketId;
  final String initialRequester;
  final String initialAsset;
  final String? initialStaffId;
  final String? initialAssetId;
  final RunPriority initialPriority;
  final String actionLabel;
  final String savingLabel;
  final IconData actionIcon;
  final String errorMessage;
  final Future<bool> Function(_RunDetailsResult details) onSave;

  @override
  State<_RunDetailsSheet> createState() => _RunDetailsSheetState();
}

class _RunDetailsSheetState extends State<_RunDetailsSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _noteController;
  final _scrollController = ScrollController();
  late final TextEditingController _ticketController;
  late final TextEditingController _requesterController;
  late final TextEditingController _assetController;
  late RunPriority _priority;
  String? _staffId;
  String? _assetId;
  bool _isSaving = false;
  bool _didSave = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.initialTitle);
    _noteController = TextEditingController(text: widget.initialNote);
    _ticketController = TextEditingController(text: widget.initialTicketId);
    _requesterController = TextEditingController(text: widget.initialRequester);
    _assetController = TextEditingController(text: widget.initialAsset);
    _priority = widget.initialPriority;
    _staffId = widget.initialStaffId;
    _assetId = widget.initialAssetId;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _titleController.dispose();
    _noteController.dispose();
    _ticketController.dispose();
    _requesterController.dispose();
    _assetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final staffChoices = {
      for (final person in widget.store.staff)
        person.id: '${person.name} · ${person.code}',
    };
    final assetChoices = {
      for (final asset in widget.store.assets)
        asset.id: '${asset.name} · ${asset.tag}',
    };
    return PopScope(
      canPop: !_isSaving,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: _formKey,
          child: ListView(
            controller: _scrollController,
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            children: [
              _SheetHeader(title: widget.title, canDismiss: !_isSaving),
              const SizedBox(height: 12),
              CupertinoFormSection.insetGrouped(
                margin: EdgeInsets.zero,
                backgroundColor: const Color(0x00000000),
                children: [
                  CupertinoTextFormFieldRow(
                    key: const Key('run_title_field'),
                    prefix: _formPrefixLabel('업무 제목'),
                    controller: _titleController,
                    enabled: !_isSaving,
                    placeholder: '제목 입력',
                    maxLength: HanassikStore.maxTitleLength,
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      final text = HanassikStore.trySanitizeText(
                        value ?? '',
                        maxLength: HanassikStore.maxTitleLength,
                      );
                      if (text == null) {
                        return '업무 제목은 ${HanassikStore.maxTitleLength}자까지 입력할 수 있습니다.';
                      }
                      if (text.isEmpty) {
                        return '업무 제목을 입력하세요.';
                      }
                      return null;
                    },
                  ),
                  _metadataField('run_ticket_field', '티켓 번호', _ticketController,
                      HanassikStore.maxTicketIdLength),
                  _metadataField('run_requester_field', '요청자',
                      _requesterController, HanassikStore.maxRequesterLength),
                  _metadataField('run_asset_field', '장비', _assetController,
                      HanassikStore.maxAssetLength),
                  if (staffChoices.isNotEmpty)
                    _linkField('직원 연결', _staffId, staffChoices, (id) {
                      _staffId = id;
                      final person =
                          id == null ? null : widget.store.staffById(id);
                      if (person != null) {
                        _requesterController.text = person.name;
                      }
                    }),
                  if (assetChoices.isNotEmpty)
                    _linkField('자산 연결', _assetId, assetChoices, (id) {
                      _assetId = id;
                      final equipment =
                          id == null ? null : widget.store.assetById(id);
                      if (equipment != null) {
                        _assetController.text = equipment.tag;
                      }
                    }),
                  CupertinoFormRow(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('우선순위'),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: CupertinoSlidingSegmentedControl<RunPriority>(
                            key: const Key('run_priority_control'),
                            groupValue: _priority,
                            children: {
                              for (final priority in RunPriority.values)
                                priority: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(minHeight: 48),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 6,
                                    ),
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          priority.label,
                                          maxLines: 1,
                                          softWrap: false,
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            },
                            onValueChanged: (priority) {
                              if (!_isSaving && priority != null) {
                                setState(() => _priority = priority);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  CupertinoTextFormFieldRow(
                    key: const Key('run_note_field'),
                    prefix: _formPrefixLabel('메모'),
                    controller: _noteController,
                    enabled: !_isSaving,
                    placeholder: '조치 내용, 대기 사유 또는 인수인계 메모',
                    maxLength: HanassikStore.maxRunNoteLength,
                    maxLines: 5,
                    minLines: 3,
                    textInputAction: TextInputAction.newline,
                    validator: (value) {
                      if (HanassikStore.trySanitizeText(
                            value ?? '',
                            maxLength: HanassikStore.maxRunNoteLength,
                            allowNewlines: true,
                          ) ==
                          null) {
                        return '메모는 ${HanassikStore.maxRunNoteLength}자까지 입력할 수 있습니다.';
                      }
                      return null;
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              CupertinoButton.filled(
                key: const Key('save_run_details_button'),
                minimumSize: const Size.square(48),
                onPressed: _isSaving ? null : _save,
                child: _isSaving
                    ? Semantics(
                        label: widget.savingLabel,
                        child: CupertinoActivityIndicator(
                          color: CupertinoColors.label.resolveFrom(context),
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(widget.actionIcon, size: 18),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              widget.actionLabel,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
              ),
              if (_isSaving)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    widget.savingLabel,
                    textAlign: TextAlign.center,
                    style: _captionStyle(context),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metadataField(
    String key,
    String label,
    TextEditingController controller,
    int maxLength,
  ) {
    return CupertinoTextFormFieldRow(
      key: Key(key),
      prefix: _formPrefixLabel(label),
      controller: controller,
      enabled: !_isSaving,
      placeholder: '선택 사항',
      maxLength: maxLength,
      textInputAction: TextInputAction.next,
      validator: (value) {
        final text = HanassikStore.trySanitizeText(
          value ?? '',
          maxLength: maxLength,
        );
        if (text == null) {
          return '$label는 $maxLength자까지 입력할 수 있습니다.';
        }
        return null;
      },
    );
  }

  Widget _linkField(
    String title,
    String? linkedId,
    Map<String, String> choices,
    ValueChanged<String?> update,
  ) {
    return CupertinoFormRow(
      prefix: _formPrefixLabel(title),
      child: CupertinoButton(
        key: ValueKey(title),
        minimumSize: const Size.square(48),
        padding: EdgeInsets.zero,
        onPressed: _isSaving
            ? null
            : () async {
                FocusScope.of(context).unfocus();
                final selected = await Navigator.of(context)
                    .push<({String? id})>(CupertinoPageRoute(
                  builder: (context) => _WorkLinkScreen(
                    title: title,
                    choices: choices,
                    linkedId: linkedId,
                  ),
                ));
                if (mounted && selected != null) {
                  setState(() => update(selected.id));
                }
              },
        child: Text(choices[linkedId] ?? '선택', overflow: TextOverflow.ellipsis),
      ),
    );
  }

  Future<void> _save() async {
    if (_isSaving) {
      return;
    }
    if (!_formKey.currentState!.validate()) {
      if (_scrollController.hasClients && _scrollController.offset > 0) {
        _scrollController.jumpTo(0);
      }
      return;
    }

    setState(() => _isSaving = true);

    final details = _RunDetailsResult(
      title: HanassikStore.sanitizeSingleLineText(
        _titleController.text,
        maxLength: HanassikStore.maxTitleLength,
      ),
      note: _noteController.text.trim(),
      ticketId: HanassikStore.sanitizeSingleLineText(
        _ticketController.text,
        maxLength: HanassikStore.maxTicketIdLength,
      ),
      requester: HanassikStore.sanitizeSingleLineText(
        _requesterController.text,
        maxLength: HanassikStore.maxRequesterLength,
      ),
      asset: HanassikStore.sanitizeSingleLineText(
        _assetController.text,
        maxLength: HanassikStore.maxAssetLength,
      ),
      staffId: _staffId,
      assetId: _assetId,
      priority: _priority,
    );
    try {
      final saved = await widget.onSave(details);
      if (!mounted) {
        return;
      }
      if (saved) {
        _didSave = true;
        final route = ModalRoute.of(context);
        if (route != null && route.isCurrent) {
          Navigator.of(context).pop(details);
        }
      } else {
        _showError(context, widget.errorMessage);
      }
    } on HanassikCapacityException catch (error) {
      if (mounted) _showError(context, error.message);
    } on OperationsException catch (error) {
      if (mounted) _showError(context, error.message);
    } on Object {
      if (mounted) {
        _showError(context, widget.errorMessage);
      }
    } finally {
      if (mounted && !_didSave) {
        setState(() => _isSaving = false);
      }
    }
  }
}

class _RunDetailsResult {
  const _RunDetailsResult({
    required this.title,
    required this.note,
    required this.ticketId,
    required this.requester,
    required this.asset,
    required this.staffId,
    required this.assetId,
    required this.priority,
  });

  final String title;
  final String note;
  final String ticketId;
  final String requester;
  final String asset;
  final String? staffId;
  final String? assetId;
  final RunPriority priority;
}

class _WorkLinkScreen extends StatefulWidget {
  const _WorkLinkScreen({
    required this.title,
    required this.choices,
    required this.linkedId,
  });

  final String title;
  final Map<String, String> choices;
  final String? linkedId;

  @override
  State<_WorkLinkScreen> createState() => _WorkLinkScreenState();
}

class _WorkLinkScreenState extends State<_WorkLinkScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final choices = widget.choices.entries
        .where((entry) => entry.value.toLowerCase().contains(_query))
        .toList();
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(middle: Text(widget.title)),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: CupertinoSearchTextField(
                  placeholder: '이름 또는 번호 검색',
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                ),
              ),
            ),
            if (widget.linkedId != null)
              CupertinoButton(
                minimumSize: const Size.square(48),
                onPressed: () => Navigator.of(context).pop((id: null)),
                child: const Text('연결 해제'),
              ),
            Expanded(
              child: choices.isEmpty
                  ? const Center(child: Text('검색 결과가 없습니다'))
                  : ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: choices.length,
                      itemBuilder: (context, index) {
                        final choice = choices[index];
                        return SizedBox(
                          width: double.infinity,
                          child: CupertinoButton(
                            minimumSize: const Size.square(48),
                            alignment: Alignment.centerLeft,
                            onPressed: () =>
                                Navigator.of(context).pop((id: choice.key)),
                            child: Text(choice.value),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class AddTemplateSheet extends StatefulWidget {
  const AddTemplateSheet({
    super.key,
    required this.store,
    this.template,
  });

  final HanassikStore store;
  final WorkTemplate? template;

  @override
  State<AddTemplateSheet> createState() => _AddTemplateSheetState();
}

class _AddTemplateSheetState extends State<AddTemplateSheet> {
  final _formKey = GlobalKey<FormState>();
  final ScrollController _scrollController = ScrollController();
  late final TextEditingController _titleController;
  late final List<TextEditingController> _stepControllers;
  final List<TextEditingController> _pendingDisposeControllers = [];
  bool _isSaving = false;
  bool _didSave = false;
  String? _stepsError;

  bool get _isEditing => widget.template != null;

  @override
  void initState() {
    super.initState();
    final template = widget.template;
    _titleController = TextEditingController(text: template?.title ?? '');
    _stepControllers = [
      for (final step in template?.steps ?? const <String>[])
        TextEditingController(text: step),
    ];

    if (_stepControllers.isEmpty) {
      _stepControllers.addAll([
        TextEditingController(),
        TextEditingController(),
        TextEditingController(),
      ]);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _titleController.dispose();
    for (final controller in _stepControllers) {
      controller.dispose();
    }
    for (final controller in _pendingDisposeControllers) {
      controller.dispose();
    }
    _pendingDisposeControllers.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isSaving,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: _formKey,
          child: CustomScrollView(
            controller: _scrollController,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SheetHeader(
                        title: _isEditing ? '업무 템플릿 수정' : '업무 템플릿 만들기',
                        canDismiss: !_isSaving,
                      ),
                      const SizedBox(height: 12),
                      CupertinoFormSection.insetGrouped(
                        margin: EdgeInsets.zero,
                        backgroundColor: const Color(0x00000000),
                        children: [
                          CupertinoTextFormFieldRow(
                            key: const Key('template_title_field'),
                            prefix: _formPrefixLabel('템플릿 이름', width: 94),
                            controller: _titleController,
                            enabled: !_isSaving,
                            placeholder: '이름 입력',
                            maxLength: HanassikStore.maxTitleLength,
                            textInputAction: TextInputAction.next,
                            validator: (value) {
                              final text = HanassikStore.trySanitizeText(
                                value ?? '',
                                maxLength: HanassikStore.maxTitleLength,
                              );
                              if (text == null) {
                                return '템플릿 이름은 ${HanassikStore.maxTitleLength}자까지 입력할 수 있습니다.';
                              }
                              if (text.isEmpty) {
                                return '템플릿 이름을 입력하세요.';
                              }
                              return null;
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Text('체크 항목', style: _sectionTitleStyle(context)),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverReorderableList(
                  itemCount: _stepControllers.length,
                  // Keep onReorder for Flutter 3.41 compatibility while CI runs 3.50.
                  // ignore: deprecated_member_use
                  onReorder: (oldIndex, newIndex) {
                    if (_isSaving) {
                      return;
                    }
                    setState(() {
                      if (oldIndex < newIndex) {
                        newIndex -= 1;
                      }
                      final item = _stepControllers.removeAt(oldIndex);
                      _stepControllers.insert(newIndex, item);
                    });
                  },
                  proxyDecorator: (child, index, animation) => AnimatedBuilder(
                    animation: animation,
                    builder: (context, child) => Transform.scale(
                      scale: 1.0 + 0.02 * animation.value,
                      child: child,
                    ),
                    child: child,
                  ),
                  itemBuilder: (context, index) {
                    final controller = _stepControllers[index];
                    return Padding(
                      key: ObjectKey(controller),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _CupertinoCard(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            ReorderableDragStartListener(
                              index: index,
                              enabled: !_isSaving,
                              child: Semantics(
                                label: '체크 항목 ${index + 1} 순서 이동',
                                child: const SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: Center(
                                    child: Icon(
                                      CupertinoIcons.bars,
                                      color: CupertinoColors.systemGrey,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: CupertinoTextFormFieldRow(
                                prefix: Text('${index + 1}.'),
                                controller: controller,
                                enabled: !_isSaving,
                                placeholder: '체크 항목 ${index + 1}',
                                maxLength: HanassikStore.maxStepLength,
                                onChanged: (_) => _clearStepsErrorIfNeeded(),
                                textInputAction:
                                    index == _stepControllers.length - 1
                                        ? TextInputAction.done
                                        : TextInputAction.next,
                                validator: (value) {
                                  final text = HanassikStore.trySanitizeText(
                                    value ?? '',
                                    maxLength: HanassikStore.maxStepLength,
                                  );
                                  if (text == null) {
                                    return '체크 항목은 ${HanassikStore.maxStepLength}자까지 입력할 수 있습니다.';
                                  }
                                  return null;
                                },
                              ),
                            ),
                            if (_stepControllers.length > 1)
                              _CupertinoIconAction(
                                key: ValueKey('remove_template_step_$index'),
                                label: '항목 삭제',
                                icon: CupertinoIcons.minus_circle,
                                iconColor: CupertinoColors.systemRed,
                                onPressed:
                                    _isSaving || _stepControllers.length <= 1
                                        ? null
                                        : () => _removeStep(index),
                              ),
                            const SizedBox(width: 4),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_stepsError != null)
                        Semantics(
                          liveRegion: true,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              _stepsError!,
                              style: _bodyStyle(context).copyWith(
                                color: _resolved(
                                  const CupertinoDynamicColor.withBrightness(
                                    color: Color(0xFFC62828),
                                    darkColor: Color(0xFFFF453A),
                                  ),
                                  context,
                                ),
                              ),
                            ),
                          ),
                        ),
                      CupertinoButton(
                        key: const Key('add_template_step_button'),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        minimumSize: const Size.square(48),
                        onPressed: _isSaving ||
                                _stepControllers.length >=
                                    HanassikStore.maxStepsPerTemplate
                            ? null
                            : _addStep,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(CupertinoIcons.add_circled, size: 19),
                            SizedBox(width: 6),
                            Text('항목 추가'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: CupertinoButton.filled(
                          key: const Key('save_template_button'),
                          minimumSize: const Size.square(48),
                          onPressed: _isSaving ? null : _save,
                          child: _isSaving
                              ? Semantics(
                                  label: _isEditing ? '수정 중' : '저장 중',
                                  child: CupertinoActivityIndicator(
                                    color: CupertinoColors.label
                                        .resolveFrom(context),
                                  ),
                                )
                              : Text(_saveButtonLabel),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_isSaving) {
      return;
    }

    final formValid = _formKey.currentState!.validate();
    final validatedTitle = HanassikStore.trySanitizeText(
      _titleController.text,
      maxLength: HanassikStore.maxTitleLength,
    );
    final isTitleInvalid = validatedTitle == null || validatedTitle.isEmpty;
    final hasOverlongStep = _stepControllers.any(
      (controller) =>
          HanassikStore.trySanitizeText(
            controller.text,
            maxLength: HanassikStore.maxStepLength,
          ) ==
          null,
    );

    if (!formValid || isTitleInvalid || hasOverlongStep) {
      if (isTitleInvalid &&
          _scrollController.hasClients &&
          _scrollController.offset > 0) {
        _scrollController.jumpTo(0);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _formKey.currentState?.validate();
          }
        });
      } else if (formValid && hasOverlongStep) {
        setState(() {
          _stepsError = '체크 항목은 ${HanassikStore.maxStepLength}자까지 입력할 수 있습니다.';
        });
      }
      return;
    }

    final title = HanassikStore.sanitizeSingleLineText(
      _titleController.text,
      maxLength: HanassikStore.maxTitleLength,
    );
    final steps = _stepControllers
        .map(
          (controller) => HanassikStore.sanitizeSingleLineText(
            controller.text,
            maxLength: HanassikStore.maxStepLength,
          ),
        )
        .where((text) => text.isNotEmpty)
        .toList();
    if (steps.isEmpty) {
      setState(() => _stepsError = '최소 1개 항목이 필요합니다.');
      return;
    }

    setState(() {
      _isSaving = true;
      _stepsError = null;
    });

    try {
      final saved = _isEditing
          ? await widget.store.updateTemplate(
              widget.template!.id,
              title,
              steps,
            )
          : await widget.store.addTemplate(title, steps);
      if (!saved) {
        throw StateError(
          _isEditing ? '템플릿 수정에 실패했습니다.' : '템플릿 저장에 실패했습니다.',
        );
      }

      _didSave = true;
      if (mounted) {
        final route = ModalRoute.of(context);
        if (route != null && route.isCurrent) {
          Navigator.of(context).pop();
        }
      }
    } on HanassikCapacityException catch (error) {
      if (mounted) _showError(context, error.message);
    } on Object {
      if (mounted) {
        _showError(context, '템플릿을 저장하지 못했습니다.');
      }
    } finally {
      if (mounted && !_didSave) {
        setState(() => _isSaving = false);
      }
    }
  }

  String get _saveButtonLabel => _isEditing ? '수정' : '저장';

  void _addStep() {
    if (_isSaving ||
        _stepControllers.length >= HanassikStore.maxStepsPerTemplate) {
      return;
    }

    setState(() {
      _stepControllers.add(TextEditingController());
      _stepsError = null;
    });
  }

  void _removeStep(int index) {
    if (_isSaving ||
        _stepControllers.length == 1 ||
        index < 0 ||
        index >= _stepControllers.length) {
      return;
    }

    final controller = _stepControllers[index];
    setState(() {
      _stepControllers.removeAt(index);
      _stepsError = null;
    });
    _pendingDisposeControllers.add(controller);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pendingDisposeControllers.remove(controller)) {
        controller.dispose();
      }
    });
  }

  void _clearStepsErrorIfNeeded() {
    if (_stepsError == null) {
      return;
    }

    var hasStep = false;
    for (final controller in _stepControllers) {
      final sanitized = HanassikStore.trySanitizeText(
        controller.text,
        maxLength: HanassikStore.maxStepLength,
      );
      if (sanitized == null) {
        return;
      }
      if (sanitized.isNotEmpty) {
        hasStep = true;
      }
    }
    if (!hasStep) {
      return;
    }

    setState(() => _stepsError = null);
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: _brandTint.resolveFrom(context),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                icon,
                size: 34,
                color: _brandColor.resolveFrom(context),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: _sectionTitleStyle(context),
            ),
            const SizedBox(height: 7),
            Text(
              message,
              textAlign: TextAlign.center,
              style: _bodyStyle(context).copyWith(
                color: _secondaryLabelColor(context),
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 18),
              CupertinoButton.filled(
                minimumSize: const Size.square(48),
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DeleteBackground extends StatelessWidget {
  const _DeleteBackground();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _resolved(CupertinoColors.systemRed, context),
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.only(right: 20),
      alignment: Alignment.centerRight,
      child: const Icon(
        CupertinoIcons.delete,
        color: CupertinoColors.white,
        semanticLabel: '삭제',
      ),
    );
  }
}

class _CupertinoCard extends StatelessWidget {
  const _CupertinoCard({required this.child, this.color});

  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final isDark = CupertinoTheme.brightnessOf(context) == Brightness.dark;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? _surfaceColor(context),
        border: Border.all(color: _separatorColor(context), width: 0.5),
        borderRadius: BorderRadius.circular(14),
        boxShadow: isDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x0A000000),
                  blurRadius: 12,
                  offset: Offset(0, 3),
                ),
              ],
      ),
      child: child,
    );
  }
}

class _CupertinoIconAction extends StatelessWidget {
  const _CupertinoIconAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.iconSize = 22,
    this.iconColor,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final double iconSize;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size.square(48),
        onPressed: onPressed,
        child: ExcludeSemantics(
          child: Icon(
            icon,
            size: iconSize,
            color: onPressed == null
                ? CupertinoColors.inactiveGray.resolveFrom(context)
                : (iconColor == null ? null : _resolved(iconColor!, context)),
          ),
        ),
      ),
    );
  }
}

class _CupertinoProgressBar extends StatelessWidget {
  const _CupertinoProgressBar({
    required this.value,
    required this.semanticLabel,
  });

  final double value;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final normalizedValue = value.clamp(0.0, 1.0).toDouble();
    final percentage = (normalizedValue * 100).round();

    return Semantics(
      label: semanticLabel,
      value: '$percentage%',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: SizedBox(
          height: 6,
          child: ColoredBox(
            color: _resolved(CupertinoColors.systemGrey5, context),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: normalizedValue,
                heightFactor: 1,
                child: ColoredBox(color: _brandColor.resolveFrom(context)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CupertinoDivider extends StatelessWidget {
  const _CupertinoDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(height: 0.5, child: ColoredBox(color: color));
  }
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({
    required this.title,
    this.canDismiss = true,
  });

  final String title;
  final bool canDismiss;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 36,
          height: 5,
          decoration: BoxDecoration(
            color: _resolved(CupertinoColors.systemGrey3, context),
            borderRadius: BorderRadius.circular(99),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: Text(title, style: _sheetTitleStyle(context))),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              minimumSize: const Size.square(48),
              onPressed:
                  canDismiss ? () => Navigator.of(context).maybePop() : null,
              child: const Text('취소'),
            ),
          ],
        ),
      ],
    );
  }
}

class _CupertinoSheet extends StatelessWidget {
  const _CupertinoSheet({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final maxHeight = mediaQuery.size.height - mediaQuery.padding.top - 12;

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 640,
          maxHeight: maxHeight,
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          child: CupertinoPopupSurface(
            isSurfacePainted: true,
            child: SafeArea(top: false, child: child),
          ),
        ),
      ),
    );
  }
}

class _NoticeHost extends StatefulWidget {
  const _NoticeHost({required this.child});

  final Widget child;

  @override
  State<_NoticeHost> createState() => _NoticeHostState();
}

class _NoticeHostState extends State<_NoticeHost> {
  Timer? _timer;
  String? _message;

  void show(String message) {
    _timer?.cancel();
    setState(() => _message = message);
    _timer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _message = null);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _NoticeScope(
      hostState: this,
      child: Stack(
        children: [
          widget.child,
          if (_message != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: MediaQuery.viewInsetsOf(context).bottom +
                  MediaQuery.paddingOf(context).bottom +
                  16,
              child: IgnorePointer(
                child: Semantics(
                  liveRegion: true,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: _resolved(
                        const CupertinoDynamicColor.withBrightness(
                          color: Color(0xE61F2622),
                          darkColor: Color(0xF22B3530),
                        ),
                        context,
                      ),
                      border: Border.all(
                        color: _resolved(
                          const CupertinoDynamicColor.withBrightness(
                            color: Color(0x26FFFFFF),
                            darkColor: Color(0x3DFFFFFF),
                          ),
                          context,
                        ),
                        width: 0.75,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x33000000),
                          blurRadius: 16,
                          offset: Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      child: Text(
                        _message!,
                        textAlign: TextAlign.center,
                        style: _bodyStyle(context).copyWith(
                          color: const Color(0xFFF6F9F7),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NoticeScope extends InheritedWidget {
  const _NoticeScope({
    required this.hostState,
    required super.child,
  });

  final _NoticeHostState hostState;

  static _NoticeHostState? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_NoticeScope>()
        ?.hostState;
  }

  @override
  bool updateShouldNotify(_NoticeScope oldWidget) => false;
}

Future<T?> _showCupertinoSheet<T>(BuildContext context, Widget child) {
  return showCupertinoModalPopup<T>(
    context: context,
    builder: (context) => _CupertinoSheet(child: child),
  );
}

Future<bool> _confirmDelete(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  final confirmed = await showCupertinoDialog<bool>(
    context: context,
    builder: (context) => CupertinoAlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('취소'),
        ),
        CupertinoDialogAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('삭제'),
        ),
      ],
    ),
  );

  return confirmed ?? false;
}

void _showNotice(BuildContext context, String message) {
  _NoticeScope.maybeOf(context)?.show(message);
}

void _showError(BuildContext context, String message) {
  showCupertinoDialog<void>(
    context: context,
    builder: (context) => CupertinoAlertDialog(
      title: const Text('오류'),
      content: Text(message),
      actions: [
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('확인'),
        ),
      ],
    ),
  );
}

Color _resolved(Color color, BuildContext context) {
  return CupertinoDynamicColor.resolve(color, context);
}

Color _surfaceColor(BuildContext context) {
  return _resolved(CupertinoColors.systemBackground, context);
}

Color _secondarySurfaceColor(BuildContext context) {
  return _resolved(CupertinoColors.secondarySystemGroupedBackground, context);
}

Color _separatorColor(BuildContext context) {
  return _resolved(CupertinoColors.separator, context);
}

Color _labelColor(BuildContext context) {
  return _resolved(CupertinoColors.label, context);
}

Color _secondaryLabelColor(BuildContext context) {
  return _resolved(CupertinoColors.secondaryLabel, context);
}

TextStyle _sheetTitleStyle(BuildContext context) {
  return CupertinoTheme.of(context).textTheme.navLargeTitleTextStyle.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: _labelColor(context),
      );
}

TextStyle _sectionTitleStyle(BuildContext context) {
  return CupertinoTheme.of(context).textTheme.textStyle.copyWith(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: _labelColor(context),
      );
}

TextStyle _subheadlineStyle(BuildContext context) {
  return CupertinoTheme.of(context).textTheme.textStyle.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: _labelColor(context),
      );
}

TextStyle _bodyStyle(BuildContext context) {
  return CupertinoTheme.of(context).textTheme.textStyle.copyWith(
        fontSize: 15,
        color: _labelColor(context),
      );
}

TextStyle _captionStyle(BuildContext context) {
  return CupertinoTheme.of(context).textTheme.textStyle.copyWith(
        fontSize: 13,
        color: _secondaryLabelColor(context),
      );
}

String _formatRunTimes(WorkRun run) {
  final startedAt = _formatDateTime(run.startedAt);
  final endedAt = run.endedAt;
  if (endedAt == null) {
    return '$startedAt 시작';
  }

  return '$startedAt 시작 · ${_formatDateTime(endedAt)} 종료';
}

String _formatDateTime(DateTime timestamp) {
  final value = timestamp.toLocal();
  String twoDigits(int number) => number.toString().padLeft(2, '0');

  return '${value.year}.${twoDigits(value.month)}.${twoDigits(value.day)} '
      '${twoDigits(value.hour)}:${twoDigits(value.minute)}';
}

({String? path, bool isInvalid}) _extractPickedFilePath(PlatformFile file) {
  try {
    return (path: file.path, isInvalid: false);
  } on Object {
    return (path: null, isInvalid: true);
  }
}

bool _pickerOperationActive = false;
final List<Completer<void>> _pickerOperationWaiters = <Completer<void>>[];

@visibleForTesting
void resetPickerOperationQueueForTests() {
  _pickerOperationActive = false;
  for (final waiter in _pickerOperationWaiters) {
    if (!waiter.isCompleted) {
      waiter.complete();
    }
  }
  _pickerOperationWaiters.clear();
}

Future<T> _runSerializedPickerOperation<T>(
  Future<T> Function() action,
) async {
  while (_pickerOperationActive) {
    final waiter = Completer<void>();
    _pickerOperationWaiters.add(waiter);
    await waiter.future;
  }
  _pickerOperationActive = true;
  try {
    return await action();
  } finally {
    _pickerOperationActive = false;
    while (_pickerOperationWaiters.isNotEmpty) {
      _pickerOperationWaiters.removeAt(0).complete();
    }
  }
}

Future<void> _cleanupPickerTemporaryFiles({
  required List<String> pickedPaths,
  required String? pickerCacheDir,
}) async {
  final shouldClearPlatformCache = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  if (!shouldClearPlatformCache && pickerCacheDir == null) {
    return;
  }

  var platformCleared = false;
  if (shouldClearPlatformCache) {
    try {
      await FilePicker.clearTemporaryFiles();
      platformCleared = true;
    } on Object {
      // Continue with bounded local cleanup below.
    }
  }

  if (pickerCacheDir != null) {
    for (final path in pickedPaths) {
      deleteTemporaryFileWithinRoot(
        pickerCacheDir,
        path,
        pruneEmptyParentWithinRoot: pickerCacheDir,
      );
    }
  }

  if (pickerCacheDir != null || !platformCleared) {
    try {
      await PickerCacheBridge.clearPickerCache();
    } on Object {
      // The operating system can still evict the temporary cache.
    }
  }
}
