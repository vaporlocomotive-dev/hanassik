enum StaffStatus { active, departed }

enum AssetCondition { available, assigned, inspection, retired }

enum WorkLocation { office, remote, hybrid }

enum AssetEventKind { registered, assigned, returned, serviced, retired }

class SupportStaff {
  const SupportStaff({
    required this.id,
    required this.code,
    required this.name,
    this.team = '',
    this.location = WorkLocation.office,
    this.status = StaffStatus.active,
    this.note = '',
  });

  final String id;
  final String code;
  final String name;
  final String team;
  final WorkLocation location;
  final StaffStatus status;
  final String note;

  SupportStaff copyWith({
    String? code,
    String? name,
    String? team,
    WorkLocation? location,
    StaffStatus? status,
    String? note,
  }) {
    return SupportStaff(
      id: id,
      code: code ?? this.code,
      name: name ?? this.name,
      team: team ?? this.team,
      location: location ?? this.location,
      status: status ?? this.status,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'team': team,
        'location': location.name,
        'status': status.name,
        'note': note,
      };

  static SupportStaff? tryFromJson(Object? value) {
    if (value is! Map) return null;
    final id = _requiredText(value['id']);
    final code = _requiredText(value['code']);
    final name = _requiredText(value['name']);
    final team = value['team'] ?? '';
    final location = _enumByName(WorkLocation.values, value['location']);
    final status = _enumByName(StaffStatus.values, value['status']);
    final note = value['note'] ?? '';
    if (id == null ||
        code == null ||
        name == null ||
        team is! String ||
        location == null ||
        status == null ||
        note is! String) {
      return null;
    }
    return SupportStaff(
      id: id,
      code: code,
      name: name,
      team: team,
      location: location,
      status: status,
      note: note,
    );
  }
}

class AssetRecord {
  const AssetRecord({
    required this.id,
    required this.tag,
    required this.name,
    this.serial = '',
    this.note = '',
    this.condition = AssetCondition.available,
    this.assignedStaffId,
  });

  final String id;
  final String tag;
  final String name;
  final String serial;
  final String note;
  final AssetCondition condition;
  final String? assignedStaffId;

  AssetRecord copyWith({
    String? tag,
    String? name,
    String? serial,
    String? note,
    AssetCondition? condition,
    String? assignedStaffId,
    bool clearAssignedStaffId = false,
  }) {
    return AssetRecord(
      id: id,
      tag: tag ?? this.tag,
      name: name ?? this.name,
      serial: serial ?? this.serial,
      note: note ?? this.note,
      condition: condition ?? this.condition,
      assignedStaffId:
          clearAssignedStaffId ? null : assignedStaffId ?? this.assignedStaffId,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'tag': tag,
        'name': name,
        'serial': serial,
        'note': note,
        'condition': condition.name,
        'assignedStaffId': assignedStaffId,
      };

  static AssetRecord? tryFromJson(Object? value) {
    if (value is! Map) return null;
    final id = _requiredText(value['id']);
    final tag = _requiredText(value['tag']);
    final name = _requiredText(value['name']);
    final serial = value['serial'] ?? '';
    final note = value['note'] ?? '';
    final condition = _enumByName(AssetCondition.values, value['condition']);
    final rawStaffId = value['assignedStaffId'];
    final assignedStaffId = _requiredText(rawStaffId);
    if (id == null ||
        tag == null ||
        name == null ||
        serial is! String ||
        note is! String ||
        condition == null ||
        (rawStaffId != null && assignedStaffId == null)) {
      return null;
    }
    return AssetRecord(
      id: id,
      tag: tag,
      name: name,
      serial: serial,
      note: note,
      condition: condition,
      assignedStaffId: assignedStaffId,
    );
  }
}

class AssetEvent {
  const AssetEvent({
    required this.id,
    required this.assetId,
    required this.kind,
    required this.at,
    this.staffId,
    this.runId,
    this.note = '',
  });

  final String id;
  final String assetId;
  final String? staffId;
  final String? runId;
  final AssetEventKind kind;
  final DateTime at;
  final String note;

  AssetEvent copyWith({
    String? staffId,
    String? runId,
    AssetEventKind? kind,
    DateTime? at,
    String? note,
    bool clearStaffId = false,
    bool clearRunId = false,
  }) {
    return AssetEvent(
      id: id,
      assetId: assetId,
      staffId: clearStaffId ? null : staffId ?? this.staffId,
      runId: clearRunId ? null : runId ?? this.runId,
      kind: kind ?? this.kind,
      at: at ?? this.at,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'assetId': assetId,
        'staffId': staffId,
        'runId': runId,
        'kind': kind.name,
        'at': at.toUtc().toIso8601String(),
        'note': note,
      };

  static AssetEvent? tryFromJson(Object? value) {
    if (value is! Map) return null;
    final id = _requiredText(value['id']);
    final assetId = _requiredText(value['assetId']);
    final rawStaffId = value['staffId'];
    final rawRunId = value['runId'];
    final staffId = _requiredText(rawStaffId);
    final runId = _requiredText(rawRunId);
    final kind = _enumByName(AssetEventKind.values, value['kind']);
    final rawAt = value['at'];
    final at = rawAt is String ? DateTime.tryParse(rawAt) : null;
    final note = value['note'] ?? '';
    if (id == null ||
        assetId == null ||
        (rawStaffId != null && staffId == null) ||
        (rawRunId != null && runId == null) ||
        kind == null ||
        at == null ||
        note is! String) {
      return null;
    }
    return AssetEvent(
      id: id,
      assetId: assetId,
      staffId: staffId,
      runId: runId,
      kind: kind,
      at: at,
      note: note,
    );
  }
}

String? _requiredText(Object? value) =>
    value is String && value.trim().isNotEmpty ? value : null;

T? _enumByName<T extends Enum>(List<T> values, Object? name) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  return null;
}
