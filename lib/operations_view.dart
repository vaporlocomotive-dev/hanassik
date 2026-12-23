// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';

import 'hanassik_store.dart';
import 'helpdesk_templates.dart';
import 'models.dart';
import 'operations_models.dart';

class OperationsView extends StatefulWidget {
  const OperationsView({
    super.key,
    required this.store,
    required this.onStartWork,
    required this.onShowWork,
  });

  final HanassikStore store;
  final void Function(String templateId, {String? staffId, String? assetId})
      onStartWork;
  final void Function({String? staffId, String? assetId}) onShowWork;

  @override
  State<OperationsView> createState() => _OperationsViewState();
}

enum _RecordType { staff, asset }

enum _Filter {
  all('전체'),
  active('재직'),
  remote('원격·혼합'),
  departed('퇴사'),
  available('지급 가능'),
  assigned('지급 중'),
  inspection('점검 중'),
  retired('폐기');

  const _Filter(this.label);

  final String label;
}

class _OperationsViewState extends State<OperationsView>
    with AutomaticKeepAliveClientMixin<OperationsView> {
  final _search = TextEditingController();
  _RecordType _type = _RecordType.staff;
  _Filter _filter = _Filter.all;

  HanassikStore get _store => widget.store;
  bool get _showStaff => _type == _RecordType.staff;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final query = _search.text.trim().toLowerCase();
        final staff = _showStaff
            ? (_store.staff
                .where(_staffMatchesFilter)
                .where((item) => _matchesStaff(item, query))
                .toList()
              ..sort((first, second) => first.name
                  .toLowerCase()
                  .compareTo(second.name.toLowerCase())))
            : const <SupportStaff>[];
        final assets = _showStaff
            ? const <AssetRecord>[]
            : (_store.assets
                .where(_assetMatchesFilter)
                .where((item) => _matches(
                      query,
                      [item.tag, item.name, item.serial],
                    ))
                .toList()
              ..sort((first, second) =>
                  first.tag.toLowerCase().compareTo(second.tag.toLowerCase())));
        final count = _showStaff ? staff.length : assets.length;

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CupertinoSlidingSegmentedControl<_RecordType>(
                    groupValue: _type,
                    children: {
                      _RecordType.staff: ConstrainedBox(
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
                                '직원',
                                maxLines: 1,
                                softWrap: false,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ),
                      ),
                      _RecordType.asset: ConstrainedBox(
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
                                'IT 자산',
                                maxLines: 1,
                                softWrap: false,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ),
                      ),
                    },
                    onValueChanged: (type) {
                      if (type == null || type == _type) return;
                      setState(() {
                        _type = type;
                        _filter = _Filter.all;
                        _search.clear();
                      });
                    },
                  ),
                  const SizedBox(height: 8),
                  _SearchField(
                    key: const Key('operations_search'),
                    controller: _search,
                    placeholder:
                        _showStaff ? '사번, 이름, 부서 검색' : '자산 번호, 장비명, 일련번호 검색',
                    onChanged: () => setState(() {}),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: const Size.square(48),
                            onPressed: _changeFilter,
                            child: Text('필터 · ${_filter.label}'),
                          ),
                        ),
                      ),
                      CupertinoButton(
                        key: const Key('operations_create'),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size.square(48),
                        onPressed: _showStaff
                            ? () => _editStaff(context, _store)
                            : () => _editAsset(context, _store),
                        child: Text(_showStaff ? '직원 등록' : '자산 등록'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: count == 0
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          query.isEmpty && _filter == _Filter.all
                              ? (_showStaff ? '등록된 직원이 없습니다' : '등록된 자산이 없습니다')
                              : '일치하는 기록이 없습니다',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListView.separated(
                      key: ValueKey(_type),
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: count,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        if (_showStaff) {
                          final item = staff[index];
                          return _staffTile(
                            context,
                            item,
                            () => _openStaff(context, _store, item.id,
                                widget.onStartWork, widget.onShowWork),
                          );
                        }
                        final item = assets[index];
                        return _assetTile(
                          context,
                          _store,
                          item,
                          () => _openAsset(context, _store, item.id,
                              widget.onStartWork, widget.onShowWork),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  bool _staffMatchesFilter(SupportStaff staff) => switch (_filter) {
        _Filter.active => staff.status == StaffStatus.active,
        _Filter.remote => staff.status == StaffStatus.active &&
            staff.location != WorkLocation.office,
        _Filter.departed => staff.status == StaffStatus.departed,
        _ => true,
      };

  bool _assetMatchesFilter(AssetRecord asset) => switch (_filter) {
        _Filter.available => asset.condition == AssetCondition.available,
        _Filter.assigned => asset.condition == AssetCondition.assigned,
        _Filter.inspection => asset.condition == AssetCondition.inspection,
        _Filter.retired => asset.condition == AssetCondition.retired,
        _ => true,
      };

  Future<void> _changeFilter() async {
    final options = _showStaff
        ? const [_Filter.all, _Filter.active, _Filter.remote, _Filter.departed]
        : const [
            _Filter.all,
            _Filter.available,
            _Filter.assigned,
            _Filter.inspection,
            _Filter.retired,
          ];
    final filter = await _choose(
      context,
      '상태 필터',
      [for (final option in options) (option, option.label)],
    );
    if (mounted && filter != null) setState(() => _filter = filter);
  }
}

typedef _StartWork = void Function(
  String templateId, {
  String? staffId,
  String? assetId,
});

typedef _ShowWork = void Function({String? staffId, String? assetId});

void _openStaff(
  BuildContext context,
  HanassikStore store,
  String id,
  _StartWork onStartWork,
  _ShowWork onShowWork,
) {
  if (store.staffById(id) == null) return;
  _push<void>(
    context,
    _RecordPage(
      title: '직원 정보',
      store: store,
      content: (context) {
        final staff = store.staffById(id);
        if (staff == null) {
          return [
            CupertinoListSection.insetGrouped(
              children: const [
                CupertinoListTile.notched(title: Text('직원 정보를 찾을 수 없습니다')),
              ],
            ),
          ];
        }
        final assigned = store.assets
            .where((asset) => asset.assignedStaffId == id)
            .toList(growable: false);
        final departed = staff.status == StaffStatus.departed;
        return [
          CupertinoListSection.insetGrouped(
            children: [
              _info('이름', staff.name),
              _info('사번', staff.code),
              if (staff.team.isNotEmpty) _info('부서', staff.team),
              _info('근무 형태', _locationLabel(staff.location)),
              _info('상태', _staffStatusLabel(staff.status)),
              if (staff.note.isNotEmpty) _info('메모', staff.note),
            ],
          ),
          CupertinoListSection.insetGrouped(
            children: [
              _action('직원 정보 수정', () => _editStaff(context, store, staff)),
              _action(
                '직원 지원 업무 시작',
                () => _startStaffWork(context, store, staff, onStartWork),
              ),
              _action('관련 업무 보기', () {
                _closeOperationsRoutes(context);
                onShowWork(staffId: staff.id);
              }),
            ],
          ),
          CupertinoListSection.insetGrouped(
            header: Text(departed && assigned.isNotEmpty ? '회수할 자산' : '지급된 자산'),
            children: [
              if (assigned.isEmpty)
                const CupertinoListTile.notched(title: Text('지급된 자산 없음')),
              for (final asset in assigned)
                _assetTile(
                  context,
                  store,
                  asset,
                  () => _openAsset(
                      context, store, asset.id, onStartWork, onShowWork),
                  grouped: true,
                ),
            ],
          ),
        ];
      },
    ),
  );
}

void _openAsset(
  BuildContext context,
  HanassikStore store,
  String id,
  _StartWork onStartWork,
  _ShowWork onShowWork,
) {
  if (store.assetById(id) == null) return;
  _push<void>(
    context,
    _RecordPage(
      title: 'IT 자산 정보',
      store: store,
      content: (context) {
        final asset = store.assetById(id);
        if (asset == null) {
          return [
            CupertinoListSection.insetGrouped(
              children: const [
                CupertinoListTile.notched(title: Text('자산 정보를 찾을 수 없습니다')),
              ],
            ),
          ];
        }
        final assignee = store.staffById(asset.assignedStaffId);
        final assetEvents = store.assetEvents
            .where((event) => event.assetId == id)
            .toList(growable: false);
        final eventOrder = [
          for (var index = assetEvents.length - 1; index >= 0; index--) index,
        ]..sort((first, second) {
            final byTime =
                assetEvents[second].at.compareTo(assetEvents[first].at);
            return byTime != 0 ? byTime : second.compareTo(first);
          });
        final events = [for (final index in eventOrder) assetEvents[index]];
        return [
          CupertinoListSection.insetGrouped(
            children: [
              _info('장비명', asset.name),
              _info('자산 번호', asset.tag),
              if (asset.serial.isNotEmpty) _info('일련번호', asset.serial),
              _info('상태', _assetConditionLabel(asset.condition)),
              if (assignee != null)
                _info(
                  '지급 대상',
                  '${assignee.name} · ${assignee.code}'
                      '${assignee.status == StaffStatus.departed ? ' · 퇴사 · 회수 필요' : ''}',
                ),
              if (asset.note.isNotEmpty) _info('메모', asset.note),
            ],
          ),
          CupertinoListSection.insetGrouped(
            children: [
              _action('자산 정보 수정', () => _editAsset(context, store, asset)),
              _action(
                '자산 지원 업무 시작',
                () => _startAssetWork(context, store, asset, onStartWork),
              ),
              _action('관련 업무 보기', () {
                _closeOperationsRoutes(context);
                onShowWork(assetId: asset.id);
              }),
              if (asset.condition == AssetCondition.available)
                _action('직원에게 지급', () => _assign(context, store, asset)),
              if (asset.condition == AssetCondition.assigned)
                _action(
                  '회수 접수',
                  () => _assetAction(
                    context,
                    store,
                    asset.id,
                    '회수 접수',
                    (note, runId) =>
                        store.checkInAsset(asset.id, note: note, runId: runId),
                  ),
                ),
              if (asset.condition == AssetCondition.inspection)
                _action(
                  '점검 완료',
                  () => _assetAction(
                    context,
                    store,
                    asset.id,
                    '점검 완료',
                    (note, runId) => store.finishInspection(asset.id,
                        note: note, runId: runId),
                  ),
                ),
              if (asset.condition == AssetCondition.available ||
                  asset.condition == AssetCondition.inspection)
                _action(
                  '폐기 처리',
                  () => _assetAction(
                    context,
                    store,
                    asset.id,
                    '폐기 처리',
                    (note, runId) =>
                        store.retireAsset(asset.id, note: note, runId: runId),
                    destructive: true,
                  ),
                  destructive: true,
                ),
            ],
          ),
          CupertinoListSection.insetGrouped(
            header: const Text('변경 이력'),
            children: [
              if (events.isEmpty)
                const CupertinoListTile.notched(title: Text('변경 이력 없음')),
              for (final event in events) _eventTile(store, event),
            ],
          ),
        ];
      },
    ),
  );
}

class _RecordPage extends StatelessWidget {
  const _RecordPage({
    required this.title,
    required this.store,
    required this.content,
  });

  final String title;
  final HanassikStore store;
  final List<Widget> Function(BuildContext) content;

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(middle: Text(title)),
      child: SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: content(context),
          ),
        ),
      ),
    );
  }
}

Future<void> _editStaff(
  BuildContext context,
  HanassikStore store, [
  SupportStaff? existing,
]) async {
  await _push<void>(
    context,
    _RecordEditor(
      title: existing == null ? '직원 등록' : '직원 정보 수정',
      fields: [
        (
          key: 'code',
          label: '사번',
          initial: existing?.code ?? '',
          limit: HanassikStore.maxStaffCodeLength,
          mandatory: true,
        ),
        (
          key: 'name',
          label: '이름',
          initial: existing?.name ?? '',
          limit: HanassikStore.maxStaffNameLength,
          mandatory: true,
        ),
        (
          key: 'team',
          label: '부서',
          initial: existing?.team ?? '',
          limit: HanassikStore.maxStaffTeamLength,
          mandatory: false,
        ),
        _noteField(existing?.note),
      ],
      initialLocation: existing?.location ?? WorkLocation.office,
      initialStaffStatus: existing?.status ?? StaffStatus.active,
      save: (values, location, status) async {
        await store.saveStaff(
          id: existing?.id,
          code: values['code']!,
          name: values['name']!,
          team: values['team']!,
          location: location!,
          status: status!,
          note: values['note']!,
        );
      },
    ),
  );
}

Future<void> _editAsset(
  BuildContext context,
  HanassikStore store, [
  AssetRecord? existing,
]) async {
  await _push<void>(
    context,
    _RecordEditor(
      title: existing == null ? '자산 등록' : '자산 정보 수정',
      fields: [
        (
          key: 'tag',
          label: '자산 번호',
          initial: existing?.tag ?? '',
          limit: HanassikStore.maxAssetTagLength,
          mandatory: true,
        ),
        (
          key: 'name',
          label: '장비명',
          initial: existing?.name ?? '',
          limit: HanassikStore.maxAssetRecordNameLength,
          mandatory: true,
        ),
        (
          key: 'serial',
          label: '일련번호',
          initial: existing?.serial ?? '',
          limit: HanassikStore.maxAssetSerialLength,
          mandatory: false,
        ),
        _noteField(existing?.note),
      ],
      save: (values, _, __) async {
        await store.saveAsset(
          id: existing?.id,
          tag: values['tag']!,
          name: values['name']!,
          serial: values['serial']!,
          note: values['note']!,
        );
      },
    ),
  );
}

Future<void> _assign(
  BuildContext context,
  HanassikStore store,
  AssetRecord asset,
) async {
  final staff = await _push<SupportStaff>(context, _StaffPicker(store: store));
  if (staff == null || !context.mounted) return;

  await _assetAction(
    context,
    store,
    asset.id,
    '직원에게 지급',
    (note, runId) =>
        store.assignAsset(asset.id, staff.id, note: note, runId: runId),
    prompt: '${asset.tag} · ${staff.name} · ${staff.code}',
  );
}

Future<void> _assetAction(
  BuildContext context,
  HanassikStore store,
  String assetId,
  String action,
  Future<void> Function(String note, String? runId) save, {
  String? prompt,
  bool destructive = false,
}) async {
  await _push<void>(
    context,
    _RecordEditor(
      title: action,
      prompt: destructive ? '이 자산을 폐기 상태로 변경합니다.' : prompt,
      buttonLabel: destructive ? '폐기' : action,
      destructive: destructive,
      fields: [_noteField()],
      relatedWork: {
        for (final run in store.runs)
          if (run.assetId == assetId) run.id: _workLabel(run),
      },
      save: (values, _, __) => save(values['note']!, values['runId']),
    ),
  );
}

typedef _Field = ({
  String key,
  String label,
  String initial,
  int limit,
  bool mandatory,
});

_Field _noteField([String? value]) => (
      key: 'note',
      label: '메모',
      initial: value ?? '',
      limit: HanassikStore.maxOperationsNoteLength,
      mandatory: false,
    );

class _RecordEditor extends StatefulWidget {
  const _RecordEditor({
    required this.title,
    required this.fields,
    required this.save,
    this.initialLocation,
    this.initialStaffStatus,
    this.relatedWork = const {},
    this.prompt,
    this.buttonLabel = '저장',
    this.destructive = false,
  });

  final String title;
  final List<_Field> fields;
  final Future<void> Function(
    Map<String, String> values,
    WorkLocation? location,
    StaffStatus? status,
  ) save;
  final WorkLocation? initialLocation;
  final StaffStatus? initialStaffStatus;
  final Map<String, String> relatedWork;
  final String? prompt;
  final String buttonLabel;
  final bool destructive;

  @override
  State<_RecordEditor> createState() => _RecordEditorState();
}

const _accessibleRed = CupertinoDynamicColor.withBrightness(
  color: Color(0xFFC62828),
  darkColor: Color(0xFFFF453A),
);

const _destructiveForeground = CupertinoDynamicColor.withBrightness(
  color: CupertinoColors.white,
  darkColor: Color(0xFF0D100E),
);

class _RecordEditorState extends State<_RecordEditor> {
  final _form = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  final _values = <String, String>{};
  late WorkLocation? _location = widget.initialLocation;
  late StaffStatus? _status = widget.initialStaffStatus;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final location = _location;
    final status = _status;
    final error = _error;
    final relatedWork = widget.relatedWork;
    final relatedLabel = relatedWork[_values['runId']] ?? '연결 안 함';

    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(middle: Text(widget.title)),
      child: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            controller: _scrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              if (widget.prompt case final prompt?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Text(prompt),
                ),
              CupertinoFormSection.insetGrouped(
                children: [
                  for (final field in widget.fields)
                    CupertinoTextFormFieldRow(
                      key: ValueKey('operations_field_${field.key}'),
                      prefix: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 92),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            field.label,
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ),
                      placeholder: field.mandatory ? '필수' : null,
                      initialValue: field.initial,
                      enabled: !_saving,
                      maxLength: field.limit,
                      maxLines: field.key == 'note' ? 4 : 1,
                      minLines: 1,
                      validator: (value) {
                        final sanitized = HanassikStore.trySanitizeText(
                          value ?? '',
                          maxLength: field.limit,
                          allowNewlines: field.key == 'note',
                        );
                        if (sanitized == null) {
                          return '${field.label}은(는) ${field.limit}자 이내로 입력해 주세요.';
                        }
                        if (field.mandatory && sanitized.isEmpty) {
                          return '${field.label}을(를) 입력해 주세요.';
                        }
                        return null;
                      },
                      onSaved: (value) {
                        final sanitized = HanassikStore.trySanitizeText(
                          value ?? '',
                          maxLength: field.limit,
                          allowNewlines: field.key == 'note',
                        );
                        _values[field.key] = sanitized ?? (value?.trim() ?? '');
                      },
                    ),
                  if (relatedWork.isNotEmpty)
                    _action(
                      '관련 업무 · $relatedLabel',
                      _saving
                          ? null
                          : () async {
                              final id = await _choose(
                                context,
                                '관련 업무 선택',
                                [
                                  const ('', '연결 안 함'),
                                  for (final run in relatedWork.entries)
                                    (run.key, run.value),
                                ],
                              );
                              if (!mounted || id == null) return;
                              setState(() {
                                if (id.isEmpty) {
                                  _values.remove('runId');
                                } else {
                                  _values['runId'] = id;
                                }
                              });
                            },
                    ),
                  if (location != null)
                    _action(
                      '근무 형태 · ${_locationLabel(location)}',
                      _saving
                          ? null
                          : () async {
                              final value = await _choose(
                                context,
                                '근무 형태',
                                [
                                  for (final option in WorkLocation.values)
                                    (option, _locationLabel(option)),
                                ],
                              );
                              if (mounted && value != null) {
                                setState(() => _location = value);
                              }
                            },
                    ),
                  if (status != null)
                    _action(
                      '재직 상태 · ${_staffStatusLabel(status)}',
                      _saving
                          ? null
                          : () async {
                              final value = await _choose(
                                context,
                                '재직 상태',
                                [
                                  for (final option in StaffStatus.values)
                                    (option, _staffStatusLabel(option)),
                                ],
                              );
                              if (mounted && value != null) {
                                setState(() => _status = value);
                              }
                            },
                    ),
                ],
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(
                        color: _accessibleRed.resolveFrom(context),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: CupertinoButton.filled(
                  minimumSize: const Size.square(48),
                  color: widget.destructive
                      ? _accessibleRed.resolveFrom(context)
                      : null,
                  foregroundColor: widget.destructive
                      ? _destructiveForeground.resolveFrom(context)
                      : null,
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? Semantics(
                          label: widget.destructive ? '처리 중' : '저장 중',
                          child: CupertinoActivityIndicator(
                            color: CupertinoColors.label.resolveFrom(context),
                          ),
                        )
                      : Text(widget.buttonLabel),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    final form = _form.currentState!;
    if (_saving) return;
    if (!form.validate()) {
      if (_scrollController.hasClients && _scrollController.offset > 0) {
        _scrollController.jumpTo(0);
      }
      return;
    }
    form.save();
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    var didPop = false;
    try {
      await widget.save(_values, _location, _status);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        didPop = true;
        Navigator.of(context).pop();
      }
    } on OperationsException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object {
      if (mounted) setState(() => _error = '저장하지 못했습니다. 다시 시도해 주세요.');
    } finally {
      if (mounted && !didPop) setState(() => _saving = false);
    }
  }
}

class _StaffPicker extends StatefulWidget {
  const _StaffPicker({required this.store});

  final HanassikStore store;

  @override
  State<_StaffPicker> createState() => _StaffPickerState();
}

class _StaffPickerState extends State<_StaffPicker> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(middle: Text('지급 대상 선택')),
      child: SafeArea(
        child: ListenableBuilder(
          listenable: widget.store,
          builder: (context, _) {
            final query = _search.text.trim().toLowerCase();
            final staff = widget.store.staff
                .where((item) => item.status == StaffStatus.active)
                .where((item) => _matchesStaff(item, query))
                .toList()
              ..sort((first, second) => first.name
                  .toLowerCase()
                  .compareTo(second.name.toLowerCase()));

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: _SearchField(
                    controller: _search,
                    placeholder: '사번, 이름, 부서 검색',
                    onChanged: () => setState(() {}),
                  ),
                ),
                Expanded(
                  child: staff.isEmpty
                      ? Center(
                          child: Text(query.isEmpty
                              ? '지급할 재직 직원이 없습니다'
                              : '검색 결과가 없습니다'),
                        )
                      : ListView.separated(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          itemCount: staff.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 6),
                          itemBuilder: (context, index) => _staffTile(
                            context,
                            staff[index],
                            () => Navigator.of(context).pop(staff[index]),
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

(String, String) _templateOption(HanassikStore store, String id) {
  for (final template in store.templates) {
    if (template.id == id) return (id, template.title);
  }
  for (final template in helpdeskTemplates) {
    if (template.id == id) return (id, template.title);
  }
  return (id, id);
}

Future<void> _startStaffWork(
  BuildContext context,
  HanassikStore store,
  SupportStaff staff,
  _StartWork start,
) async {
  final templateIds = [
    if (staff.status == StaffStatus.active) ...const [
      'helpdesk-device-onboarding',
      'helpdesk-remote-setup',
      'helpdesk-remote-support',
    ],
    'helpdesk-offboarding',
    if (staff.location != WorkLocation.office) 'helpdesk-remote-return',
  ];
  final template = await _choose(
    context,
    '직원 지원 업무 시작',
    [for (final id in templateIds) _templateOption(store, id)],
  );
  if (template == null || !context.mounted) return;
  _closeOperationsRoutes(context);
  start(template, staffId: staff.id);
}

Future<void> _startAssetWork(
  BuildContext context,
  HanassikStore store,
  AssetRecord asset,
  _StartWork start,
) async {
  final assignee = store.staffById(asset.assignedStaffId);
  final templateIds = [
    'helpdesk-hardware',
    if (asset.condition == AssetCondition.available)
      'helpdesk-device-onboarding',
    if (asset.condition == AssetCondition.assigned) ...[
      if (assignee?.status == StaffStatus.departed) 'helpdesk-offboarding',
      'helpdesk-remote-return',
    ],
  ];
  final template = await _choose(
    context,
    '자산 지원 업무 시작',
    [for (final id in templateIds) _templateOption(store, id)],
  );
  if (template == null || !context.mounted) return;
  _closeOperationsRoutes(context);
  start(template, staffId: asset.assignedStaffId, assetId: asset.id);
}

void _closeOperationsRoutes(BuildContext context) {
  Navigator.of(context).popUntil((route) => route.isFirst);
}

Future<T?> _push<T>(BuildContext context, Widget page) {
  return Navigator.of(context)
      .push(CupertinoPageRoute<T>(builder: (_) => page));
}

Future<T?> _choose<T>(
  BuildContext context,
  String title,
  List<(T, String)> options,
) {
  return showCupertinoModalPopup<T>(
    context: context,
    builder: (context) => CupertinoActionSheet(
      title: Text(title),
      actions: [
        for (final (value, label) in options)
          CupertinoActionSheetAction(
            onPressed: () => Navigator.of(context).pop(value),
            child: Text(label),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('취소'),
      ),
    ),
  );
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    super.key,
    required this.controller,
    required this.placeholder,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String placeholder;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: CupertinoTextField(
        controller: controller,
        placeholder: placeholder,
        textInputAction: TextInputAction.search,
        onChanged: (_) => onChanged(),
        prefix: const Padding(
          padding: EdgeInsets.only(left: 10),
          child: Icon(CupertinoIcons.search, size: 18),
        ),
        suffixMode: OverlayVisibilityMode.editing,
        suffix: Semantics(
          label: '검색어 지우기',
          child: CupertinoButton(
            minimumSize: const Size.square(48),
            padding: EdgeInsets.zero,
            onPressed: () {
              controller.clear();
              onChanged();
            },
            child: const Icon(CupertinoIcons.xmark_circle_fill, size: 18),
          ),
        ),
      ),
    );
  }
}

Widget _staffTile(BuildContext context, SupportStaff item, VoidCallback open) {
  final details = [
    if (item.status == StaffStatus.departed) _staffStatusLabel(item.status),
    item.code,
    if (item.team.isNotEmpty) item.team,
    _locationLabel(item.location),
    if (item.status != StaffStatus.departed) _staffStatusLabel(item.status),
  ];
  return _tile(context, item.name, details.join(' · '), open);
}

Widget _assetTile(
  BuildContext context,
  HanassikStore store,
  AssetRecord item,
  VoidCallback open, {
  bool grouped = false,
}) {
  final assignee = store.staffById(item.assignedStaffId);
  final details = [
    if (assignee?.status == StaffStatus.departed) '회수 필요',
    item.tag,
    _assetConditionLabel(item.condition),
    if (assignee != null) assignee.name,
  ];
  return _tile(context, item.name, details.join(' · '), open, grouped: grouped);
}

Widget _tile(
  BuildContext context,
  String title,
  String subtitle,
  VoidCallback open, {
  bool grouped = false,
}) {
  final tile = Semantics(
    button: true,
    enabled: true,
    child: CupertinoListTile.notched(
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const CupertinoListTileChevron(),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: open,
    ),
  );
  return grouped
      ? tile
      : DecoratedBox(
          decoration: BoxDecoration(
            color: CupertinoColors.secondarySystemGroupedBackground
                .resolveFrom(context),
            borderRadius: BorderRadius.circular(12),
          ),
          child:
              ClipRRect(borderRadius: BorderRadius.circular(12), child: tile),
        );
}

Widget _info(String label, String value) {
  return Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    child: Builder(
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: CupertinoColors.secondaryLabel.resolveFrom(context),
            ),
          ),
          const SizedBox(height: 4),
          Text(value),
        ],
      ),
    ),
  );
}

Widget _action(
  String label,
  VoidCallback? perform, {
  bool destructive = false,
}) {
  return Semantics(
    button: true,
    enabled: perform != null,
    child: CupertinoListTile.notched(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      title: Builder(
        builder: (context) => Text(
          label,
          style: TextStyle(
            color: perform == null
                ? CupertinoColors.inactiveGray.resolveFrom(context)
                : destructive
                    ? _accessibleRed.resolveFrom(context)
                    : CupertinoTheme.of(context).primaryColor,
          ),
        ),
      ),
      trailing: perform == null
          ? const Opacity(
              opacity: 0.4,
              child: CupertinoListTileChevron(),
            )
          : const CupertinoListTileChevron(),
      onTap: perform,
    ),
  );
}

Widget _eventTile(HanassikStore store, AssetEvent event) {
  final assignee = store.staffById(event.staffId);
  final linkedWork = store.runs.where((run) => run.id == event.runId);
  final labels = [
    _formatTime(event.at.toLocal()),
    if (assignee != null) '${assignee.name} · ${assignee.code}',
    if (event.runId != null)
      linkedWork.isEmpty
          ? '연결된 업무를 찾을 수 없음'
          : '업무 ${_workLabel(linkedWork.first)}',
    if (event.note.isNotEmpty) event.note,
  ];
  final title = switch (event.kind) {
    AssetEventKind.registered => '등록',
    AssetEventKind.assigned => '지급',
    AssetEventKind.returned => '회수',
    AssetEventKind.serviced => '점검 완료',
    AssetEventKind.retired => '폐기',
  };
  return _info(title, labels.join('\n'));
}

String _workLabel(WorkRun run) =>
    run.ticketId.isEmpty ? run.title : '${run.ticketId} · ${run.title}';

String _formatTime(DateTime value) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${value.year}.${two(value.month)}.${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}';
}

bool _matches(String query, List<String> parts) {
  return query.isEmpty ||
      parts.any((part) => part.toLowerCase().contains(query));
}

bool _matchesStaff(SupportStaff staff, String query) =>
    _matches(query, [staff.code, staff.name, staff.team]);

String _locationLabel(WorkLocation location) => switch (location) {
      WorkLocation.office => '출근',
      WorkLocation.remote => '원격',
      WorkLocation.hybrid => '혼합',
    };

String _staffStatusLabel(StaffStatus status) => switch (status) {
      StaffStatus.active => '재직',
      StaffStatus.departed => '퇴사',
    };

String _assetConditionLabel(AssetCondition condition) => switch (condition) {
      AssetCondition.available => '지급 가능',
      AssetCondition.assigned => '지급 중',
      AssetCondition.inspection => '점검 중',
      AssetCondition.retired => '폐기',
    };
