part of 'hanassik_store.dart';

class OperationsException implements Exception {
  const OperationsException(this.message);

  final String message;

  @override
  String toString() => message;
}

class _OperationsData {
  const _OperationsData({
    this.staff = const [],
    this.assets = const [],
    this.events = const [],
  });

  static const _operationsKeys = <String>{'staff', 'assets', 'events'};
  static const _staffKeys = <String>{
    'id',
    'code',
    'name',
    'team',
    'location',
    'status',
    'note',
  };
  static const _assetKeys = <String>{
    'id',
    'tag',
    'name',
    'serial',
    'note',
    'condition',
    'assignedStaffId',
  };
  static const _eventKeys = <String>{
    'id',
    'assetId',
    'staffId',
    'runId',
    'kind',
    'at',
    'note',
  };

  final List<SupportStaff> staff;
  final List<AssetRecord> assets;
  final List<AssetEvent> events;

  bool get isEmpty => staff.isEmpty && assets.isEmpty && events.isEmpty;

  _OperationsData copyWith({
    List<SupportStaff>? staff,
    List<AssetRecord>? assets,
    List<AssetEvent>? events,
  }) {
    return _OperationsData(
      staff: staff == null ? this.staff : List.unmodifiable(staff),
      assets: assets == null ? this.assets : List.unmodifiable(assets),
      events: events == null ? this.events : List.unmodifiable(events),
    );
  }

  Map<String, dynamic> toJson() => {
        'staff': staff.map((record) => record.toJson()).toList(),
        'assets': assets.map((record) => record.toJson()).toList(),
        'events': events.map((record) => record.toJson()).toList(),
      };

  static _StorageItem<_OperationsData> fromStorage(Object? raw) {
    const empty = _OperationsData();
    if (raw == null) return const _StorageItem(empty, false);
    final mapped = HanassikStore._asStringKeyedMap(raw);
    if (mapped == null) return const _StorageItem(empty, true);

    var repairedText = mapped.keys.any((key) => !_operationsKeys.contains(key));
    final staffIds = <String>{};
    final staffCodes = <String>{};
    final staff = _readOperationsList(
      mapped['staff'],
      HanassikStore.maxSavedStaff,
      HanassikStore.maxSavedStaff * 2,
      (item) {
        final json = HanassikStore._asStringKeyedMap(item);
        if (json == null || HanassikStore._readReference(json['id']) == null) {
          return null;
        }
        final hasUnknownKeys =
            json.keys.any((key) => !_staffKeys.contains(key));
        final record = SupportStaff.tryFromJson(json);
        if (record == null) {
          return null;
        }
        final sanitizedCode = HanassikStore.trySanitizeText(
          record.code,
          maxLength: HanassikStore.maxStaffCodeLength,
        );
        final sanitizedName = HanassikStore.trySanitizeText(
          record.name,
          maxLength: HanassikStore.maxStaffNameLength,
        );
        final sanitizedTeam = HanassikStore.trySanitizeText(
          record.team,
          maxLength: HanassikStore.maxStaffTeamLength,
        );
        final sanitizedNote = HanassikStore.trySanitizeText(
          record.note,
          maxLength: HanassikStore.maxOperationsNoteLength,
          allowNewlines: true,
        );
        if (sanitizedCode == null ||
            sanitizedName == null ||
            sanitizedTeam == null ||
            sanitizedNote == null ||
            sanitizedCode.isEmpty ||
            sanitizedName.isEmpty) {
          return null;
        }

        final code = _operationKey(sanitizedCode);
        if (staffIds.contains(record.id) || staffCodes.contains(code)) {
          return null;
        }
        if (hasUnknownKeys ||
            sanitizedCode != record.code ||
            sanitizedName != record.name ||
            sanitizedTeam != record.team ||
            sanitizedNote != record.note) {
          repairedText = true;
        }
        staffIds.add(record.id);
        staffCodes.add(code);
        return record.copyWith(
          code: sanitizedCode,
          name: sanitizedName,
          team: sanitizedTeam,
          note: sanitizedNote,
        );
      },
    );

    var repairedAssignment = false;
    final assetIds = <String>{};
    final assetTags = <String>{};
    final assets = _readOperationsList(
      mapped['assets'],
      HanassikStore.maxSavedAssets,
      HanassikStore.maxSavedAssets * 2,
      (item) {
        final json = HanassikStore._asStringKeyedMap(item);
        if (json == null || HanassikStore._readReference(json['id']) == null) {
          return null;
        }
        final hasUnknownKeys =
            json.keys.any((key) => !_assetKeys.contains(key));
        final record = AssetRecord.tryFromJson(json);
        if (record == null) {
          return null;
        }
        final sanitizedTag = HanassikStore.trySanitizeText(
          record.tag,
          maxLength: HanassikStore.maxAssetTagLength,
        );
        final sanitizedName = HanassikStore.trySanitizeText(
          record.name,
          maxLength: HanassikStore.maxAssetRecordNameLength,
        );
        final sanitizedSerial = HanassikStore.trySanitizeText(
          record.serial,
          maxLength: HanassikStore.maxAssetSerialLength,
        );
        final sanitizedNote = HanassikStore.trySanitizeText(
          record.note,
          maxLength: HanassikStore.maxOperationsNoteLength,
          allowNewlines: true,
        );
        final rawStaffId = record.assignedStaffId;
        String? sanitizedStaffId;
        if (rawStaffId != null) {
          final cleaned = HanassikStore.trySanitizeText(
            rawStaffId,
            maxLength: HanassikStore._maxReferenceLength,
          );
          if (cleaned == null || cleaned.isEmpty) {
            return null;
          }
          sanitizedStaffId = cleaned;
        }
        if (sanitizedTag == null ||
            sanitizedName == null ||
            sanitizedSerial == null ||
            sanitizedNote == null ||
            sanitizedTag.isEmpty ||
            sanitizedName.isEmpty) {
          return null;
        }

        final tag = _operationKey(sanitizedTag);
        if (assetIds.contains(record.id) || assetTags.contains(tag)) {
          return null;
        }
        if (hasUnknownKeys ||
            sanitizedTag != record.tag ||
            sanitizedName != record.name ||
            sanitizedSerial != record.serial ||
            sanitizedNote != record.note ||
            sanitizedStaffId != rawStaffId) {
          repairedText = true;
        }
        assetIds.add(record.id);
        assetTags.add(tag);

        final normalized = record.copyWith(
          tag: sanitizedTag,
          name: sanitizedName,
          serial: sanitizedSerial,
          note: sanitizedNote,
          assignedStaffId: sanitizedStaffId,
          clearAssignedStaffId: sanitizedStaffId == null,
        );
        if (normalized.condition == AssetCondition.assigned &&
            !staffIds.contains(normalized.assignedStaffId)) {
          repairedAssignment = true;
          return normalized.copyWith(
            condition: AssetCondition.inspection,
            clearAssignedStaffId: true,
          );
        }
        if (normalized.condition != AssetCondition.assigned &&
            normalized.assignedStaffId != null) {
          repairedAssignment = true;
          return normalized.copyWith(clearAssignedStaffId: true);
        }
        return normalized;
      },
    );

    var repairedEventStaff = false;
    final eventIds = <String>{};
    final events = _readOperationsList(
      mapped['events'],
      HanassikStore.maxAssetEvents,
      HanassikStore.maxAssetEvents + 1000,
      (item) {
        final json = HanassikStore._asStringKeyedMap(item);
        if (json == null || HanassikStore._readReference(json['id']) == null) {
          return null;
        }
        final hasUnknownKeys =
            json.keys.any((key) => !_eventKeys.contains(key));
        final rawAt = json['at'];
        if (rawAt is! String || rawAt.length > 64 || rawAt != rawAt.trim()) {
          return null;
        }
        final record = AssetEvent.tryFromJson(json);
        if (record == null) {
          return null;
        }
        final sanitizedNote = HanassikStore.trySanitizeText(
          record.note,
          maxLength: HanassikStore.maxOperationsNoteLength,
          allowNewlines: true,
        );
        if ((record.staffId != null &&
                HanassikStore._readReference(record.staffId) == null) ||
            (record.runId != null &&
                HanassikStore._readReference(record.runId) == null) ||
            sanitizedNote == null ||
            !assetIds.contains(record.assetId) ||
            !eventIds.add(record.id)) {
          return null;
        }
        if (hasUnknownKeys || sanitizedNote != record.note) {
          repairedText = true;
        }
        var normalized = record.copyWith(note: sanitizedNote);
        if (normalized.staffId != null &&
            !staffIds.contains(normalized.staffId)) {
          repairedEventStaff = true;
          normalized = normalized.copyWith(clearStaffId: true);
        }
        return normalized;
      },
    );

    return _StorageItem(
      empty.copyWith(
        staff: staff.values,
        assets: assets.values,
        events: events.values,
      ),
      staff.recovered ||
          assets.recovered ||
          events.recovered ||
          repairedText ||
          repairedAssignment ||
          repairedEventStaff,
    );
  }
}

extension OperationsStore on HanassikStore {
  List<SupportStaff> get staff => _operations.staff;
  List<AssetRecord> get assets => _operations.assets;
  List<AssetEvent> get assetEvents => _operations.events;

  Future<SupportStaff> saveStaff({
    String? id,
    required String code,
    required String name,
    String team = '',
    WorkLocation location = WorkLocation.office,
    StaffStatus status = StaffStatus.active,
    String note = '',
  }) =>
      _mutate(() async {
        final index = staff.indexWhere((record) => record.id == id);
        if (id != null && index < 0) {
          throw const OperationsException('직원 기록을 찾을 수 없습니다.');
        }

        final existingIds = {for (final entry in staff) entry.id};
        final record = SupportStaff(
          id: id ?? HanassikStore._uniqueNewId(existingIds),
          code: _operationsText(
            code,
            HanassikStore.maxStaffCodeLength,
            '직원 번호',
            requiredValue: true,
          ),
          name: _operationsText(
            name,
            HanassikStore.maxStaffNameLength,
            '이름',
            requiredValue: true,
          ),
          team: _operationsText(team, HanassikStore.maxStaffTeamLength, '부서'),
          location: location,
          status: status,
          note: _operationsNote(note),
        );
        if (staff.any((entry) =>
            entry.id != id &&
            _operationKey(entry.code) == _operationKey(record.code))) {
          throw const OperationsException('이미 등록된 직원 번호입니다.');
        }

        await _saveOperations(
          _operations.copyWith(staff: _upsertOperations(staff, index, record)),
        );
        _notifyOperationsChanged();
        return record;
      });

  Future<AssetRecord> saveAsset({
    String? id,
    required String tag,
    required String name,
    String serial = '',
    String note = '',
  }) =>
      _mutate(() async {
        final index = assets.indexWhere((record) => record.id == id);
        if (id != null && index < 0) {
          throw const OperationsException('장비 기록을 찾을 수 없습니다.');
        }

        final current = index < 0 ? null : assets[index];
        final existingAssetIds = {for (final entry in assets) entry.id};
        final existingEventIds = {for (final entry in assetEvents) entry.id};
        final record = AssetRecord(
          id: id ?? HanassikStore._uniqueNewId(existingAssetIds),
          tag: _operationsText(
            tag,
            HanassikStore.maxAssetTagLength,
            '자산 번호',
            requiredValue: true,
          ),
          name: _operationsText(
            name,
            HanassikStore.maxAssetRecordNameLength,
            '장비 이름',
            requiredValue: true,
          ),
          serial: _operationsText(
            serial,
            HanassikStore.maxAssetSerialLength,
            '일련번호',
          ),
          note: _operationsNote(note),
          condition: current?.condition ?? AssetCondition.available,
          assignedStaffId: current?.assignedStaffId,
        );
        if (assets.any((entry) =>
            entry.id != id &&
            _operationKey(entry.tag) == _operationKey(record.tag))) {
          throw const OperationsException('이미 등록된 자산 번호입니다.');
        }

        await _saveOperations(
          _operations.copyWith(
            assets: _upsertOperations(assets, index, record),
            events: current == null
                ? [
                    ...assetEvents,
                    AssetEvent(
                      id: HanassikStore._uniqueNewId(existingEventIds),
                      assetId: record.id,
                      kind: AssetEventKind.registered,
                      at: DateTime.now(),
                      note: record.note,
                    ),
                  ]
                : null,
          ),
        );
        _notifyOperationsChanged();
        return record;
      });

  Future<void> assignAsset(
    String assetId,
    String staffId, {
    String note = '',
    String? runId,
  }) =>
      _mutate(() {
        if (!staff.any((record) =>
            record.id == staffId && record.status == StaffStatus.active)) {
          throw const OperationsException('재직 중인 직원에게 장비를 지급할 수 있습니다.');
        }
        return _transitionAsset(
          assetId,
          from: const {AssetCondition.available},
          to: AssetCondition.assigned,
          kind: AssetEventKind.assigned,
          staffId: staffId,
          note: note,
          runId: runId,
        );
      });

  Future<void> checkInAsset(
    String assetId, {
    String note = '',
    String? runId,
  }) =>
      _mutate(() => _transitionAsset(
            assetId,
            from: const {AssetCondition.assigned},
            to: AssetCondition.inspection,
            kind: AssetEventKind.returned,
            note: note,
            runId: runId,
          ));

  Future<void> finishInspection(
    String assetId, {
    String note = '',
    String? runId,
  }) =>
      _mutate(() => _transitionAsset(
            assetId,
            from: const {AssetCondition.inspection},
            to: AssetCondition.available,
            kind: AssetEventKind.serviced,
            note: note,
            runId: runId,
          ));

  Future<void> retireAsset(
    String assetId, {
    String note = '',
    String? runId,
  }) =>
      _mutate(() => _transitionAsset(
            assetId,
            from: const {AssetCondition.available, AssetCondition.inspection},
            to: AssetCondition.retired,
            kind: AssetEventKind.retired,
            note: note,
            runId: runId,
          ));

  Future<void> _transitionAsset(
    String assetId, {
    required Set<AssetCondition> from,
    required AssetCondition to,
    required AssetEventKind kind,
    required String note,
    String? staffId,
    String? runId,
  }) async {
    final index = assets.indexWhere((record) => record.id == assetId);
    if (index < 0) {
      throw const OperationsException('장비 기록을 찾을 수 없습니다.');
    }

    final current = assets[index];
    if (!from.contains(current.condition)) {
      throw const OperationsException('현재 장비 상태에서는 이 작업을 할 수 없습니다.');
    }
    if (runId != null &&
        (HanassikStore._readReference(runId) == null ||
            !runs.any((run) => run.id == runId && run.assetId == assetId))) {
      throw const OperationsException('이 자산에 연결된 업무를 선택하세요.');
    }

    final existingEventIds = {for (final entry in assetEvents) entry.id};
    final record = current.copyWith(
      condition: to,
      assignedStaffId: staffId,
      clearAssignedStaffId: staffId == null,
    );
    final event = AssetEvent(
      id: HanassikStore._uniqueNewId(existingEventIds),
      assetId: assetId,
      kind: kind,
      at: DateTime.now(),
      staffId: staffId ?? current.assignedStaffId,
      runId: runId,
      note: _operationsNote(note),
    );
    await _saveOperations(
      _operations.copyWith(
        assets: _upsertOperations(assets, index, record),
        events: [...assetEvents, event],
      ),
    );
    _notifyOperationsChanged();
  }

  bool _loadOperations() {
    final stored = _readStringPreference(HanassikStore._operationsKey);
    if (stored.corrupted) {
      _operations = const _OperationsData();
      return true;
    }
    final raw = stored.value;
    if (raw == null) return false;
    if (raw.length > HanassikStore.maxOperationsStorageLength ||
        HanassikStore._exceedsJsonComplexity(
          raw,
          maxDepth: HanassikStore.maxStorageJsonDepth,
          maxTokens: HanassikStore.maxStorageJsonTokens,
        )) {
      _operations = const _OperationsData();
      return true;
    }
    try {
      final json = jsonDecode(raw);
      if (json == null) {
        _operations = const _OperationsData();
        return true;
      }
      final loaded = _OperationsData.fromStorage(json);
      var recovered = loaded.recovered;
      var data = loaded.value;

      final maxAllowedBytes = min(
        HanassikStore.maxOperationsWriteBytes,
        max(0, maxTotalStorageBytes - 4),
      );
      if (!HanassikStore._fitsSingleKeyWriteLimit(
        raw,
        maxChars: HanassikStore.maxOperationsStorageLength,
        maxBytes: maxAllowedBytes,
      )) {
        recovered = true;
      }
      final encoded = jsonEncode(data.toJson());
      if (!HanassikStore._fitsSingleKeyWriteLimit(
        encoded,
        maxChars: HanassikStore.maxOperationsStorageLength,
        maxBytes: maxAllowedBytes,
      )) {
        recovered = true;
        data = _compactOperationsToBudget(data, maxAllowedBytes);
      }

      _operations = data;
      return recovered;
    } on FormatException {
      _operations = const _OperationsData();
      return true;
    } on Error {
      _operations = const _OperationsData();
      return true;
    }
  }

  Future<void> _saveOperations(
    _OperationsData next, {
    bool allowShrinkOverBudget = false,
  }) async {
    final encoded = jsonEncode(next.toJson());
    await _saveOperationsEncoded(
      next,
      encoded,
      allowShrinkOverBudget: allowShrinkOverBudget,
    );
  }

  _OperationsData _mergeOperationsFromBackup(_OperationsData incoming) {
    final mergedStaff = [...staff];
    final staffIds = staff.map((record) => record.id).toSet();
    final staffCodes =
        staff.map((record) => _operationKey(record.code)).toSet();
    for (final record in incoming.staff) {
      if (!staffIds.add(record.id)) continue;
      if (!staffCodes.add(_operationKey(record.code))) {
        throw const OperationsException('같은 직원 번호를 사용한 다른 기록이 있습니다.');
      }
      mergedStaff.add(record);
    }

    final mergedAssets = [...assets];
    final assetIds = assets.map((record) => record.id).toSet();
    final assetTags = assets.map((record) => _operationKey(record.tag)).toSet();
    for (final record in incoming.assets) {
      if (!assetIds.add(record.id)) continue;
      if (!assetTags.add(_operationKey(record.tag))) {
        throw const OperationsException('같은 자산 번호를 사용한 다른 장비가 있습니다.');
      }
      mergedAssets.add(record);
    }

    final mergedEvents = [...assetEvents];
    final eventsById = {for (final event in assetEvents) event.id: event};
    for (final event in incoming.events) {
      if (!assetIds.contains(event.assetId)) continue;
      final existingEvent = eventsById[event.id];
      if (existingEvent != null) {
        if (!_sameAssetEvent(existingEvent, event)) {
          throw const OperationsException('같은 ID를 사용한 다른 장비 이력이 있습니다.');
        }
        continue;
      }
      eventsById[event.id] = event;
      mergedEvents.add(event);
    }

    final merged = _operations.copyWith(
      staff: mergedStaff,
      assets: mergedAssets,
      events: mergedEvents,
    );
    _checkOperationsCapacity(merged);
    return merged;
  }
}

bool _sameAssetEvent(AssetEvent first, AssetEvent second) {
  return first.id == second.id &&
      first.assetId == second.assetId &&
      first.staffId == second.staffId &&
      first.runId == second.runId &&
      first.kind == second.kind &&
      first.at.isAtSameMomentAs(second.at) &&
      first.note == second.note;
}

_OperationsData _compactOperationsToBudget(
  _OperationsData data,
  int maxAllowedBytes,
) {
  final keptStaff = List<SupportStaff>.from(data.staff);
  final keptAssets = List<AssetRecord>.from(data.assets);
  final keptEvents = List<AssetEvent>.from(data.events);

  const wrapperChars = 36; // {"staff":[],"assets":[],"events":[]}
  var totalChars = wrapperChars;
  var totalBytes = wrapperChars;

  final staffChars = <int>[];
  final staffBytes = <int>[];
  for (final record in keptStaff) {
    final encoded = jsonEncode(record.toJson());
    final chars = encoded.length;
    final bytes = HanassikStore.utf8ByteLength(encoded);
    final comma = staffChars.isNotEmpty ? 1 : 0;
    staffChars.add(chars);
    staffBytes.add(bytes);
    totalChars += chars + comma;
    totalBytes += bytes + comma;
  }

  final assetChars = <int>[];
  final assetBytes = <int>[];
  for (final record in keptAssets) {
    final encoded = jsonEncode(record.toJson());
    final chars = encoded.length;
    final bytes = HanassikStore.utf8ByteLength(encoded);
    final comma = assetChars.isNotEmpty ? 1 : 0;
    assetChars.add(chars);
    assetBytes.add(bytes);
    totalChars += chars + comma;
    totalBytes += bytes + comma;
  }

  final eventChars = <int>[];
  final eventBytes = <int>[];
  for (final record in keptEvents) {
    final encoded = jsonEncode(record.toJson());
    final chars = encoded.length;
    final bytes = HanassikStore.utf8ByteLength(encoded);
    final comma = eventChars.isNotEmpty ? 1 : 0;
    eventChars.add(chars);
    eventBytes.add(bytes);
    totalChars += chars + comma;
    totalBytes += bytes + comma;
  }

  // Drop oldest events first, then trailing assets, then trailing staff so
  // referential integrity is preserved at every step.
  var droppedEvents = 0;
  while (droppedEvents < keptEvents.length &&
      (totalChars > HanassikStore.maxOperationsStorageLength ||
          totalBytes > maxAllowedBytes)) {
    final removedChars = eventChars[droppedEvents];
    final removedBytes = eventBytes[droppedEvents];
    droppedEvents++;
    final remaining = keptEvents.length - droppedEvents;
    final comma = remaining > 0 ? 1 : 0;
    totalChars -= removedChars + comma;
    totalBytes -= removedBytes + comma;
  }
  if (droppedEvents > 0) {
    keptEvents.removeRange(0, droppedEvents);
  }

  while (keptAssets.isNotEmpty &&
      (totalChars > HanassikStore.maxOperationsStorageLength ||
          totalBytes > maxAllowedBytes)) {
    keptAssets.removeLast();
    final removedChars = assetChars.removeLast();
    final removedBytes = assetBytes.removeLast();
    final comma = assetChars.isNotEmpty ? 1 : 0;
    totalChars -= removedChars + comma;
    totalBytes -= removedBytes + comma;
  }

  while (keptStaff.isNotEmpty &&
      (totalChars > HanassikStore.maxOperationsStorageLength ||
          totalBytes > maxAllowedBytes)) {
    keptStaff.removeLast();
    final removedChars = staffChars.removeLast();
    final removedBytes = staffBytes.removeLast();
    final comma = staffChars.isNotEmpty ? 1 : 0;
    totalChars -= removedChars + comma;
    totalBytes -= removedBytes + comma;
  }

  while ((keptEvents.isNotEmpty ||
          keptAssets.isNotEmpty ||
          keptStaff.isNotEmpty) &&
      !HanassikStore._fitsSingleKeyWriteLimit(
        jsonEncode(
          _OperationsData(
            staff: keptStaff,
            assets: keptAssets,
            events: keptEvents,
          ).toJson(),
        ),
        maxChars: HanassikStore.maxOperationsStorageLength,
        maxBytes: maxAllowedBytes,
      )) {
    if (keptEvents.isNotEmpty) {
      keptEvents.removeAt(0);
    } else if (keptAssets.isNotEmpty) {
      keptAssets.removeLast();
    } else {
      keptStaff.removeLast();
    }
  }

  return _OperationsData(
    staff: List.unmodifiable(keptStaff),
    assets: List.unmodifiable(keptAssets),
    events: List.unmodifiable(keptEvents),
  );
}

_StorageList<T> _readOperationsList<T>(
  Object? raw,
  int limit,
  int scanCap,
  T? Function(Object?) read,
) {
  if (raw is! List) return _StorageList(<T>[], true);
  final values = <T>[];
  var recovered = false;
  final scanLimit = raw.length > scanCap ? scanCap : raw.length;
  if (raw.length > scanLimit) {
    recovered = true;
  }
  for (var index = 0; index < scanLimit; index++) {
    if (values.length == limit) {
      recovered = true;
      break;
    }
    final record = read(raw[index]);
    if (record == null) {
      recovered = true;
    } else {
      values.add(record);
    }
  }
  return _StorageList(values, recovered);
}

String _operationKey(String text) => text.trim().toLowerCase();

String _operationsText(
  String value,
  int limit,
  String label, {
  bool requiredValue = false,
  bool allowNewlines = false,
}) {
  final text = HanassikStore.trySanitizeText(
    value,
    maxLength: limit,
    allowNewlines: allowNewlines,
  );
  if (text == null) {
    throw OperationsException('$label 항목의 길이는 최대 $limit 글자입니다.');
  }
  if (requiredValue && text.isEmpty) {
    throw OperationsException('$label 항목을 입력하세요.');
  }
  return text;
}

String _operationsNote(String note) => _operationsText(
      note,
      HanassikStore.maxOperationsNoteLength,
      '메모',
      allowNewlines: true,
    );

List<T> _upsertOperations<T>(List<T> values, int index, T value) {
  if (index < 0) return [...values, value];
  return List.of(values)..[index] = value;
}

void _checkOperationsCapacity(_OperationsData data) {
  if (data.staff.length > HanassikStore.maxSavedStaff) {
    throw const OperationsException('직원 기록 저장 한도에 도달했습니다.');
  }
  if (data.assets.length > HanassikStore.maxSavedAssets) {
    throw const OperationsException('장비 기록 저장 한도에 도달했습니다.');
  }
  if (data.events.length > HanassikStore.maxAssetEvents) {
    throw const OperationsException('장비 이력 저장 한도에 도달했습니다.');
  }
}
