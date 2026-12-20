import 'dart:convert';
import 'dart:typed_data';

class WorkTemplate {
  WorkTemplate({
    required this.id,
    required this.title,
    required List<String> steps,
  }) : steps = List<String>.unmodifiable(steps);

  final String id;
  final String title;
  final List<String> steps;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'steps': steps,
    };
  }

  factory WorkTemplate.fromJson(Map<String, dynamic> json) {
    return WorkTemplate(
      id: _readString(json['id']),
      title: _readString(json['title']),
      steps: _readStringList(json['steps']),
    );
  }
}

class WorkAttachment {
  WorkAttachment({
    required this.id,
    required this.name,
    required this.dataBase64,
    this.mimeType,
  });

  final String id;
  final String name;
  final String dataBase64;
  final String? mimeType;

  bool get isImage => mimeType?.startsWith('image/') ?? false;

  Uint8List get bytes {
    if (validatedDecodedLength(dataBase64) == null) {
      throw const FormatException('Invalid canonical base64 attachment data.');
    }
    return base64Decode(dataBase64);
  }

  int get byteLength {
    final length = validatedDecodedLength(dataBase64);
    if (length == null) {
      throw const FormatException('Invalid canonical base64 attachment data.');
    }
    return length;
  }

  static int? validatedDecodedLength(
    String value, {
    int? maxDecodedBytes,
  }) {
    final length = value.length;
    if (length == 0 || (length & 3) != 0) {
      return null;
    }
    if (maxDecodedBytes != null) {
      if (maxDecodedBytes <= 0) {
        return null;
      }
      final maxEncodedLength = 4 * ((maxDecodedBytes + 2) ~/ 3);
      if (length > maxEncodedLength) {
        return null;
      }
    }

    var padding = 0;
    if (value.codeUnitAt(length - 1) == 0x3D) {
      padding = 1;
      if (value.codeUnitAt(length - 2) == 0x3D) {
        padding = 2;
      }
    }

    final decodedLength = (length ~/ 4) * 3 - padding;
    if (decodedLength <= 0 ||
        (maxDecodedBytes != null && decodedLength > maxDecodedBytes)) {
      return null;
    }

    final dataEnd = length - padding;
    for (var i = 0; i < dataEnd; i++) {
      if (_base64Sextet(value.codeUnitAt(i)) < 0) {
        return null;
      }
    }

    if (padding == 1) {
      final lastSextet = _base64Sextet(value.codeUnitAt(dataEnd - 1));
      if ((lastSextet & 0x03) != 0) {
        return null;
      }
    } else if (padding == 2) {
      final lastSextet = _base64Sextet(value.codeUnitAt(dataEnd - 1));
      if ((lastSextet & 0x0F) != 0) {
        return null;
      }
    }

    return decodedLength;
  }

  WorkAttachment copyWith({
    String? id,
    String? name,
    String? dataBase64,
    String? mimeType,
    bool clearMimeType = false,
  }) {
    return WorkAttachment(
      id: id ?? this.id,
      name: name ?? this.name,
      dataBase64: dataBase64 ?? this.dataBase64,
      mimeType: clearMimeType ? null : mimeType ?? this.mimeType,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'dataBase64': dataBase64,
      'mimeType': mimeType,
    };
  }

  factory WorkAttachment.fromJson(Map<String, dynamic> json) {
    return WorkAttachment(
      id: _readString(json['id']),
      name: _readString(json['name']),
      dataBase64: _readString(json['dataBase64']),
      mimeType: _readNullableString(json['mimeType']),
    );
  }
}

enum RunPriority {
  low('낮음'),
  normal('보통'),
  high('높음'),
  urgent('긴급');

  const RunPriority(this.label);

  final String label;

  static RunPriority fromStored(Object? value) => values.firstWhere(
        (priority) => priority.name == value,
        orElse: () => normal,
      );
}

enum TroubleshootingStage {
  symptom('증상'),
  diagnosis('진단'),
  action('조치'),
  outcome('결과');

  const TroubleshootingStage(this.label);

  final String label;
}

class TroubleshootingEntry {
  const TroubleshootingEntry({
    required this.id,
    required this.stage,
    required this.text,
    required this.at,
  });

  final String id;
  final TroubleshootingStage stage;
  final String text;
  final DateTime at;

  Map<String, dynamic> toJson() => {
        'id': id,
        'stage': stage.name,
        'text': text,
        'at': at.toUtc().toIso8601String(),
      };

  static TroubleshootingEntry? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final mapped = <String, dynamic>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) return null;
      mapped[key] = entry.value;
    }
    final id = _readNullableString(mapped['id']);
    final text = _readNullableString(mapped['text']);
    final at = DateTime.tryParse(_readString(mapped['at']));
    if (id == null || text == null || at == null) return null;
    for (final stage in TroubleshootingStage.values) {
      if (stage.name == mapped['stage']) {
        return TroubleshootingEntry(id: id, stage: stage, text: text, at: at);
      }
    }
    return null;
  }
}

class WorkRun {
  WorkRun({
    required this.id,
    required this.title,
    required this.templateTitle,
    required List<String> steps,
    required List<bool> checked,
    required this.startedAt,
    List<WorkAttachment> attachments = const [],
    List<TroubleshootingEntry> troubleshooting = const [],
    this.note = '',
    this.ticketId = '',
    this.requester = '',
    this.asset = '',
    this.staffId,
    this.assetId,
    this.priority = RunPriority.normal,
    bool isWaiting = false,
    this.endedAt,
  })  : _isWaiting = isWaiting,
        steps = List<String>.unmodifiable(steps),
        checked = List<bool>.unmodifiable(_fitChecked(checked, steps.length)),
        attachments = List<WorkAttachment>.unmodifiable(attachments),
        troubleshooting =
            List<TroubleshootingEntry>.unmodifiable(troubleshooting);

  final String id;
  final String title;
  final String templateTitle;
  final String note;
  final String ticketId;
  final String requester;
  final String asset;
  final String? staffId;
  final String? assetId;
  final RunPriority priority;
  final bool _isWaiting;
  final List<String> steps;
  final List<bool> checked;
  final List<WorkAttachment> attachments;
  final List<TroubleshootingEntry> troubleshooting;
  final DateTime startedAt;
  final DateTime? endedAt;

  int get completedCount {
    var count = 0;
    final length =
        checked.length < steps.length ? checked.length : steps.length;
    for (var index = 0; index < length; index++) {
      if (checked[index]) {
        count++;
      }
    }
    return count;
  }

  int get remainingCount => steps.length - completedCount;

  int? get nextUncheckedIndex {
    for (var index = 0; index < steps.length; index++) {
      if (!checked[index]) {
        return index;
      }
    }

    return null;
  }

  double get progress {
    if (steps.isEmpty) {
      return 0;
    }
    return completedCount / steps.length;
  }

  bool get isDone => steps.isNotEmpty && completedCount == steps.length;

  bool get isWaiting => _isWaiting && !isDone;

  String get statusLabel => isDone ? '완료' : (isWaiting ? '대기' : '진행 중');

  WorkRun copyWith({
    String? title,
    String? note,
    String? ticketId,
    String? requester,
    String? asset,
    String? staffId,
    String? assetId,
    bool clearStaffLink = false,
    bool clearAssetLink = false,
    RunPriority? priority,
    bool? isWaiting,
    List<bool>? checked,
    List<WorkAttachment>? attachments,
    List<TroubleshootingEntry>? troubleshooting,
    DateTime? endedAt,
    bool clearEndedAt = false,
  }) {
    return WorkRun(
      id: id,
      title: title ?? this.title,
      templateTitle: templateTitle,
      note: note ?? this.note,
      ticketId: ticketId ?? this.ticketId,
      requester: requester ?? this.requester,
      asset: asset ?? this.asset,
      staffId: clearStaffLink ? null : staffId ?? this.staffId,
      assetId: clearAssetLink ? null : assetId ?? this.assetId,
      priority: priority ?? this.priority,
      isWaiting: isWaiting ?? this.isWaiting,
      steps: steps,
      checked: checked ?? this.checked,
      attachments: attachments ?? this.attachments,
      troubleshooting: troubleshooting ?? this.troubleshooting,
      startedAt: startedAt,
      endedAt: clearEndedAt ? null : endedAt ?? this.endedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'templateTitle': templateTitle,
      'note': note,
      'ticketId': ticketId,
      'requester': requester,
      'asset': asset,
      if (staffId != null) 'staffId': staffId,
      if (assetId != null) 'assetId': assetId,
      'priority': priority.name,
      'isWaiting': isWaiting,
      'steps': steps,
      'checked': checked,
      'attachments':
          attachments.map((attachment) => attachment.toJson()).toList(),
      if (troubleshooting.isNotEmpty)
        'troubleshooting':
            troubleshooting.map((entry) => entry.toJson()).toList(),
      'startedAt': startedAt.toUtc().toIso8601String(),
      'endedAt': endedAt?.toUtc().toIso8601String(),
    };
  }

  factory WorkRun.fromJson(Map<String, dynamic> json) {
    final steps = _readStringList(json['steps']);
    final rawChecked = _readBoolList(json['checked']);
    final templateTitle = _readString(json['templateTitle']);
    final title = _readString(json['title']);
    final checked = List<bool>.generate(
      steps.length,
      (index) => index < rawChecked.length ? rawChecked[index] : false,
    );
    final startedAt =
        DateTime.tryParse(_readString(json['startedAt'])) ?? DateTime.now();
    var endedAt = DateTime.tryParse(_readString(json['endedAt']));
    final isDone = steps.isNotEmpty && checked.every((item) => item);
    if (!isDone) {
      endedAt = null;
    } else if (endedAt != null && endedAt.isBefore(startedAt)) {
      endedAt = startedAt;
    }

    return WorkRun(
      id: _readString(json['id']),
      title: title.isEmpty ? templateTitle : title,
      templateTitle: templateTitle,
      note: _readString(json['note']),
      ticketId: _readString(json['ticketId']),
      requester: _readString(json['requester']),
      asset: _readString(json['asset']),
      staffId: _readNullableString(json['staffId']),
      assetId: _readNullableString(json['assetId']),
      priority: RunPriority.fromStored(json['priority']),
      isWaiting: json['isWaiting'] == true,
      steps: steps,
      checked: checked,
      attachments: _readAttachmentList(json['attachments']),
      troubleshooting: switch (json['troubleshooting']) {
        final List entries =>
          entries.map(TroubleshootingEntry.tryFromJson).nonNulls.toList(),
        _ => const [],
      },
      startedAt: startedAt,
      endedAt: endedAt,
    );
  }
}

String _readString(Object? value) {
  if (value is String) {
    return value.trim();
  }
  return '';
}

String? _readNullableString(Object? value) {
  if (value is String) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
  return null;
}

List<String> _readStringList(Object? value) {
  if (value is! List) {
    return [];
  }

  return value
      .whereType<String>()
      .map((text) => text.trim())
      .where((text) => text.isNotEmpty)
      .toList();
}

List<WorkAttachment> _readAttachmentList(Object? value) {
  if (value is! List) {
    return [];
  }

  final attachments = <WorkAttachment>[];
  final seenIds = <String>{};
  for (final item in value) {
    if (item is! Map) {
      continue;
    }
    final mapped = <String, dynamic>{};
    var validKeys = true;
    for (final entry in item.entries) {
      final key = entry.key;
      if (key is! String) {
        validKeys = false;
        break;
      }
      mapped[key] = entry.value;
    }
    if (!validKeys) {
      continue;
    }
    final attachment = WorkAttachment.fromJson(mapped);
    if (attachment.id.isEmpty ||
        attachment.name.isEmpty ||
        WorkAttachment.validatedDecodedLength(attachment.dataBase64) == null ||
        !seenIds.add(attachment.id)) {
      continue;
    }
    attachments.add(attachment);
  }
  return attachments;
}

int _base64Sextet(int codeUnit) {
  if (codeUnit >= 0x41 && codeUnit <= 0x5A) {
    return codeUnit - 0x41;
  }
  if (codeUnit >= 0x61 && codeUnit <= 0x7A) {
    return codeUnit - 0x61 + 26;
  }
  if (codeUnit >= 0x30 && codeUnit <= 0x39) {
    return codeUnit - 0x30 + 52;
  }
  if (codeUnit == 0x2B) {
    return 62;
  }
  if (codeUnit == 0x2F) {
    return 63;
  }
  return -1;
}

List<bool> _readBoolList(Object? value) {
  if (value is! List) {
    return [];
  }

  return value.whereType<bool>().toList();
}

List<bool> _fitChecked(List<bool> checked, int length) {
  if (checked.length == length) {
    return List<bool>.from(checked);
  }

  if (checked.length > length) {
    return checked.take(length).toList();
  }

  return [
    ...checked,
    ...List<bool>.filled(length - checked.length, false),
  ];
}
