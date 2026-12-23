import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpdesk_templates.dart';
import 'models.dart';
import 'operations_models.dart';

part 'operations_store.dart';

class ImageHeaderInspection {
  const ImageHeaderInspection._({
    required this.isRecognizedImage,
    required this.isValid,
    this.mimeType,
    this.width = 0,
    this.height = 0,
    this.frameCount = 0,
    this.durationMs = 0,
    this.totalPixels = 0,
    this.swapsDisplayDimensions = false,
  });

  const ImageHeaderInspection.notImage()
      : this._(isRecognizedImage: false, isValid: false);

  const ImageHeaderInspection.invalid(String mimeType)
      : this._(isRecognizedImage: true, isValid: false, mimeType: mimeType);

  const ImageHeaderInspection.valid({
    required String mimeType,
    required int width,
    required int height,
    int frameCount = 1,
    int durationMs = 0,
    int? totalPixels,
    bool swapsDisplayDimensions = false,
  }) : this._(
          isRecognizedImage: true,
          isValid: true,
          mimeType: mimeType,
          width: width,
          height: height,
          frameCount: frameCount,
          durationMs: durationMs,
          totalPixels: totalPixels ?? width * height,
          swapsDisplayDimensions: swapsDisplayDimensions,
        );

  final bool isRecognizedImage;
  final bool isValid;
  final String? mimeType;
  final int width;
  final int height;
  final int frameCount;
  final int durationMs;
  final int totalPixels;
  final bool swapsDisplayDimensions;

  int get pixelCount => width * height;
  int get displayWidth => swapsDisplayDimensions ? height : width;
  int get displayHeight => swapsDisplayDimensions ? width : height;
}

class HanassikStore extends ChangeNotifier {
  static const _templatesKey = 'hanassik.templates';
  static const _runsKey = 'hanassik.runs';
  static const _hasSeededDefaultsKey = 'hanassik.hasSeededDefaults';
  static const _operationsKey = 'hanassik.operations';
  static const _backupVersion = 2;

  static const maxTitleLength = 80;
  static const maxStepLength = 160;
  static const maxRunNoteLength = 1000;
  static const maxTicketIdLength = 40;
  static const maxRequesterLength = 80;
  static const maxAssetLength = 80;
  static const maxAttachmentNameLength = 120;
  static const maxMimeTypeLength = 128;
  static const maxIdLength = 128;
  static const maxRawTextScanLength = 4096;
  static const maxStepsPerTemplate = 20;
  static const maxAttachmentsPerRun = 5;
  static const maxAttachmentBytes = 2 * 1024 * 1024;
  static const maxAttachmentEncodedLength = 4 * ((maxAttachmentBytes + 2) ~/ 3);
  static const maxTotalAttachmentBytes = 20 * 1024 * 1024;
  static const maxTotalAttachmentEncodedBytes =
      4 * ((maxTotalAttachmentBytes + 2) ~/ 3);
  static const maxImageDimension = 4096;
  static const maxImagePixels = 16000000;
  static const maxImagePixelsPerRun = 32000000;
  static const maxImageFrames = 60;
  static const maxImageDurationMs = 15000;
  static const maxGifSubBlocks = 16384;
  static const maxPreviewWidth = 396;
  static const maxPreviewHeight = 258;
  static const maxSavedTemplates = 100;
  static const maxSavedRuns = 100;
  static const maxStaffCodeLength = 40;
  static const maxStaffNameLength = 80;
  static const maxStaffTeamLength = 80;
  static const maxAssetTagLength = 80;
  static const maxAssetRecordNameLength = 80;
  static const maxAssetSerialLength = 80;
  static const maxOperationsNoteLength = 600;
  static const maxSavedStaff = 500;
  static const maxSavedAssets = 500;
  static const maxAssetEvents = 6000;
  static const maxTroubleshootingTextLength = 600;
  static const maxTroubleshootingEntries = 30;
  static const _maxReferenceLength = 128;
  static const maxBackupBytes = 64 * 1024 * 1024;
  static const maxStorageJsonDepth = 16;
  static const maxBackupJsonTokens = 200000;
  static const maxStorageJsonTokens = 250000;
  static const maxTemplatesStorageLength = 4 * 1024 * 1024;
  static const maxRunsStorageLength = 48 * 1024 * 1024;
  static const maxOperationsStorageLength = 8 * 1024 * 1024;
  static const maxTemplatesWriteBytes = 2 * 1024 * 1024;
  static const maxRunsWriteBytes = 32 * 1024 * 1024;
  static const maxOperationsWriteBytes = 4 * 1024 * 1024;
  static const maxWebTotalStorageBytes = 4 * 1024 * 1024;
  static const maxNativeTotalStorageBytes = 34 * 1024 * 1024;
  static const maxJsonObjectFields = 32;
  static const maxDecodedListItems = 500;
  static const maxRawStepsPerEntry = 100;
  static const maxRawAttachmentsPerEntry = 50;
  static const allowedNonImageMimeTypes = <String>{
    'application/pdf',
    'text/plain',
    'text/csv',
  };
  static const _backupKeys = <String>{
    'format',
    'version',
    'templates',
    'runs',
    'operations',
  };
  static const _templateKeys = <String>{'id', 'title', 'steps'};
  static const _runKeys = <String>{
    'id',
    'title',
    'templateTitle',
    'note',
    'ticketId',
    'requester',
    'asset',
    'staffId',
    'assetId',
    'priority',
    'isWaiting',
    'steps',
    'checked',
    'attachments',
    'troubleshooting',
    'startedAt',
    'endedAt',
  };
  static const _attachmentKeys = <String>{
    'id',
    'name',
    'dataBase64',
    'mimeType',
  };
  static const _troubleshootingKeys = <String>{
    'id',
    'stage',
    'text',
    'at',
  };

  static final RegExp _dotOnlyName = RegExp(r'^\.+$');

  static int encodedBase64Length(int byteLength) =>
      byteLength <= 0 ? 0 : 4 * ((byteLength + 2) ~/ 3);

  static String createAttachmentId() => _newId();

  HanassikStore(
    this._preferences, {
    int? maxTotalStorageBytes,
  }) : maxTotalStorageBytes =
            _resolveMaxTotalStorageBytes(maxTotalStorageBytes);

  final SharedPreferences _preferences;
  final int maxTotalStorageBytes;
  Future<void> _pendingWrite = Future<void>.value();
  _OperationsData _operations = const _OperationsData();
  final List<WorkTemplate> templates = [];
  final List<WorkRun> runs = [];
  bool recoveredFromStorage = false;

  static int _resolveMaxTotalStorageBytes(int? override) {
    const platformDefault =
        kIsWeb ? maxWebTotalStorageBytes : maxNativeTotalStorageBytes;
    if (override == null || override <= 0) {
      return platformDefault;
    }
    return override < platformDefault ? override : platformDefault;
  }

  bool get hasMissingHelpdeskTemplates => helpdeskTemplates.any(
        (preset) => templates.every((template) => template.id != preset.id),
      );

  int get totalAttachmentEncodedBytes => _totalAttachmentEncodedBytesFor(runs);

  int get remainingAttachmentEncodedBytes {
    final remaining =
        maxTotalAttachmentEncodedBytes - totalAttachmentEncodedBytes;
    return remaining > 0 ? remaining : 0;
  }

  int get remainingRunsPayloadBytes {
    final templatesRaw = _readStringPreference(_templatesKey).value;
    final templatesBytes = templatesRaw != null
        ? utf8ByteLength(templatesRaw)
        : (templates.isEmpty ? 0 : utf8ByteLength(_encodeTemplates(templates)));
    final operationsRaw = _readStringPreference(_operationsKey).value;
    final operationsBytes = operationsRaw != null
        ? utf8ByteLength(operationsRaw)
        : (_operations.isEmpty
            ? 0
            : utf8ByteLength(jsonEncode(_operations.toJson())));
    final runsRaw = _readStringPreference(_runsKey).value;
    final runsBytes = runsRaw != null
        ? utf8ByteLength(runsRaw)
        : utf8ByteLength(_encodeRuns(runs));
    final allowedRunsBytes = min(
      maxRunsWriteBytes,
      max(0, maxTotalStorageBytes - templatesBytes - operationsBytes),
    );
    final remaining = allowedRunsBytes - runsBytes;
    return remaining > 0 ? remaining : 0;
  }

  static int _totalAttachmentEncodedBytesFor(List<WorkRun> runs) =>
      runs.fold<int>(
        0,
        (total, run) =>
            total +
            run.attachments.fold<int>(
              0,
              (sum, attachment) => sum + attachment.dataBase64.length,
            ),
      );

  static Future<HanassikStore> load({int? maxTotalStorageBytes}) async {
    final preferences = await SharedPreferences.getInstance();
    final store = HanassikStore(
      preferences,
      maxTotalStorageBytes: maxTotalStorageBytes,
    );
    final seededFlag = store._readBoolPreference(_hasSeededDefaultsKey);
    final hasSeededDefaults = seededFlag.value;
    final recoveredSeededFlag = seededFlag.corrupted;
    final hasStoredTemplates = preferences.containsKey(_templatesKey);
    final shouldSeedDefault = !hasSeededDefaults && !hasStoredTemplates;

    final operationsRaw = store._readStringPreference(_operationsKey).value;
    final operationsRawBytes =
        operationsRaw == null ? 0 : utf8ByteLength(operationsRaw);
    final recoveredOperations = store._loadOperations();
    final operationsEncoded =
        recoveredOperations ? jsonEncode(store._operations.toJson()) : null;
    final operationsOnDiskBytes = recoveredOperations
        ? utf8ByteLength(operationsEncoded!)
        : operationsRawBytes;

    final templatesRaw = store._readStringPreference(_templatesKey).value;
    final templatesRawBytes =
        templatesRaw == null ? 0 : utf8ByteLength(templatesRaw);
    final recoveredTemplates =
        store._loadTemplates(reservedBytes: operationsOnDiskBytes);

    var seededDefaultTemplates = false;
    if (shouldSeedDefault) {
      final maxSeedBytes = min(
        maxTemplatesWriteBytes,
        max(0, store.maxTotalStorageBytes - operationsOnDiskBytes - 2),
      );
      final seeded = <WorkTemplate>[];
      for (final preset in helpdeskTemplates) {
        final candidate = [...seeded, preset];
        final encoded = _encodeTemplates(candidate);
        if (!_fitsSingleKeyWriteLimit(
          encoded,
          maxChars: maxTemplatesStorageLength,
          maxBytes: maxSeedBytes,
        )) {
          break;
        }
        seeded.add(preset);
      }
      if (seeded.isNotEmpty) {
        store.templates.addAll(seeded);
        seededDefaultTemplates = true;
      }
    }

    final templatesNeedsWrite = recoveredTemplates || seededDefaultTemplates;
    final templatesEncoded = _encodeTemplates(store.templates);
    final templatesEncodedBytes = utf8ByteLength(templatesEncoded);
    final templatesOnDiskBytes =
        templatesNeedsWrite ? templatesEncodedBytes : templatesRawBytes;

    final runsRaw = store._readStringPreference(_runsKey).value;
    final runsRawBytes = runsRaw == null ? 0 : utf8ByteLength(runsRaw);
    final recoveredRunData = store._loadRuns(
      reservedBytes: operationsOnDiskBytes + templatesOnDiskBytes,
    );
    final repairedLinks = store._repairWorkLinks();
    var recoveredRuns = recoveredRunData || repairedLinks.runs;
    final finalRecoveredOperations =
        recoveredOperations || repairedLinks.operations;
    var finalOperationsEncoded = finalRecoveredOperations
        ? jsonEncode(store._operations.toJson())
        : null;
    var finalOperationsOnDiskBytes = finalRecoveredOperations
        ? utf8ByteLength(finalOperationsEncoded!)
        : operationsRawBytes;
    if (finalRecoveredOperations && finalOperationsEncoded != null) {
      final runsOnDiskBytes = recoveredRuns
          ? utf8ByteLength(_encodeRuns(store.runs))
          : runsRawBytes;
      final maxAllowedOpsBytes = min(
        maxOperationsWriteBytes,
        max(
          0,
          store.maxTotalStorageBytes - templatesOnDiskBytes - runsOnDiskBytes,
        ),
      );
      if (!_fitsSingleKeyWriteLimit(
        finalOperationsEncoded,
        maxChars: maxOperationsStorageLength,
        maxBytes: maxAllowedOpsBytes,
      )) {
        final prevStaffCount = store._operations.staff.length;
        final prevAssetCount = store._operations.assets.length;
        store._operations = _compactOperationsToBudget(
          store._operations,
          maxAllowedOpsBytes,
        );
        if (store._operations.staff.length != prevStaffCount ||
            store._operations.assets.length != prevAssetCount) {
          final postCompactRepairs = store._repairWorkLinks();
          recoveredRuns = recoveredRuns || postCompactRepairs.runs;
        }
        finalOperationsEncoded = jsonEncode(store._operations.toJson());
        finalOperationsOnDiskBytes = utf8ByteLength(finalOperationsEncoded);
      }
    }

    store.recoveredFromStorage = finalRecoveredOperations ||
        recoveredTemplates ||
        recoveredRuns ||
        recoveredSeededFlag;

    final pendingWrites = <_PendingRecoveryWrite>[];
    if (finalRecoveredOperations && finalOperationsEncoded != null) {
      final opsEncodedToWrite = finalOperationsEncoded;
      pendingWrites.add(
        _PendingRecoveryWrite(
          delta: finalOperationsOnDiskBytes - operationsRawBytes,
          write: () => store._saveOperationsEncoded(
            store._operations,
            opsEncodedToWrite,
            allowShrinkOverBudget: true,
          ),
        ),
      );
    }
    if (templatesNeedsWrite) {
      pendingWrites.add(
        _PendingRecoveryWrite(
          delta: templatesEncodedBytes - templatesRawBytes,
          write: () => store._saveTemplates(
            store.templates,
            allowShrinkOverBudget: recoveredTemplates,
          ),
        ),
      );
    }
    if (recoveredRuns) {
      final runsEncoded = _encodeRuns(store.runs);
      final runsEncodedBytes = utf8ByteLength(runsEncoded);
      pendingWrites.add(
        _PendingRecoveryWrite(
          delta: runsEncodedBytes - runsRawBytes,
          write: () => store._saveEncodedRuns(
            runsEncoded,
            allowShrinkOverBudget: true,
          ),
        ),
      );
    }

    // Write shrinking keys before growing keys so total stored bytes never
    // transiently exceed maxTotalStorageBytes during recovery.
    pendingWrites.sort((a, b) => a.delta.compareTo(b.delta));
    for (final entry in pendingWrites) {
      await entry.write();
    }

    if (!hasSeededDefaults || recoveredSeededFlag) {
      if (!store._isSeededFlagTrue()) {
        await preferences.setBool(_hasSeededDefaultsKey, true);
      }
    }

    return store;
  }

  void _notifyOperationsChanged() => notifyListeners();

  SupportStaff? staffById(String? id) =>
      _operations.staff.where((person) => person.id == id).firstOrNull;

  AssetRecord? assetById(String? id) =>
      _operations.assets.where((asset) => asset.id == id).firstOrNull;

  ({bool runs, bool operations}) _repairWorkLinks() {
    var recoveredRuns = false;
    for (var index = 0; index < runs.length; index++) {
      final run = runs[index];
      final clearStaff = run.staffId != null && staffById(run.staffId) == null;
      final clearAsset = run.assetId != null && assetById(run.assetId) == null;
      if (clearStaff || clearAsset) {
        runs[index] = run.copyWith(
          clearStaffLink: clearStaff,
          clearAssetLink: clearAsset,
        );
        recoveredRuns = true;
      }
    }

    var recoveredOperations = false;
    final runsById = {for (final run in runs) run.id: run};
    final repairedEvents = <AssetEvent>[];
    for (final event in _operations.events) {
      final runId = event.runId;
      if (runId != null) {
        final run = runsById[runId];
        if (run == null || run.assetId != event.assetId) {
          repairedEvents.add(event.copyWith(clearRunId: true));
          recoveredOperations = true;
          continue;
        }
      }
      repairedEvents.add(event);
    }
    if (recoveredOperations) {
      _operations = _operations.copyWith(events: repairedEvents);
    }
    return (runs: recoveredRuns, operations: recoveredOperations);
  }

  Future<int> addHelpdeskTemplates() => _mutate(() async {
        final existingIds = templates.map((template) => template.id).toSet();
        final additions = helpdeskTemplates
            .where((preset) => !existingIds.contains(preset.id))
            .toList();
        if (additions.isEmpty) return 0;

        final nextTemplates = [...templates, ...additions];
        _checkBackupCapacity(nextTemplates.length, runs.length);
        await _saveTemplates(nextTemplates);
        templates.addAll(additions);
        notifyListeners();
        return additions.length;
      });

  Uint8List exportBackup() {
    final bytes = JsonUtf8Encoder().convert({
      'format': 'hanassik',
      'version': _backupVersion,
      'templates': templates.map((template) => template.toJson()).toList(),
      'runs': runs.map((run) => run.toJson()).toList(),
      'operations': _operations.toJson(),
    });
    if (bytes.length > maxBackupBytes) {
      throw const FormatException('백업 파일 용량 한도를 초과했습니다.');
    }
    return bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  }

  Future<({int templates, int runs, int staff, int assets})> importBackup(
    Uint8List bytes,
  ) =>
      _mutate(() async {
        const invalid = FormatException('지원되는 하나씩 백업 파일을 선택하세요.');
        if (bytes.length > maxBackupBytes) {
          throw const FormatException('백업 파일 용량 한도를 초과했습니다.');
        }
        final String decodedText;
        try {
          decodedText = utf8.decode(bytes);
        } on FormatException {
          throw invalid;
        }
        if (_exceedsJsonComplexity(
          decodedText,
          maxDepth: maxStorageJsonDepth,
          maxTokens: maxBackupJsonTokens,
        )) {
          throw invalid;
        }
        final Map<String, dynamic>? backup;
        try {
          backup = _asStringKeyedMap(jsonDecode(decodedText));
        } on FormatException {
          throw invalid;
        } on Error {
          throw invalid;
        }
        if (backup == null ||
            backup.keys.any((key) => !_backupKeys.contains(key))) {
          throw invalid;
        }
        final rawTemplates = backup['templates'];
        final rawRuns = backup['runs'];
        final version = backup['version'];
        if (backup['format'] != 'hanassik' ||
            (version != 1 && version != _backupVersion) ||
            rawTemplates is! List ||
            rawRuns is! List) {
          throw invalid;
        }
        _checkBackupCapacity(rawTemplates.length, rawRuns.length);
        final rawOperations = backup['operations'];
        if (version == _backupVersion && rawOperations is! Map) throw invalid;
        if (version == 1 && rawOperations != null) throw invalid;
        final incomingOperations = _OperationsData.fromStorage(
          version == _backupVersion ? rawOperations : null,
        );
        if (incomingOperations.recovered) throw invalid;
        final nextOperations =
            _mergeOperationsFromBackup(incomingOperations.value);
        final importedStaff = nextOperations.staff.length - staff.length;
        final importedAssets = nextOperations.assets.length - assets.length;
        final importedEvents =
            nextOperations.events.length - assetEvents.length;
        final staffIds =
            nextOperations.staff.map((person) => person.id).toSet();
        final assetIds = nextOperations.assets.map((asset) => asset.id).toSet();

        final seenTemplates = <String>{};
        final seenRuns = <String>{};
        final nextTemplates = {
          for (final template in templates) template.id: template
        };
        final presets = {
          for (final preset in helpdeskTemplates) preset.id: preset
        };
        var importedTemplates = 0;
        for (final raw in rawTemplates) {
          final item = _templateFromStorage(raw, seenTemplates);
          if (item == null || item.recovered) throw invalid;
          final template = item.value;
          final existing = nextTemplates[template.id];
          final preset = presets[template.id];
          if (existing == null ||
              (preset != null &&
                  _sameTemplate(existing, preset) &&
                  !_sameTemplate(existing, template))) {
            nextTemplates[template.id] = template;
            importedTemplates++;
          }
        }

        final runIds = runs.map((run) => run.id).toSet();
        final incomingRuns = <WorkRun>[];
        var remainingEncodedBytes = maxTotalAttachmentEncodedBytes;
        for (final run in runs) {
          for (final attachment in run.attachments) {
            remainingEncodedBytes -= attachment.dataBase64.length;
          }
        }
        for (final raw in rawRuns) {
          // Validate each backup run against per-run caps without dropping
          // valid items belonging to already-present run IDs prematurely;
          // total merged attachment budget is enforced right after merging.
          final item = _runFromStorage(
            raw,
            seenRuns,
            maxTotalAttachmentEncodedBytes,
            allowLegacyHeicDowngrade: true,
          );
          if (item == null || item.recovered) throw invalid;
          if ((item.value.staffId != null &&
                  !staffIds.contains(item.value.staffId)) ||
              (item.value.assetId != null &&
                  !assetIds.contains(item.value.assetId))) {
            throw invalid;
          }
          if (!runIds.contains(item.value.id)) {
            incomingRuns.add(item.value);
          }
        }
        final nextRuns = [...incomingRuns, ...runs];
        final runAssetIds = {for (final run in nextRuns) run.id: run.assetId};
        for (final event in nextOperations.events) {
          final runId = event.runId;
          if (runId != null && runAssetIds[runId] != event.assetId) {
            throw invalid;
          }
        }
        _checkBackupCapacity(nextTemplates.length, nextRuns.length);
        if (incomingRuns.any((run) => run.attachments.isNotEmpty)) {
          var incomingEncodedBytes = 0;
          for (final run in incomingRuns) {
            for (final attachment in run.attachments) {
              incomingEncodedBytes += attachment.dataBase64.length;
            }
          }
          if (incomingEncodedBytes > remainingEncodedBytes) {
            throw const HanassikCapacityException(
              '첨부파일 전체 용량이 한도에 도달했습니다. 필요한 파일을 저장한 뒤 첨부 공간을 비워주세요.',
            );
          }
        }

        String? operationsJson;
        String? templatesJson;
        String? runsJson;
        final hasOperationsChanges =
            importedStaff > 0 || importedAssets > 0 || importedEvents > 0;
        final hasTemplateChanges = importedTemplates > 0;
        final hasRunChanges = incomingRuns.isNotEmpty;
        if (hasOperationsChanges || hasTemplateChanges || hasRunChanges) {
          operationsJson = jsonEncode(nextOperations.toJson());
          templatesJson = _encodeTemplates(nextTemplates.values.toList());
          runsJson = _encodeRuns(nextRuns);

          final encodedLength = utf8ByteLength(operationsJson) +
              utf8ByteLength(templatesJson) +
              utf8ByteLength(runsJson) +
              128;
          if (encodedLength > maxBackupBytes) {
            throw const FormatException('백업 파일 용량 한도를 초과했습니다.');
          }

          final nextOpsBytes = hasOperationsChanges
              ? utf8ByteLength(operationsJson)
              : _storedKeyBytes(_operationsKey);
          final nextTplBytes = hasTemplateChanges
              ? utf8ByteLength(templatesJson)
              : _storedKeyBytes(_templatesKey);
          final nextRunsBytes = hasRunChanges
              ? utf8ByteLength(runsJson)
              : _storedKeyBytes(_runsKey);
          if ((hasOperationsChanges &&
                  !_fitsSingleKeyWriteLimit(
                    operationsJson,
                    maxChars: maxOperationsStorageLength,
                    maxBytes: maxOperationsWriteBytes,
                  )) ||
              (hasTemplateChanges &&
                  !_fitsSingleKeyWriteLimit(
                    templatesJson,
                    maxChars: maxTemplatesStorageLength,
                    maxBytes: maxTemplatesWriteBytes,
                  )) ||
              (hasRunChanges &&
                  !_fitsSingleKeyWriteLimit(
                    runsJson,
                    maxChars: maxRunsStorageLength,
                    maxBytes: maxRunsWriteBytes,
                  )) ||
              nextOpsBytes + nextTplBytes + nextRunsBytes >
                  maxTotalStorageBytes) {
            throw const HanassikCapacityException('저장 용량 한도를 초과했습니다.');
          }
        }

        // Each merge preserves existing records, so a retry can finish a partial write.
        try {
          final templatesShrink = hasTemplateChanges &&
              templatesJson != null &&
              utf8ByteLength(templatesJson) < _storedKeyBytes(_templatesKey);
          if (templatesShrink) {
            await _commitImportedTemplates(
              nextTemplates.values.toList(),
              templatesJson,
            );
          }
          if (hasOperationsChanges && operationsJson != null) {
            await _saveOperationsEncoded(nextOperations, operationsJson);
          }
          if (hasTemplateChanges && templatesJson != null && !templatesShrink) {
            await _commitImportedTemplates(
              nextTemplates.values.toList(),
              templatesJson,
            );
          }
          if (hasRunChanges && runsJson != null) {
            final saved = await _writePreference(_runsKey, runsJson);
            if (!saved) {
              throw StateError('진행 업무 저장에 실패했습니다.');
            }
            runs.insertAll(0, incomingRuns);
          }
        } finally {
          notifyListeners();
        }
        return (
          templates: importedTemplates,
          runs: incomingRuns.length,
          staff: importedStaff,
          assets: importedAssets,
        );
      });

  Future<void> _commitImportedTemplates(
    List<WorkTemplate> nextTemplates,
    String templatesJson,
  ) async {
    final saved = await _writePreference(_templatesKey, templatesJson);
    if (!saved) {
      throw StateError('템플릿 저장에 실패했습니다.');
    }
    if (!_isSeededFlagTrue()) {
      try {
        await _preferences.setBool(_hasSeededDefaultsKey, true);
      } on Object {
        // Templates are already persisted; keep memory consistent with storage.
      }
    }
    templates
      ..clear()
      ..addAll(nextTemplates);
  }

  static bool _sameTemplate(WorkTemplate a, WorkTemplate b) =>
      a.title == b.title && listEquals(a.steps, b.steps);

  static void _checkBackupCapacity(int templates, int runs) {
    if (templates > maxSavedTemplates || runs > maxSavedRuns) {
      throw const HanassikCapacityException(
        '템플릿과 업무는 각각 최대 100개까지 저장할 수 있습니다.',
      );
    }
  }

  Future<bool> addTemplate(String title, List<String> steps) =>
      _mutate(() async {
        final existingIds = {for (final item in templates) item.id};
        final template = _buildTemplate(
          title: title,
          steps: steps,
          id: _uniqueNewId(existingIds),
        );
        if (template == null) {
          return false;
        }

        if (templates.length >= maxSavedTemplates) {
          throw const HanassikCapacityException(
            '템플릿은 최대 ${HanassikStore.maxSavedTemplates}개까지 저장할 수 있습니다.',
          );
        }
        final nextTemplates = [template, ...templates];

        await _saveTemplates(nextTemplates);
        templates
          ..clear()
          ..addAll(nextTemplates);
        notifyListeners();
        return true;
      });

  Future<void> deleteTemplate(String id) => _mutate(() async {
        final nextTemplates =
            templates.where((template) => template.id != id).toList();
        if (nextTemplates.length == templates.length) {
          return;
        }

        await _saveTemplates(nextTemplates, allowShrinkOverBudget: true);
        templates
          ..clear()
          ..addAll(nextTemplates);
        notifyListeners();
      });

  Future<bool> updateTemplate(
    String id,
    String title,
    List<String> steps,
  ) =>
      _mutate(() async {
        final templateIndex =
            templates.indexWhere((template) => template.id == id);
        if (templateIndex == -1) {
          return false;
        }

        final template = _buildTemplate(title: title, steps: steps, id: id);
        if (template == null) {
          return false;
        }

        final nextTemplates = List<WorkTemplate>.from(templates);
        nextTemplates[templateIndex] = template;

        await _saveTemplates(nextTemplates);
        templates
          ..clear()
          ..addAll(nextTemplates);
        notifyListeners();
        return true;
      });

  Future<bool> startRun(
    WorkTemplate template, {
    String? title,
    String note = '',
    String ticketId = '',
    String requester = '',
    String asset = '',
    String? staffId,
    String? assetId,
    RunPriority priority = RunPriority.normal,
  }) =>
      _mutate(() async {
        final normalizedTemplate = _buildTemplate(
          title: template.title,
          steps: template.steps,
          id: template.id,
        );
        if (normalizedTemplate == null) {
          return false;
        }
        if (runs.length >= maxSavedRuns) {
          throw const HanassikCapacityException(
            '업무는 최대 ${HanassikStore.maxSavedRuns}개까지 저장할 수 있습니다.',
          );
        }

        final normalizedTitle = _normalizeOptionalText(title, maxTitleLength) ??
            normalizedTemplate.title;
        final normalizedNote = _normalizeOptionalText(
              note,
              maxRunNoteLength,
              allowNewlines: true,
            ) ??
            '';
        final person = _linkedStaff(staffId);
        final equipment = _linkedAsset(assetId);
        final existingRunIds = {for (final item in runs) item.id};

        final nextRuns = [
          WorkRun(
            id: _uniqueNewId(existingRunIds),
            title: normalizedTitle,
            templateTitle: normalizedTemplate.title,
            note: normalizedNote,
            ticketId: _normalizeOptionalText(ticketId, maxTicketIdLength) ?? '',
            requester: _normalizeOptionalText(requester, maxRequesterLength) ??
                person?.name ??
                '',
            asset: _normalizeOptionalText(asset, maxAssetLength) ??
                equipment?.tag ??
                '',
            staffId: person?.id,
            assetId: equipment?.id,
            priority: priority,
            steps: List<String>.from(normalizedTemplate.steps),
            checked: List<bool>.filled(normalizedTemplate.steps.length, false),
            startedAt: DateTime.now(),
          ),
          ...runs,
        ];

        await _saveRuns(nextRuns);
        runs
          ..clear()
          ..addAll(nextRuns);
        notifyListeners();
        return true;
      });

  Future<bool> updateRunDetails(
    String runId, {
    required String title,
    required String note,
    String? ticketId,
    String? requester,
    String? asset,
    String? staffId,
    String? assetId,
    bool clearStaffLink = false,
    bool clearAssetLink = false,
    RunPriority? priority,
  }) =>
      _mutate(() async {
        final runIndex = runs.indexWhere((run) => run.id == runId);
        if (runIndex == -1) {
          return false;
        }

        final normalizedTitle = _normalizeRequiredText(title, maxTitleLength);
        if (normalizedTitle == null) {
          return false;
        }
        final normalizedNote = _normalizeOptionalText(
              note,
              maxRunNoteLength,
              allowNewlines: true,
            ) ??
            '';

        final previousRun = runs[runIndex];
        final person = clearStaffLink ? null : _linkedStaff(staffId);
        final equipment = clearAssetLink ? null : _linkedAsset(assetId);
        final nextRun = previousRun.copyWith(
          title: normalizedTitle.value,
          note: normalizedNote,
          ticketId: ticketId == null
              ? null
              : _normalizeOptionalText(ticketId, maxTicketIdLength) ?? '',
          requester: requester == null && person == null
              ? null
              : _normalizeOptionalText(requester, maxRequesterLength) ??
                  person?.name ??
                  '',
          asset: asset == null && equipment == null
              ? null
              : _normalizeOptionalText(asset, maxAssetLength) ??
                  equipment?.tag ??
                  '',
          staffId: person?.id,
          assetId: equipment?.id,
          clearStaffLink: clearStaffLink,
          clearAssetLink: clearAssetLink,
          priority: priority,
        );
        final nextRuns = List<WorkRun>.from(runs);
        nextRuns[runIndex] = nextRun;
        final nextOperations = nextRun.assetId != previousRun.assetId
            ? _operationsWithoutRunLinks(
                {runId},
                keepAssetId: nextRun.assetId,
              )
            : null;

        await _saveRunsWithOperations(
          nextRuns,
          nextOperations,
        );
        return true;
      });

  SupportStaff? _linkedStaff(String? id) {
    if (id == null) return null;
    final person = staffById(id);
    if (person == null) throw const OperationsException('등록된 직원을 선택하세요.');
    return person;
  }

  AssetRecord? _linkedAsset(String? id) {
    if (id == null) return null;
    final asset = assetById(id);
    if (asset == null) throw const OperationsException('등록된 자산을 선택하세요.');
    return asset;
  }

  Future<void> addTroubleshootingEntry(
    String runId,
    TroubleshootingStage stage,
    String text,
  ) =>
      _mutate(() async {
        final index = runs.indexWhere((run) => run.id == runId);
        if (index == -1) throw const OperationsException('업무를 찾을 수 없습니다.');
        final normalized = trySanitizeText(
          text,
          maxLength: maxTroubleshootingTextLength,
          allowNewlines: true,
        );
        if (normalized == null || normalized.isEmpty) {
          throw const OperationsException('장애 기록은 1~600자로 입력하세요.');
        }
        final run = runs[index];
        if (run.troubleshooting.length >= maxTroubleshootingEntries) {
          throw const HanassikCapacityException('업무당 장애 기록 저장 한도에 도달했습니다.');
        }
        final existingEntryIds = {
          for (final entry in run.troubleshooting) entry.id,
        };
        final updated = run.copyWith(troubleshooting: [
          ...run.troubleshooting,
          TroubleshootingEntry(
            id: _uniqueNewId(existingEntryIds),
            stage: stage,
            text: normalized,
            at: DateTime.now(),
          ),
        ]);
        final nextRuns = List<WorkRun>.from(runs)..[index] = updated;
        await _saveRuns(nextRuns);
        runs[index] = updated;
        notifyListeners();
      });

  Future<bool> setRunWaiting(String runId, bool waiting) => _mutate(() async {
        final index = runs.indexWhere((run) => run.id == runId);
        if (index == -1 || runs[index].isDone) return false;
        if (runs[index].isWaiting == waiting) return true;

        final nextRuns = List<WorkRun>.from(runs);
        nextRuns[index] = runs[index].copyWith(isWaiting: waiting);
        await _saveRuns(nextRuns);
        runs[index] = nextRuns[index];
        notifyListeners();
        return true;
      });

  Future<void> toggleStep(String runId, int index, bool value) =>
      _mutate(() async {
        final runIndex = runs.indexWhere((run) => run.id == runId);
        if (runIndex == -1 ||
            index < 0 ||
            index >= runs[runIndex].checked.length) {
          return;
        }

        final checked = List<bool>.from(runs[runIndex].checked);
        checked[index] = value;

        final wasDone = runs[runIndex].isDone;
        final updatedRun = runs[runIndex].copyWith(checked: checked);
        final nextRuns = List<WorkRun>.from(runs);
        final completedAt = DateTime.now();
        final resolvedEndedAt = completedAt.isBefore(runs[runIndex].startedAt)
            ? runs[runIndex].startedAt
            : completedAt;
        nextRuns[runIndex] = updatedRun.isDone
            ? updatedRun.copyWith(
                endedAt: wasDone ? runs[runIndex].endedAt : resolvedEndedAt,
                isWaiting: false,
              )
            : updatedRun.copyWith(clearEndedAt: true);

        await _saveRuns(nextRuns);
        runs
          ..clear()
          ..addAll(nextRuns);
        notifyListeners();
      });

  Future<bool> addAttachments(
    String runId,
    List<WorkAttachment> attachments,
  ) =>
      _mutate(() async {
        final runIndex = runs.indexWhere((run) => run.id == runId);
        if (runIndex == -1 || attachments.isEmpty) {
          return false;
        }

        final run = runs[runIndex];
        final remainingSlots = maxAttachmentsPerRun - run.attachments.length;
        if (remainingSlots <= 0) {
          return false;
        }

        final normalizedAttachments = <WorkAttachment>[];
        final seenIds = {
          for (final attachment in run.attachments) attachment.id,
        };
        var totalImagePixels = runImagePixelCount(run.attachments);
        for (final attachment in attachments) {
          if (normalizedAttachments.length == remainingSlots) {
            break;
          }

          final normalized = _normalizeAttachment(
            attachment,
            seenIds,
            remainingImagePixels: maxImagePixelsPerRun - totalImagePixels,
          );
          if (normalized == null) {
            continue;
          }
          totalImagePixels += normalized.imagePixels;
          normalizedAttachments.add(normalized.value);
        }

        if (normalizedAttachments.isEmpty) {
          return false;
        }

        final existingBytes = totalAttachmentEncodedBytes;
        final newBytes = normalizedAttachments.fold<int>(
          0,
          (total, attachment) => total + attachment.dataBase64.length,
        );
        if (existingBytes + newBytes > maxTotalAttachmentEncodedBytes) {
          return false;
        }

        final nextRuns = List<WorkRun>.from(runs);
        nextRuns[runIndex] = run.copyWith(
          attachments: [
            ...run.attachments,
            ...normalizedAttachments,
          ],
        );

        final encoded = _encodeRuns(nextRuns);
        if (!_fitsSerializedPayloadBudget(key: _runsKey, encoded: encoded)) {
          return false;
        }

        await _saveEncodedRuns(encoded);
        runs
          ..clear()
          ..addAll(nextRuns);
        notifyListeners();
        return true;
      });

  Future<bool> removeAttachment(String runId, String attachmentId) =>
      _mutate(() async {
        final runIndex = runs.indexWhere((run) => run.id == runId);
        if (runIndex == -1) {
          return false;
        }

        final run = runs[runIndex];
        final nextAttachments = run.attachments
            .where((attachment) => attachment.id != attachmentId)
            .toList();
        if (nextAttachments.length == run.attachments.length) {
          return false;
        }

        final nextRuns = List<WorkRun>.from(runs);
        nextRuns[runIndex] = run.copyWith(attachments: nextAttachments);

        await _saveRuns(nextRuns, allowShrinkOverBudget: true);
        runs
          ..clear()
          ..addAll(nextRuns);
        notifyListeners();
        return true;
      });

  Future<bool> deleteRun(String id) => _mutate(() async {
        final nextRuns = runs.where((run) => run.id != id).toList();
        if (nextRuns.length == runs.length) {
          return false;
        }

        await _saveRunsWithOperations(
          nextRuns,
          _operationsWithoutRunLinks({id}),
          allowShrinkOverBudget: true,
        );
        return true;
      });

  Future<int> deleteCompletedRuns() => _mutate(() async {
        final removedIds = <String>{};
        final nextRuns = <WorkRun>[];
        for (final run in runs) {
          if (run.isDone) {
            removedIds.add(run.id);
          } else {
            nextRuns.add(run);
          }
        }
        final deletedCount = removedIds.length;
        if (deletedCount == 0) {
          return 0;
        }

        await _saveRunsWithOperations(
          nextRuns,
          _operationsWithoutRunLinks(removedIds),
          allowShrinkOverBudget: true,
        );
        return deletedCount;
      });

  _OperationsData? _operationsWithoutRunLinks(
    Set<String> runIds, {
    String? keepAssetId,
  }) {
    if (runIds.isEmpty || _operations.events.isEmpty) {
      return null;
    }
    var changed = false;
    final nextEvents = <AssetEvent>[];
    for (final event in _operations.events) {
      if (event.runId != null &&
          runIds.contains(event.runId) &&
          (keepAssetId == null || event.assetId != keepAssetId)) {
        nextEvents.add(event.copyWith(clearRunId: true));
        changed = true;
      } else {
        nextEvents.add(event);
      }
    }
    return changed ? _operations.copyWith(events: nextEvents) : null;
  }

  Future<void> _saveRunsWithOperations(
    List<WorkRun> nextRuns,
    _OperationsData? nextOperations, {
    bool allowShrinkOverBudget = false,
  }) async {
    if (nextOperations == null) {
      await _saveRuns(
        nextRuns,
        allowShrinkOverBudget: allowShrinkOverBudget,
      );
      runs
        ..clear()
        ..addAll(nextRuns);
      notifyListeners();
      return;
    }

    final runsEncoded = _encodeRuns(nextRuns);
    final opsEncoded = jsonEncode(nextOperations.toJson());
    final runsBytes = utf8ByteLength(runsEncoded);
    final opsBytes = utf8ByteLength(opsEncoded);
    final currentRunsBytes = _storedKeyBytes(_runsKey);
    final currentOpsBytes = _storedKeyBytes(_operationsKey);
    final templatesBytes = _storedKeyBytes(_templatesKey);

    final fitsSingleKeys = _fitsSingleKeyWriteLimit(
          runsEncoded,
          maxChars: maxRunsStorageLength,
          maxBytes: maxRunsWriteBytes,
        ) &&
        _fitsSingleKeyWriteLimit(
          opsEncoded,
          maxChars: maxOperationsStorageLength,
          maxBytes: maxOperationsWriteBytes,
        );
    final fitsTotal =
        templatesBytes + runsBytes + opsBytes <= maxTotalStorageBytes ||
            (allowShrinkOverBudget &&
                runsBytes + opsBytes < currentRunsBytes + currentOpsBytes);
    if (!fitsSingleKeys || !fitsTotal) {
      throw StateError('진행 업무 저장 용량 한도를 초과했습니다.');
    }

    final runsShrink = runsBytes < currentRunsBytes;
    try {
      if (runsShrink) {
        final savedRuns = await _writePreference(_runsKey, runsEncoded);
        if (!savedRuns) {
          throw StateError('진행 업무 저장에 실패했습니다.');
        }
        runs
          ..clear()
          ..addAll(nextRuns);
        final savedOps = await _writePreference(_operationsKey, opsEncoded);
        if (!savedOps) {
          throw const OperationsException('직원과 장비 기록을 저장하지 못했습니다.');
        }
        _operations = nextOperations;
      } else {
        final savedOps = await _writePreference(_operationsKey, opsEncoded);
        if (!savedOps) {
          throw const OperationsException('직원과 장비 기록을 저장하지 못했습니다.');
        }
        _operations = nextOperations;
        final savedRuns = await _writePreference(_runsKey, runsEncoded);
        if (!savedRuns) {
          throw StateError('진행 업무 저장에 실패했습니다.');
        }
        runs
          ..clear()
          ..addAll(nextRuns);
      }
    } finally {
      notifyListeners();
    }
  }

  void dismissRecoveryNotice() {
    if (!recoveredFromStorage) {
      return;
    }

    recoveredFromStorage = false;
    notifyListeners();
  }

  Future<T> _mutate<T>(Future<T> Function() mutation) {
    final result = _pendingWrite.then((_) => mutation());
    _pendingWrite = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  bool _loadTemplates({int reservedBytes = 0}) {
    final stored = _readStringPreference(_templatesKey);
    if (stored.corrupted) {
      templates.clear();
      return true;
    }
    final raw = stored.value;
    if (raw == null) {
      return false;
    }

    final decoded = _decodeList(raw, maxLength: maxTemplatesStorageLength);
    if (decoded == null) {
      templates.clear();
      return true;
    }

    var recovered = false;
    final loadedTemplates = <WorkTemplate>[];
    final seenIds = <String>{};
    final scanLimit = decoded.length > maxDecodedListItems
        ? maxDecodedListItems
        : decoded.length;
    if (decoded.length > scanLimit) {
      recovered = true;
    }
    for (var index = 0; index < scanLimit; index++) {
      if (loadedTemplates.length == maxSavedTemplates) {
        recovered = true;
        break;
      }
      final template = _templateFromStorage(decoded[index], seenIds);
      if (template == null) {
        recovered = true;
        continue;
      }
      recovered = recovered || template.recovered;
      loadedTemplates.add(template.value);
    }

    final maxAllowedTemplatesBytes = min(
      maxTemplatesWriteBytes,
      max(2, maxTotalStorageBytes - reservedBytes - 2),
    );
    if (!_fitsSingleKeyWriteLimit(
      raw,
      maxChars: maxTemplatesStorageLength,
      maxBytes: maxAllowedTemplatesBytes,
    )) {
      recovered = true;
    }
    final templateChars = <int>[];
    final templateBytes = <int>[];
    var totalChars = 2;
    var totalBytes = 2;
    for (final template in loadedTemplates) {
      final itemEncoded = jsonEncode(template.toJson());
      final chars = itemEncoded.length;
      final bytes = utf8ByteLength(itemEncoded);
      final comma = templateChars.isNotEmpty ? 1 : 0;
      templateChars.add(chars);
      templateBytes.add(bytes);
      totalChars += chars + comma;
      totalBytes += bytes + comma;
    }
    while (loadedTemplates.isNotEmpty &&
        (totalChars > maxTemplatesStorageLength ||
            totalBytes > maxAllowedTemplatesBytes)) {
      loadedTemplates.removeLast();
      final removedChars = templateChars.removeLast();
      final removedBytes = templateBytes.removeLast();
      final comma = templateChars.isNotEmpty ? 1 : 0;
      totalChars -= removedChars + comma;
      totalBytes -= removedBytes + comma;
      recovered = true;
    }
    while (loadedTemplates.isNotEmpty &&
        !_fitsSingleKeyWriteLimit(
          _encodeTemplates(loadedTemplates),
          maxChars: maxTemplatesStorageLength,
          maxBytes: maxAllowedTemplatesBytes,
        )) {
      loadedTemplates.removeLast();
      recovered = true;
    }

    templates
      ..clear()
      ..addAll(loadedTemplates);
    return recovered;
  }

  bool _loadRuns({int reservedBytes = 0}) {
    final stored = _readStringPreference(_runsKey);
    if (stored.corrupted) {
      runs.clear();
      return true;
    }
    final raw = stored.value;
    if (raw == null) {
      return false;
    }

    final decoded = _decodeList(raw, maxLength: maxRunsStorageLength);
    if (decoded == null) {
      runs.clear();
      return true;
    }

    var recovered = false;
    var remainingEncodedBytes = maxTotalAttachmentEncodedBytes;
    final loadedRuns = <WorkRun>[];
    final seenIds = <String>{};
    final scanLimit = decoded.length > maxDecodedListItems
        ? maxDecodedListItems
        : decoded.length;
    if (decoded.length > scanLimit) {
      recovered = true;
    }
    for (var index = 0; index < scanLimit; index++) {
      if (loadedRuns.length == maxSavedRuns) {
        recovered = true;
        break;
      }
      final run = _runFromStorage(
        decoded[index],
        seenIds,
        remainingEncodedBytes,
      );
      if (run == null) {
        recovered = true;
        continue;
      }
      recovered = recovered || run.recovered;
      for (final attachment in run.value.attachments) {
        remainingEncodedBytes -= attachment.dataBase64.length;
      }
      loadedRuns.add(run.value);
    }

    final remainingTotalBytes = max(0, maxTotalStorageBytes - reservedBytes);
    final maxAllowedRunsBytes = min(maxRunsWriteBytes, remainingTotalBytes);
    if (!_fitsSingleKeyWriteLimit(
      raw,
      maxChars: maxRunsStorageLength,
      maxBytes: maxAllowedRunsBytes,
    )) {
      recovered = true;
    }
    final runChars = <int>[];
    final runBytes = <int>[];
    var totalChars = 2;
    var totalBytes = 2;
    for (final run in loadedRuns) {
      final itemEncoded = jsonEncode(run.toJson());
      final chars = itemEncoded.length;
      final bytes = utf8ByteLength(itemEncoded);
      final comma = runChars.isNotEmpty ? 1 : 0;
      runChars.add(chars);
      runBytes.add(bytes);
      totalChars += chars + comma;
      totalBytes += bytes + comma;
    }
    if (totalChars > maxRunsStorageLength || totalBytes > maxAllowedRunsBytes) {
      recovered = true;
      for (var i = loadedRuns.length - 1; i >= 0; i--) {
        if (totalChars <= maxRunsStorageLength &&
            totalBytes <= maxAllowedRunsBytes) {
          break;
        }
        final current = loadedRuns[i];
        if (current.attachments.isEmpty) {
          continue;
        }
        final remainingAttachments = List<WorkAttachment>.from(
          current.attachments,
        );
        final attachmentChars = <int>[];
        final attachmentBytes = <int>[];
        for (final attachment in remainingAttachments) {
          final attEncoded = jsonEncode(attachment.toJson());
          attachmentChars.add(attEncoded.length);
          attachmentBytes.add(utf8ByteLength(attEncoded));
        }
        var changed = false;
        while (remainingAttachments.isNotEmpty &&
            (totalChars > maxRunsStorageLength ||
                totalBytes > maxAllowedRunsBytes)) {
          remainingAttachments.removeLast();
          final removedChars = attachmentChars.removeLast();
          final removedBytes = attachmentBytes.removeLast();
          final comma = remainingAttachments.isNotEmpty ? 1 : 0;
          runChars[i] -= removedChars + comma;
          runBytes[i] -= removedBytes + comma;
          totalChars -= removedChars + comma;
          totalBytes -= removedBytes + comma;
          changed = true;
        }
        if (changed) {
          loadedRuns[i] = current.copyWith(attachments: remainingAttachments);
        }
      }
      while (loadedRuns.isNotEmpty &&
          (totalChars > maxRunsStorageLength ||
              totalBytes > maxAllowedRunsBytes)) {
        loadedRuns.removeLast();
        final removedChars = runChars.removeLast();
        final removedBytes = runBytes.removeLast();
        final comma = runChars.isNotEmpty ? 1 : 0;
        totalChars -= removedChars + comma;
        totalBytes -= removedBytes + comma;
      }
      while (loadedRuns.isNotEmpty &&
          !_fitsSingleKeyWriteLimit(
            _encodeRuns(loadedRuns),
            maxChars: maxRunsStorageLength,
            maxBytes: maxAllowedRunsBytes,
          )) {
        loadedRuns.removeLast();
      }
    }

    runs
      ..clear()
      ..addAll(loadedRuns);
    return recovered;
  }

  static String _encodeTemplates(List<WorkTemplate> value) {
    return jsonEncode(value.map((template) => template.toJson()).toList());
  }

  static String _encodeRuns(List<WorkRun> value) {
    return jsonEncode(value.map((run) => run.toJson()).toList());
  }

  static bool _fitsSingleKeyWriteLimit(
    String encoded, {
    required int maxChars,
    required int maxBytes,
  }) {
    return encoded.length <= maxChars && utf8ByteLength(encoded) <= maxBytes;
  }

  int _storedKeyBytes(String key) {
    final raw = _readStringPreference(key).value;
    return raw == null ? 0 : utf8ByteLength(raw);
  }

  bool _fitsSerializedPayloadBudget({
    required String key,
    required String encoded,
    bool allowShrinkOverBudget = false,
  }) {
    final int maxChars;
    final int maxKeyBytes;
    if (key == _templatesKey) {
      maxChars = maxTemplatesStorageLength;
      maxKeyBytes = maxTemplatesWriteBytes;
    } else if (key == _operationsKey) {
      maxChars = maxOperationsStorageLength;
      maxKeyBytes = maxOperationsWriteBytes;
    } else {
      maxChars = maxRunsStorageLength;
      maxKeyBytes = maxRunsWriteBytes;
    }
    if (encoded.length > maxChars) {
      return false;
    }
    final encodedBytes = utf8ByteLength(encoded);
    if (encodedBytes > maxKeyBytes) {
      return false;
    }
    var otherBytes = 0;
    for (final candidate in const [_templatesKey, _runsKey, _operationsKey]) {
      if (candidate != key) {
        otherBytes += _storedKeyBytes(candidate);
      }
    }
    if (encodedBytes + otherBytes <= maxTotalStorageBytes) {
      return true;
    }
    if (allowShrinkOverBudget) {
      final currentRaw = _readStringPreference(key).value;
      if (currentRaw != null && encodedBytes < utf8ByteLength(currentRaw)) {
        return true;
      }
    }
    return false;
  }

  _PreferenceRead<String?> _readStringPreference(String key) {
    final raw = _preferences.get(key);
    if (raw == null) {
      return const _PreferenceRead(null, false);
    }
    if (raw is String) {
      return _PreferenceRead(raw, false);
    }
    return const _PreferenceRead(null, true);
  }

  _PreferenceRead<bool> _readBoolPreference(String key) {
    final raw = _preferences.get(key);
    if (raw == null) {
      return const _PreferenceRead(false, false);
    }
    if (raw is bool) {
      return _PreferenceRead(raw, false);
    }
    return const _PreferenceRead(false, true);
  }

  bool _isSeededFlagTrue() {
    final flag = _readBoolPreference(_hasSeededDefaultsKey);
    return !flag.corrupted && flag.value;
  }

  Future<void> _saveTemplates(
    List<WorkTemplate> value, {
    bool allowShrinkOverBudget = false,
  }) async {
    final encoded = _encodeTemplates(value);
    if (!_fitsSerializedPayloadBudget(
      key: _templatesKey,
      encoded: encoded,
      allowShrinkOverBudget: allowShrinkOverBudget,
    )) {
      throw StateError('템플릿 저장 용량 한도를 초과했습니다.');
    }
    final saved = await _writePreference(_templatesKey, encoded);
    if (!saved) {
      throw StateError('템플릿 저장에 실패했습니다.');
    }
    if (!_isSeededFlagTrue()) {
      try {
        await _preferences.setBool(_hasSeededDefaultsKey, true);
      } on Object {
        // Templates are already persisted; keep memory consistent with storage.
      }
    }
  }

  Future<void> _saveRuns(
    List<WorkRun> value, {
    bool allowShrinkOverBudget = false,
  }) async {
    final encoded = _encodeRuns(value);
    await _saveEncodedRuns(
      encoded,
      allowShrinkOverBudget: allowShrinkOverBudget,
    );
  }

  Future<void> _saveEncodedRuns(
    String encoded, {
    bool allowShrinkOverBudget = false,
  }) async {
    if (!_fitsSerializedPayloadBudget(
      key: _runsKey,
      encoded: encoded,
      allowShrinkOverBudget: allowShrinkOverBudget,
    )) {
      throw StateError('진행 업무 저장 용량 한도를 초과했습니다.');
    }
    final saved = await _writePreference(_runsKey, encoded);
    if (!saved) {
      throw StateError('진행 업무 저장에 실패했습니다.');
    }
  }

  Future<void> _saveOperationsEncoded(
    _OperationsData next,
    String encoded, {
    bool allowShrinkOverBudget = false,
  }) async {
    _checkOperationsCapacity(next);
    if (!_fitsSerializedPayloadBudget(
      key: _operationsKey,
      encoded: encoded,
      allowShrinkOverBudget: allowShrinkOverBudget,
    )) {
      throw const OperationsException('직원과 장비 저장 용량 한도를 초과했습니다.');
    }
    final saved = await _writePreference(_operationsKey, encoded);
    if (!saved) {
      throw const OperationsException('직원과 장비 정보를 저장하지 못했습니다.');
    }
    _operations = next;
  }

  Future<bool> _writePreference(String key, String value) async {
    var saved = false;
    try {
      saved = await _preferences.setString(key, value);
      return saved;
    } finally {
      if (!saved) {
        try {
          await _preferences.reload();
        } on Object {
          // Keep the original write failure if refreshing the cache also fails.
        }
      }
    }
  }

  static int utf8ByteLength(String value) {
    var bytes = 0;
    for (var i = 0; i < value.length; i++) {
      final unit = value.codeUnitAt(i);
      if (unit <= 0x7F) {
        bytes += 1;
      } else if (unit <= 0x7FF) {
        bytes += 2;
      } else if (unit >= 0xD800 && unit <= 0xDBFF) {
        if (i + 1 < value.length) {
          final next = value.codeUnitAt(i + 1);
          if (next >= 0xDC00 && next <= 0xDFFF) {
            bytes += 4;
            i++;
            continue;
          }
        }
        bytes += 3;
      } else {
        bytes += 3;
      }
    }
    return bytes;
  }

  static List<dynamic>? _decodeList(String raw, {required int maxLength}) {
    if (raw.length > maxLength ||
        _exceedsJsonComplexity(
          raw,
          maxDepth: maxStorageJsonDepth,
          maxTokens: maxStorageJsonTokens,
        )) {
      return null;
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded;
      }
    } on FormatException {
      return null;
    } on Error {
      return null;
    }

    return null;
  }

  static bool _exceedsJsonComplexity(
    String raw, {
    required int maxDepth,
    required int maxTokens,
  }) {
    var depth = 0;
    var tokens = 0;
    var inString = false;
    var escaped = false;
    for (var i = 0; i < raw.length; i++) {
      final code = raw.codeUnitAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (code == 0x5C) {
          escaped = true;
        } else if (code == 0x22) {
          inString = false;
        }
        continue;
      }
      if (code == 0x22) {
        inString = true;
      } else if (code == 0x5B || code == 0x7B) {
        depth++;
        tokens++;
        if (depth > maxDepth || tokens > maxTokens) {
          return true;
        }
      } else if (code == 0x2C || code == 0x3A) {
        tokens++;
        if (tokens > maxTokens) {
          return true;
        }
      } else if (code == 0x5D || code == 0x7D) {
        if (depth > 0) {
          depth--;
        }
      }
    }
    return false;
  }

  static _StorageItem<WorkTemplate>? _templateFromStorage(
    Object? item,
    Set<String> seenIds,
  ) {
    final json = _asStringKeyedMap(item);
    if (json == null) {
      return null;
    }

    final steps = json['steps'];
    if (steps is! List) {
      return null;
    }

    final hasUnknownKeys = json.keys.any((key) => !_templateKeys.contains(key));
    final built = _buildTemplateItem(
      title: json['title'],
      steps: steps,
      id: json['id'],
      seenIds: seenIds,
    );
    if (built == null) {
      return null;
    }
    return _StorageItem(built.value, built.recovered || hasUnknownKeys);
  }

  static _StorageItem<WorkRun>? _runFromStorage(
    Object? item,
    Set<String> seenIds,
    int remainingEncodedBytes, {
    bool allowLegacyHeicDowngrade = false,
  }) {
    final json = _asStringKeyedMap(item);
    if (json == null) {
      return null;
    }

    final rawSteps = json['steps'];
    if (rawSteps is! List) {
      return null;
    }

    var recovered = json.keys.any((key) => !_runKeys.contains(key));

    final templateTitle = _normalizeRequiredText(
      json['templateTitle'],
      maxTitleLength,
    );
    if (templateTitle == null) {
      return null;
    }
    recovered = recovered || templateTitle.recovered;

    final rawTitle = json.containsKey('title') ? json['title'] : null;
    final title = _normalizeOptionalText(rawTitle, maxTitleLength);
    if (rawTitle is String) {
      if (title == null || rawTitle != title) {
        recovered = true;
      }
    } else if (rawTitle != null) {
      recovered = true;
    }

    final rawNote = json.containsKey('note') ? json['note'] : null;
    final note = _normalizeOptionalText(
      rawNote,
      maxRunNoteLength,
      allowNewlines: true,
    );
    if (rawNote is String) {
      if (rawNote != (note ?? '')) {
        recovered = true;
      }
    } else if (rawNote != null) {
      recovered = true;
    }

    final rawTicketId = json['ticketId'];
    final rawRequester = json['requester'];
    final rawAsset = json['asset'];
    final rawStaffId = json['staffId'];
    final rawAssetId = json['assetId'];
    final rawPriority = json['priority'];
    final rawWaiting = json['isWaiting'];
    final ticketId =
        _normalizeOptionalText(rawTicketId, maxTicketIdLength) ?? '';
    final requester =
        _normalizeOptionalText(rawRequester, maxRequesterLength) ?? '';
    final asset = _normalizeOptionalText(rawAsset, maxAssetLength) ?? '';
    final staffId = _readReference(rawStaffId);
    final assetId = _readReference(rawAssetId);
    final priority = RunPriority.fromStored(rawPriority);
    recovered = recovered ||
        (rawTicketId != null && rawTicketId != ticketId) ||
        (rawRequester != null && rawRequester != requester) ||
        (rawAsset != null && rawAsset != asset) ||
        (rawStaffId != null && rawStaffId != staffId) ||
        (rawAssetId != null && rawAssetId != assetId) ||
        (rawPriority != null && rawPriority != priority.name) ||
        (rawWaiting != null && rawWaiting is! bool);

    final rawChecked = json['checked'];
    final checkedSource = rawChecked is List ? rawChecked : const <dynamic>[];
    if (rawChecked is! List) {
      recovered = true;
    }

    final steps = <String>[];
    final checked = <bool>[];
    final stepScanLimit = rawSteps.length > maxRawStepsPerEntry
        ? maxRawStepsPerEntry
        : rawSteps.length;
    if (rawSteps.length > stepScanLimit) {
      recovered = true;
    }

    for (var index = 0; index < stepScanLimit; index++) {
      if (steps.length == maxStepsPerTemplate) {
        recovered = true;
        break;
      }
      final step = _normalizeRequiredText(rawSteps[index], maxStepLength);
      if (step == null) {
        recovered = true;
        continue;
      }

      steps.add(step.value);
      recovered = recovered || step.recovered;

      final checkedValue =
          index < checkedSource.length ? checkedSource[index] : null;
      if (checkedValue is bool) {
        checked.add(checkedValue);
      } else {
        checked.add(false);
        recovered = true;
      }
    }

    if (steps.isEmpty) {
      return null;
    }

    if (checkedSource.length > rawSteps.length) {
      recovered = true;
    }

    final startedAt = _normalizeStartedAt(json['startedAt']);
    recovered = recovered || startedAt.recovered;
    final endedAt = _normalizeEndedAt(json['endedAt']);
    recovered = recovered || endedAt.recovered;
    var resolvedEndedAt = endedAt.value;
    final isDone = checked.every((item) => item);
    final isWaiting = !isDone && rawWaiting == true;
    if (isDone && rawWaiting == true) {
      recovered = true;
    }
    if (!isDone && resolvedEndedAt != null) {
      resolvedEndedAt = null;
      recovered = true;
    } else if (isDone) {
      if (resolvedEndedAt == null) {
        resolvedEndedAt = startedAt.value;
        recovered = true;
      } else if (resolvedEndedAt.isBefore(startedAt.value)) {
        resolvedEndedAt = startedAt.value;
        recovered = true;
      }
    }

    final attachments = _normalizeAttachments(
      json['attachments'],
      remainingEncodedBytes,
      allowLegacyHeicDowngrade: allowLegacyHeicDowngrade,
    );
    recovered = recovered || attachments.recovered;

    final troubleshooting = _readTroubleshooting(json['troubleshooting']);
    recovered = recovered || troubleshooting.recovered;

    final id = _normalizeId(json['id'], seenIds);
    recovered = recovered || id.recovered;

    return _StorageItem(
      WorkRun(
        id: id.value,
        title: title ?? templateTitle.value,
        templateTitle: templateTitle.value,
        note: note ?? '',
        ticketId: ticketId,
        requester: requester,
        asset: asset,
        staffId: staffId,
        assetId: assetId,
        priority: priority,
        isWaiting: isWaiting,
        steps: steps,
        checked: checked,
        attachments: attachments.values,
        troubleshooting: troubleshooting.values,
        startedAt: startedAt.value,
        endedAt: resolvedEndedAt,
      ),
      recovered,
    );
  }

  static String? _readReference(Object? raw) {
    if (raw is! String || raw.isEmpty || raw.length > _maxReferenceLength) {
      return null;
    }
    final sanitized = _sanitizeBoundedText(
      raw,
      _maxReferenceLength,
      allowNewlines: false,
    );
    return sanitized == raw ? raw : null;
  }

  static _StorageList<TroubleshootingEntry> _readTroubleshooting(Object? raw) {
    if (raw == null) return const _StorageList([], false);
    if (raw is! List) return const _StorageList([], true);
    var recovered = false;
    final entries = <TroubleshootingEntry>[];
    final ids = <String>{};
    final scanLimit =
        raw.length > maxDecodedListItems ? maxDecodedListItems : raw.length;
    if (raw.length > scanLimit) {
      recovered = true;
    }
    for (var index = 0; index < scanLimit; index++) {
      if (entries.length >= maxTroubleshootingEntries) {
        recovered = true;
        break;
      }
      final json = _asStringKeyedMap(raw[index]);
      if (json == null) {
        recovered = true;
        continue;
      }
      final hasUnknownKeys =
          json.keys.any((key) => !_troubleshootingKeys.contains(key));
      final rawId = json['id'];
      final rawStage = json['stage'];
      final rawText = json['text'];
      final rawAt = json['at'];
      final id = _readReference(rawId);
      final normalizedText = _normalizeRequiredText(
        rawText,
        maxTroubleshootingTextLength,
        allowNewlines: true,
      );
      final at = rawAt is String && rawAt.length <= 64
          ? DateTime.tryParse(rawAt)
          : null;
      TroubleshootingStage? stage;
      for (final candidate in TroubleshootingStage.values) {
        if (candidate.name == rawStage) {
          stage = candidate;
          break;
        }
      }
      if (id == null ||
          normalizedText == null ||
          at == null ||
          rawAt is! String ||
          rawAt != rawAt.trim() ||
          stage == null ||
          !ids.add(id)) {
        recovered = true;
        continue;
      }
      if (normalizedText.recovered || hasUnknownKeys) {
        recovered = true;
      }
      entries.add(
        TroubleshootingEntry(
          id: id,
          stage: stage,
          text: normalizedText.value,
          at: at,
        ),
      );
    }
    return _StorageList(entries, recovered);
  }

  static WorkTemplate? _buildTemplate({
    required String title,
    required List<String> steps,
    String? id,
  }) {
    return _buildTemplateItem(
      title: title,
      steps: steps,
      id: id,
      seenIds: <String>{},
    )?.value;
  }

  static _StorageItem<WorkTemplate>? _buildTemplateItem({
    required Object? title,
    required List<dynamic> steps,
    required Object? id,
    required Set<String> seenIds,
  }) {
    var recovered = false;

    final normalizedTitle = _normalizeRequiredText(title, maxTitleLength);
    if (normalizedTitle == null) {
      return null;
    }
    recovered = recovered || normalizedTitle.recovered;

    final normalizedSteps = _normalizeSteps(steps);
    if (normalizedSteps.values.isEmpty) {
      return null;
    }
    recovered = recovered || normalizedSteps.recovered;

    final normalizedId = _normalizeId(id, seenIds);
    recovered = recovered || normalizedId.recovered;

    return _StorageItem(
      WorkTemplate(
        id: normalizedId.value,
        title: normalizedTitle.value,
        steps: normalizedSteps.values,
      ),
      recovered,
    );
  }

  static _StorageList<String> _normalizeSteps(List<dynamic> rawSteps) {
    var recovered = false;
    final steps = <String>[];
    final scanLimit = rawSteps.length > maxRawStepsPerEntry
        ? maxRawStepsPerEntry
        : rawSteps.length;
    if (rawSteps.length > scanLimit) {
      recovered = true;
    }

    for (var index = 0; index < scanLimit; index++) {
      if (steps.length == maxStepsPerTemplate) {
        recovered = true;
        break;
      }
      final step = _normalizeRequiredText(rawSteps[index], maxStepLength);
      if (step == null) {
        recovered = true;
        continue;
      }

      steps.add(step.value);
      recovered = recovered || step.recovered;
    }

    return _StorageList(steps, recovered);
  }

  static _StorageList<WorkAttachment> _normalizeAttachments(
    Object? raw,
    int remainingEncodedBytes, {
    bool allowLegacyHeicDowngrade = false,
  }) {
    if (raw == null) {
      return const _StorageList(<WorkAttachment>[], false);
    }
    if (raw is! List) {
      return const _StorageList(<WorkAttachment>[], true);
    }

    var recovered = false;
    var remainingBudget = remainingEncodedBytes;
    final attachments = <WorkAttachment>[];
    final seenIds = <String>{};
    var totalImagePixels = 0;
    final scanLimit = raw.length > maxRawAttachmentsPerEntry
        ? maxRawAttachmentsPerEntry
        : raw.length;
    if (raw.length > scanLimit) {
      recovered = true;
    }
    for (var index = 0; index < scanLimit; index++) {
      if (attachments.length == maxAttachmentsPerRun) {
        recovered = true;
        break;
      }
      final json = _asStringKeyedMap(raw[index]);
      if (json == null) {
        recovered = true;
        continue;
      }
      final hasUnknownKeys =
          json.keys.any((key) => !_attachmentKeys.contains(key));

      final rawDataBase64 = json['dataBase64'];
      if (rawDataBase64 is! String ||
          rawDataBase64.length > maxAttachmentEncodedLength + 1024) {
        recovered = true;
        continue;
      }
      if (rawDataBase64.trim().length > remainingBudget) {
        recovered = true;
        continue;
      }

      final attachment = _normalizeAttachmentFields(
        rawId: json['id'],
        rawName: json['name'],
        rawDataBase64: rawDataBase64,
        rawMimeType: json['mimeType'],
        seenIds: seenIds,
        remainingImagePixels: maxImagePixelsPerRun - totalImagePixels,
        allowLegacyHeicDowngrade: allowLegacyHeicDowngrade,
      );
      if (attachment == null) {
        recovered = true;
        continue;
      }

      if (attachment.value.dataBase64.length > remainingBudget) {
        recovered = true;
        continue;
      }

      remainingBudget -= attachment.value.dataBase64.length;
      totalImagePixels += attachment.imagePixels;
      attachments.add(attachment.value);
      recovered = recovered || attachment.recovered || hasUnknownKeys;
    }

    return _StorageList(attachments, recovered);
  }

  static Uint8List? tryDecodeAttachmentBase64(String dataBase64) {
    final decodedLength = WorkAttachment.validatedDecodedLength(
      dataBase64,
      maxDecodedBytes: maxAttachmentBytes,
    );
    if (decodedLength == null) {
      return null;
    }
    try {
      final bytes = base64Decode(dataBase64);
      if (bytes.lengthInBytes != decodedLength ||
          bytes.lengthInBytes > maxAttachmentBytes) {
        return null;
      }
      return bytes;
    } on FormatException {
      return null;
    }
  }

  static int runImagePixelCount(List<WorkAttachment> attachments) {
    var total = 0;
    for (final attachment in attachments) {
      if (!attachment.isImage) {
        continue;
      }
      final bytes = tryDecodeAttachmentBase64(attachment.dataBase64);
      if (bytes == null) {
        continue;
      }
      final inspection = inspectImageBytes(bytes);
      if (inspection.isValid) {
        total += inspection.totalPixels;
      }
    }
    return total;
  }

  static ImageHeaderInspection inspectImageBytes(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return _inspectPng(bytes);
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return _inspectJpeg(bytes);
    }
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38 &&
        (bytes[4] == 0x37 || bytes[4] == 0x39) &&
        bytes[5] == 0x61) {
      return _inspectGif(bytes);
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return _inspectWebp(bytes);
    }
    if (bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4D) {
      return _inspectBmp(bytes);
    }
    return const ImageHeaderInspection.notImage();
  }

  static bool _isWithinDimensionBounds(int width, int height) {
    return width > 0 &&
        height > 0 &&
        width <= maxImageDimension &&
        height <= maxImageDimension &&
        width * height <= maxImagePixels;
  }

  static bool _hasExifPrefix(Uint8List bytes, int offset, int end) {
    return offset + 6 <= end &&
        bytes[offset] == 0x45 &&
        bytes[offset + 1] == 0x78 &&
        bytes[offset + 2] == 0x69 &&
        bytes[offset + 3] == 0x66 &&
        bytes[offset + 4] == 0x00 &&
        bytes[offset + 5] == 0x00;
  }

  /// Parses TIFF IFD0 orientation tag (0x0112) within `[tiffStart, end)`.
  ///
  /// Returns `true` for orientations 5..8 (which swap display width/height),
  /// `false` for orientations 1..4, or `null` when missing/malformed.
  static bool? _parseTiffExifSwapsDimensions(
    Uint8List bytes,
    ByteData data,
    int tiffStart,
    int end,
  ) {
    if (tiffStart < 0 || end > bytes.length || end - tiffStart < 8) {
      return null;
    }
    final b0 = bytes[tiffStart];
    final b1 = bytes[tiffStart + 1];
    final Endian endian;
    if (b0 == 0x49 && b1 == 0x49) {
      endian = Endian.little;
    } else if (b0 == 0x4D && b1 == 0x4D) {
      endian = Endian.big;
    } else {
      return null;
    }
    if (data.getUint16(tiffStart + 2, endian) != 42) {
      return null;
    }
    final tiffLen = end - tiffStart;
    final ifd0Offset = data.getUint32(tiffStart + 4, endian);
    if (ifd0Offset < 8 || ifd0Offset > tiffLen - 2) {
      return null;
    }
    final ifd0Pos = tiffStart + ifd0Offset;
    final entryCount = data.getUint16(ifd0Pos, endian);
    final scanCount = entryCount > 128 ? 128 : entryCount;
    for (var i = 0; i < scanCount; i++) {
      final entryPos = ifd0Pos + 2 + i * 12;
      if (entryPos + 12 > end) {
        break;
      }
      if (data.getUint16(entryPos, endian) != 0x0112) {
        continue;
      }
      final type = data.getUint16(entryPos + 2, endian);
      final count = data.getUint32(entryPos + 4, endian);
      if (type != 3 || count != 1) {
        return null;
      }
      final orientation = data.getUint16(entryPos + 8, endian);
      if (orientation >= 1 && orientation <= 8) {
        return orientation >= 5 && orientation <= 8;
      }
      return null;
    }
    return null;
  }

  static ImageHeaderInspection _inspectPng(Uint8List bytes) {
    const mime = 'image/png';
    if (bytes.length < 33) {
      return const ImageHeaderInspection.invalid(mime);
    }
    final data = ByteData.sublistView(bytes);
    final ihdrLen = data.getUint32(8, Endian.big);
    final ihdrType = data.getUint32(12, Endian.big);
    if (ihdrLen != 13 || ihdrType != 0x49484452) {
      return const ImageHeaderInspection.invalid(mime);
    }
    final width = data.getUint32(16, Endian.big);
    final height = data.getUint32(20, Endian.big);
    final compression = bytes[26];
    final filter = bytes[27];
    final interlace = bytes[28];
    if (compression != 0 ||
        filter != 0 ||
        interlace > 1 ||
        !_isWithinDimensionBounds(width, height)) {
      return const ImageHeaderInspection.invalid(mime);
    }

    var offset = 33;
    var chunks = 0;
    var frameCount = 1;
    var fctlCount = 0;
    var cumulativeFramePixels = 0;
    var durationMs = 0;
    var hasActl = false;
    var sawIdat = false;
    var sawStopChunk = false;
    bool? exifSwaps;
    while (offset + 12 <= bytes.length && chunks < 512) {
      chunks++;
      final len = data.getUint32(offset, Endian.big);
      final type = data.getUint32(offset + 4, Endian.big);
      if (len > bytes.length - offset - 12) {
        return const ImageHeaderInspection.invalid(mime);
      }
      if (type == 0x6163544C) {
        // acTL (APNG animation control) must precede the first IDAT.
        if (hasActl || sawIdat || len != 8) {
          return const ImageHeaderInspection.invalid(mime);
        }
        final numFrames = data.getUint32(offset + 8, Endian.big);
        if (numFrames <= 0 ||
            numFrames > maxImageFrames ||
            width * height * numFrames > maxImagePixels) {
          return const ImageHeaderInspection.invalid(mime);
        }
        frameCount = numFrames;
        hasActl = true;
      } else if (type == 0x6663544C) {
        // fcTL (APNG frame control)
        if (!hasActl || len != 26) {
          return const ImageHeaderInspection.invalid(mime);
        }
        fctlCount++;
        if (fctlCount > maxImageFrames || fctlCount > frameCount) {
          return const ImageHeaderInspection.invalid(mime);
        }
        final fw = data.getUint32(offset + 12, Endian.big);
        final fh = data.getUint32(offset + 16, Endian.big);
        final xOffset = data.getUint32(offset + 20, Endian.big);
        final yOffset = data.getUint32(offset + 24, Endian.big);
        if (fw == 0 ||
            fh == 0 ||
            fw > width ||
            fh > height ||
            xOffset > width - fw ||
            yOffset > height - fh) {
          return const ImageHeaderInspection.invalid(mime);
        }
        cumulativeFramePixels += fw * fh;
        if (cumulativeFramePixels > maxImagePixels) {
          return const ImageHeaderInspection.invalid(mime);
        }
        final delayNum = data.getUint16(offset + 28, Endian.big);
        final delayDen = data.getUint16(offset + 30, Endian.big);
        final den = delayDen == 0 ? 100 : delayDen;
        durationMs += (delayNum * 1000) ~/ den;
        if (durationMs > maxImageDurationMs) {
          return const ImageHeaderInspection.invalid(mime);
        }
      } else if (type == 0x65584966 && exifSwaps == null) {
        // eXIf (PNG EXIF orientation)
        final payloadStart = offset + 8;
        final payloadEnd = payloadStart + len;
        final tiffStart = _hasExifPrefix(bytes, payloadStart, payloadEnd)
            ? payloadStart + 6
            : payloadStart;
        exifSwaps = _parseTiffExifSwapsDimensions(
          bytes,
          data,
          tiffStart,
          payloadEnd,
        );
      } else if (type == 0x49454E44) {
        // IEND
        sawStopChunk = true;
        break;
      } else if (type == 0x49444154) {
        // IDAT: continue scanning still PNGs so post-IDAT eXIf chunks are read.
        sawIdat = true;
      }
      offset += 12 + len;
    }
    if (!sawStopChunk && !(sawIdat && !hasActl)) {
      return const ImageHeaderInspection.invalid(mime);
    }

    final totalPixels = max(width * height * frameCount, cumulativeFramePixels);
    if (totalPixels > maxImagePixels) {
      return const ImageHeaderInspection.invalid(mime);
    }

    return ImageHeaderInspection.valid(
      mimeType: mime,
      width: width,
      height: height,
      frameCount: frameCount,
      durationMs: durationMs,
      totalPixels: totalPixels,
      swapsDisplayDimensions: exifSwaps ?? false,
    );
  }

  static ImageHeaderInspection _inspectJpeg(Uint8List bytes) {
    const mime = 'image/jpeg';
    final data = ByteData.sublistView(bytes);
    var offset = 2;
    var markers = 0;
    int? sofWidth;
    int? sofHeight;
    bool? exifSwaps;
    var sawEndOfHeaders = false;
    while (offset < bytes.length && markers < 512) {
      if (bytes[offset] != 0xFF) {
        return const ImageHeaderInspection.invalid(mime);
      }
      while (offset < bytes.length && bytes[offset] == 0xFF) {
        offset++;
      }
      if (offset >= bytes.length) {
        break;
      }
      final marker = bytes[offset++];
      markers++;
      if (marker == 0x00) {
        return const ImageHeaderInspection.invalid(mime);
      }
      if (marker == 0xD9 || marker == 0xDA) {
        sawEndOfHeaders = true;
        break;
      }
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) {
        continue;
      }
      if (offset + 2 > bytes.length) {
        return const ImageHeaderInspection.invalid(mime);
      }
      final segLen = data.getUint16(offset, Endian.big);
      if (segLen < 2 || segLen > bytes.length - offset) {
        return const ImageHeaderInspection.invalid(mime);
      }
      if (marker == 0xE1 && exifSwaps == null) {
        final payloadStart = offset + 2;
        final payloadEnd = offset + segLen;
        if (_hasExifPrefix(bytes, payloadStart, payloadEnd)) {
          exifSwaps = _parseTiffExifSwapsDimensions(
            bytes,
            data,
            payloadStart + 6,
            payloadEnd,
          );
        }
      }
      final isSof = marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC;
      if (isSof) {
        if (sofWidth != null || segLen < 8) {
          return const ImageHeaderInspection.invalid(mime);
        }
        final height = data.getUint16(offset + 3, Endian.big);
        final width = data.getUint16(offset + 5, Endian.big);
        if (!_isWithinDimensionBounds(width, height)) {
          return const ImageHeaderInspection.invalid(mime);
        }
        sofWidth = width;
        sofHeight = height;
      }
      offset += segLen;
    }
    if (!sawEndOfHeaders || sofWidth == null || sofHeight == null) {
      return const ImageHeaderInspection.invalid(mime);
    }
    return ImageHeaderInspection.valid(
      mimeType: mime,
      width: sofWidth,
      height: sofHeight,
      swapsDisplayDimensions: exifSwaps ?? false,
    );
  }

  static ImageHeaderInspection _inspectGif(Uint8List bytes) {
    const mime = 'image/gif';
    if (bytes.length < 13) {
      return const ImageHeaderInspection.invalid(mime);
    }
    final data = ByteData.sublistView(bytes);
    final width = data.getUint16(6, Endian.little);
    final height = data.getUint16(8, Endian.little);
    if (!_isWithinDimensionBounds(width, height)) {
      return const ImageHeaderInspection.invalid(mime);
    }
    final packed = bytes[10];
    final gctSize = (packed & 0x80) != 0 ? 3 * (1 << ((packed & 0x07) + 1)) : 0;
    var offset = 13 + gctSize;
    if (offset > bytes.length) {
      return const ImageHeaderInspection.invalid(mime);
    }

    var frameCount = 0;
    var cumulativeFramePixels = 0;
    var durationMs = 0;
    var blocks = 0;
    var remainingSubBlocks = maxGifSubBlocks;
    var sawTrailer = false;
    while (offset < bytes.length && blocks < 1024) {
      final introducer = bytes[offset];
      if (introducer == 0x3B) {
        sawTrailer = true;
        break;
      }
      blocks++;
      if (introducer == 0x2C) {
        if (offset + 10 > bytes.length) {
          return const ImageHeaderInspection.invalid(mime);
        }
        frameCount++;
        if (frameCount > maxImageFrames ||
            width * height * frameCount > maxImagePixels) {
          return const ImageHeaderInspection.invalid(mime);
        }
        final left = data.getUint16(offset + 1, Endian.little);
        final top = data.getUint16(offset + 3, Endian.little);
        final fw = data.getUint16(offset + 5, Endian.little);
        final fh = data.getUint16(offset + 7, Endian.little);
        if (!_isWithinDimensionBounds(fw, fh) ||
            left > width - fw ||
            top > height - fh) {
          return const ImageHeaderInspection.invalid(mime);
        }
        cumulativeFramePixels += fw * fh;
        if (cumulativeFramePixels > maxImagePixels) {
          return const ImageHeaderInspection.invalid(mime);
        }
        final lctPacked = bytes[offset + 9];
        final lctSize =
            (lctPacked & 0x80) != 0 ? 3 * (1 << ((lctPacked & 0x07) + 1)) : 0;
        final lzwOffset = offset + 10 + lctSize;
        if (lzwOffset >= bytes.length) {
          return const ImageHeaderInspection.invalid(mime);
        }
        final lzwMinCodeSize = bytes[lzwOffset];
        if (lzwMinCodeSize < 2 || lzwMinCodeSize > 12) {
          return const ImageHeaderInspection.invalid(mime);
        }
        final skipped =
            _skipGifSubBlocks(bytes, lzwOffset + 1, remainingSubBlocks);
        if (skipped == null) {
          return const ImageHeaderInspection.invalid(mime);
        }
        offset = skipped.nextOffset;
        remainingSubBlocks = skipped.remainingSubBlocks;
      } else if (introducer == 0x21) {
        if (offset + 2 > bytes.length) {
          return const ImageHeaderInspection.invalid(mime);
        }
        final label = bytes[offset + 1];
        offset += 2;
        if (label == 0xF9) {
          if (offset + 6 > bytes.length ||
              bytes[offset] != 4 ||
              bytes[offset + 5] != 0) {
            return const ImageHeaderInspection.invalid(mime);
          }
          final delayCs = data.getUint16(offset + 2, Endian.little);
          durationMs += delayCs * 10;
          if (durationMs > maxImageDurationMs) {
            return const ImageHeaderInspection.invalid(mime);
          }
          offset += 6;
        } else {
          final skipped = _skipGifSubBlocks(bytes, offset, remainingSubBlocks);
          if (skipped == null) {
            return const ImageHeaderInspection.invalid(mime);
          }
          offset = skipped.nextOffset;
          remainingSubBlocks = skipped.remainingSubBlocks;
        }
      } else {
        return const ImageHeaderInspection.invalid(mime);
      }
    }
    if (!sawTrailer || frameCount == 0) {
      return const ImageHeaderInspection.invalid(mime);
    }

    final totalPixels = max(width * height * frameCount, cumulativeFramePixels);
    if (totalPixels > maxImagePixels) {
      return const ImageHeaderInspection.invalid(mime);
    }

    return ImageHeaderInspection.valid(
      mimeType: mime,
      width: width,
      height: height,
      frameCount: frameCount,
      durationMs: durationMs,
      totalPixels: totalPixels,
    );
  }

  static _GifSubBlockResult? _skipGifSubBlocks(
    Uint8List bytes,
    int offset,
    int maxSubBlocks,
  ) {
    if (offset > bytes.length || maxSubBlocks < 0) {
      return null;
    }
    var remaining = maxSubBlocks;
    while (offset < bytes.length) {
      final subLen = bytes[offset++];
      if (subLen == 0) {
        return _GifSubBlockResult(offset, remaining);
      }
      if (remaining == 0 || subLen > bytes.length - offset) {
        return null;
      }
      remaining--;
      offset += subLen;
    }
    return null;
  }

  static ImageHeaderInspection _inspectWebp(Uint8List bytes) {
    const mime = 'image/webp';
    if (bytes.length < 20) {
      return const ImageHeaderInspection.invalid(mime);
    }
    final data = ByteData.sublistView(bytes);
    final riffSize = data.getUint32(4, Endian.little);
    if (riffSize != bytes.length - 8) {
      return const ImageHeaderInspection.invalid(mime);
    }
    final fourCc = data.getUint32(12, Endian.big);
    final chunkSize = data.getUint32(16, Endian.little);
    final paddedChunkSize = chunkSize + (chunkSize.isOdd ? 1 : 0);
    if (fourCc == 0x56503820) {
      // VP8 (lossy)
      if (bytes.length < 30 ||
          chunkSize < 10 ||
          (chunkSize != bytes.length - 20 &&
              paddedChunkSize != bytes.length - 20) ||
          bytes[23] != 0x9D ||
          bytes[24] != 0x01 ||
          bytes[25] != 0x2A) {
        return const ImageHeaderInspection.invalid(mime);
      }
      final width = data.getUint16(26, Endian.little) & 0x3FFF;
      final height = data.getUint16(28, Endian.little) & 0x3FFF;
      if (!_isWithinDimensionBounds(width, height)) {
        return const ImageHeaderInspection.invalid(mime);
      }
      return ImageHeaderInspection.valid(
        mimeType: mime,
        width: width,
        height: height,
      );
    }
    if (fourCc == 0x5650384C) {
      // VP8L (lossless)
      if (bytes.length < 25 ||
          chunkSize < 5 ||
          (chunkSize != bytes.length - 20 &&
              paddedChunkSize != bytes.length - 20) ||
          bytes[20] != 0x2F) {
        return const ImageHeaderInspection.invalid(mime);
      }
      final bits = data.getUint32(21, Endian.little);
      final width = (bits & 0x3FFF) + 1;
      final height = ((bits >> 14) & 0x3FFF) + 1;
      if (!_isWithinDimensionBounds(width, height)) {
        return const ImageHeaderInspection.invalid(mime);
      }
      return ImageHeaderInspection.valid(
        mimeType: mime,
        width: width,
        height: height,
      );
    }
    if (fourCc == 0x56503858) {
      // VP8X (extended)
      if (bytes.length < 30 || chunkSize != 10) {
        return const ImageHeaderInspection.invalid(mime);
      }
      final flags = bytes[20];
      final isAnimated = (flags & 0x02) != 0;
      final width = 1 + (bytes[24] | (bytes[25] << 8) | (bytes[26] << 16));
      final height = 1 + (bytes[27] | (bytes[28] << 8) | (bytes[29] << 16));
      if (!_isWithinDimensionBounds(width, height)) {
        return const ImageHeaderInspection.invalid(mime);
      }
      var offset = 30;
      var chunks = 0;
      var frameCount = 0;
      var cumulativeFramePixels = 0;
      var durationMs = 0;
      var sawStillImage = false;
      bool? exifSwaps;
      while (offset + 8 <= bytes.length && chunks < 512) {
        chunks++;
        final tag = data.getUint32(offset, Endian.big);
        final len = data.getUint32(offset + 4, Endian.little);
        final padded = len + (len & 1);
        if (len > bytes.length - offset - 8) {
          return const ImageHeaderInspection.invalid(mime);
        }
        final advance = padded <= bytes.length - offset - 8 ? padded : len;
        if (tag == 0x414E4D46) {
          // ANMF
          if (!isAnimated || len < 16) {
            return const ImageHeaderInspection.invalid(mime);
          }
          frameCount++;
          if (frameCount > maxImageFrames ||
              width * height * frameCount > maxImagePixels) {
            return const ImageHeaderInspection.invalid(mime);
          }
          final p = offset + 8;
          final frameX =
              2 * (bytes[p] | (bytes[p + 1] << 8) | (bytes[p + 2] << 16));
          final frameY =
              2 * (bytes[p + 3] | (bytes[p + 4] << 8) | (bytes[p + 5] << 16));
          final frameWidth =
              1 + (bytes[p + 6] | (bytes[p + 7] << 8) | (bytes[p + 8] << 16));
          final frameHeight =
              1 + (bytes[p + 9] | (bytes[p + 10] << 8) | (bytes[p + 11] << 16));
          if (!_isWithinDimensionBounds(frameWidth, frameHeight) ||
              frameX > width - frameWidth ||
              frameY > height - frameHeight) {
            return const ImageHeaderInspection.invalid(mime);
          }
          cumulativeFramePixels += frameWidth * frameHeight;
          if (cumulativeFramePixels > maxImagePixels) {
            return const ImageHeaderInspection.invalid(mime);
          }
          final frameDur =
              bytes[p + 12] | (bytes[p + 13] << 8) | (bytes[p + 14] << 16);
          durationMs += frameDur;
          if (durationMs > maxImageDurationMs) {
            return const ImageHeaderInspection.invalid(mime);
          }
          if (!_validateWebpAnmfSubChunks(
            bytes,
            data,
            p + 16,
            p + len,
            frameWidth,
            frameHeight,
          )) {
            return const ImageHeaderInspection.invalid(mime);
          }
        } else if (tag == 0x56503820) {
          // VP8 (lossy) inside VP8X
          if (len < 10 ||
              bytes[offset + 11] != 0x9D ||
              bytes[offset + 12] != 0x01 ||
              bytes[offset + 13] != 0x2A) {
            return const ImageHeaderInspection.invalid(mime);
          }
          final fw = data.getUint16(offset + 14, Endian.little) & 0x3FFF;
          final fh = data.getUint16(offset + 16, Endian.little) & 0x3FFF;
          if (!_isWithinDimensionBounds(fw, fh) || fw > width || fh > height) {
            return const ImageHeaderInspection.invalid(mime);
          }
          sawStillImage = true;
        } else if (tag == 0x5650384C) {
          // VP8L (lossless) inside VP8X
          if (len < 5 || bytes[offset + 8] != 0x2F) {
            return const ImageHeaderInspection.invalid(mime);
          }
          final bits = data.getUint32(offset + 9, Endian.little);
          final fw = (bits & 0x3FFF) + 1;
          final fh = ((bits >> 14) & 0x3FFF) + 1;
          if (!_isWithinDimensionBounds(fw, fh) || fw > width || fh > height) {
            return const ImageHeaderInspection.invalid(mime);
          }
          sawStillImage = true;
        } else if (tag == 0x45584946 && exifSwaps == null) {
          // EXIF
          final payloadStart = offset + 8;
          final payloadEnd = payloadStart + len;
          final tiffStart = _hasExifPrefix(bytes, payloadStart, payloadEnd)
              ? payloadStart + 6
              : payloadStart;
          exifSwaps = _parseTiffExifSwapsDimensions(
            bytes,
            data,
            tiffStart,
            payloadEnd,
          );
        }
        offset += 8 + advance;
      }
      if (chunks >= 512 || (isAnimated ? frameCount == 0 : !sawStillImage)) {
        return const ImageHeaderInspection.invalid(mime);
      }
      final resolvedFrames = isAnimated ? frameCount : 1;
      final totalPixels = isAnimated
          ? max(width * height * resolvedFrames, cumulativeFramePixels)
          : width * height;
      if (totalPixels > maxImagePixels) {
        return const ImageHeaderInspection.invalid(mime);
      }
      return ImageHeaderInspection.valid(
        mimeType: mime,
        width: width,
        height: height,
        frameCount: resolvedFrames,
        durationMs: durationMs,
        totalPixels: totalPixels,
        swapsDisplayDimensions: exifSwaps ?? false,
      );
    }
    return const ImageHeaderInspection.invalid(mime);
  }

  static bool _validateWebpAnmfSubChunks(
    Uint8List bytes,
    ByteData data,
    int start,
    int end,
    int frameWidth,
    int frameHeight,
  ) {
    var subOffset = start;
    var subChunks = 0;
    while (subOffset + 8 <= end && subChunks < 16) {
      subChunks++;
      final subTag = data.getUint32(subOffset, Endian.big);
      final subLen = data.getUint32(subOffset + 4, Endian.little);
      final subPadded = subLen + (subLen & 1);
      if (subLen > end - subOffset - 8) {
        return false;
      }
      if (subTag == 0x56503820) {
        if (subLen < 10 ||
            bytes[subOffset + 11] != 0x9D ||
            bytes[subOffset + 12] != 0x01 ||
            bytes[subOffset + 13] != 0x2A) {
          return false;
        }
        final fw = data.getUint16(subOffset + 14, Endian.little) & 0x3FFF;
        final fh = data.getUint16(subOffset + 16, Endian.little) & 0x3FFF;
        if (!_isWithinDimensionBounds(fw, fh) ||
            fw > frameWidth ||
            fh > frameHeight) {
          return false;
        }
      } else if (subTag == 0x5650384C) {
        if (subLen < 5 || bytes[subOffset + 8] != 0x2F) {
          return false;
        }
        final bits = data.getUint32(subOffset + 9, Endian.little);
        final fw = (bits & 0x3FFF) + 1;
        final fh = ((bits >> 14) & 0x3FFF) + 1;
        if (!_isWithinDimensionBounds(fw, fh) ||
            fw > frameWidth ||
            fh > frameHeight) {
          return false;
        }
      }
      final advance = subPadded <= end - subOffset - 8 ? subPadded : subLen;
      subOffset += 8 + advance;
    }
    return subChunks < 16;
  }

  static ImageHeaderInspection _inspectBmp(Uint8List bytes) {
    const mime = 'image/bmp';
    if (bytes.length < 26) {
      return const ImageHeaderInspection.invalid(mime);
    }
    final data = ByteData.sublistView(bytes);
    final pixelOffset = data.getUint32(10, Endian.little);
    final dibSize = data.getUint32(14, Endian.little);
    int width;
    int height;
    if (dibSize == 12) {
      if (pixelOffset > bytes.length) {
        return const ImageHeaderInspection.invalid(mime);
      }
      width = data.getUint16(18, Endian.little);
      height = data.getUint16(20, Endian.little);
    } else if (dibSize >= 40) {
      if (bytes.length < 54 ||
          dibSize > bytes.length - 14 ||
          pixelOffset > bytes.length) {
        return const ImageHeaderInspection.invalid(mime);
      }
      width = data.getInt32(18, Endian.little);
      final rawHeight = data.getInt32(22, Endian.little);
      if (rawHeight == 0 || rawHeight == -0x80000000) {
        return const ImageHeaderInspection.invalid(mime);
      }
      height = rawHeight.abs();
    } else {
      return const ImageHeaderInspection.invalid(mime);
    }
    if (!_isWithinDimensionBounds(width, height)) {
      return const ImageHeaderInspection.invalid(mime);
    }
    return ImageHeaderInspection.valid(
      mimeType: mime,
      width: width,
      height: height,
    );
  }

  static String? sanitizeAttachmentName(
    String raw, {
    int maxLength = maxAttachmentNameLength,
  }) {
    final slashIndex = raw.lastIndexOf('/');
    final backslashIndex = raw.lastIndexOf('\\');
    final sepIndex = slashIndex > backslashIndex ? slashIndex : backslashIndex;
    final tail = sepIndex >= 0 ? raw.substring(sepIndex + 1) : raw;
    if (tail.isEmpty) {
      return null;
    }
    final limited = _sanitizeBoundedText(
      tail,
      maxLength,
      allowNewlines: false,
    );
    if (limited.isEmpty || _dotOnlyName.hasMatch(limited)) {
      return null;
    }
    return limited;
  }

  static String sanitizeSingleLineText(String raw, {required int maxLength}) {
    return _sanitizeBoundedText(raw, maxLength, allowNewlines: false);
  }

  /// Sanitizes and trims [raw], returning `null` if the sanitized result
  /// exceeds [maxLength] UTF-16 code units (or [raw] exceeds the scan cap).
  static String? trySanitizeText(
    String raw, {
    required int maxLength,
    bool allowNewlines = false,
  }) {
    if (maxLength <= 0) {
      return null;
    }
    final scanCap = max(maxRawTextScanLength, maxLength * 8);
    if (raw.length > scanCap) {
      return null;
    }
    final buffer = StringBuffer();
    final pendingWhitespace = StringBuffer();
    var written = 0;
    var pendingWhitespaceCount = 0;
    for (var i = 0; i < raw.length; i++) {
      var unit = raw.codeUnitAt(i);
      if (allowNewlines && unit == 0x0D) {
        if (i + 1 < raw.length && raw.codeUnitAt(i + 1) == 0x0A) {
          i++;
        }
        unit = 0x0A;
      } else if (allowNewlines && (unit == 0x2028 || unit == 0x2029)) {
        unit = 0x0A;
      }
      if (_isUnsafeCodeUnit(unit, allowNewlines: allowNewlines)) {
        continue;
      }
      if (_isTrimWhitespace(unit)) {
        if (written == 0) {
          continue;
        }
        pendingWhitespaceCount++;
        if (written + pendingWhitespaceCount <= maxLength) {
          pendingWhitespace.writeCharCode(unit);
        }
        continue;
      }
      if (unit >= 0xD800 && unit <= 0xDBFF) {
        if (i + 1 < raw.length) {
          final next = raw.codeUnitAt(i + 1);
          if (next >= 0xDC00 && next <= 0xDFFF) {
            if (written + pendingWhitespaceCount + 2 > maxLength) {
              return null;
            }
            if (pendingWhitespaceCount > 0) {
              buffer.write(pendingWhitespace.toString());
              pendingWhitespace.clear();
              written += pendingWhitespaceCount;
              pendingWhitespaceCount = 0;
            }
            buffer
              ..writeCharCode(unit)
              ..writeCharCode(next);
            written += 2;
            i++;
          }
        }
        continue;
      }
      if (unit >= 0xDC00 && unit <= 0xDFFF) {
        continue;
      }
      if (written + pendingWhitespaceCount + 1 > maxLength) {
        return null;
      }
      if (pendingWhitespaceCount > 0) {
        buffer.write(pendingWhitespace.toString());
        pendingWhitespace.clear();
        written += pendingWhitespaceCount;
        pendingWhitespaceCount = 0;
      }
      buffer.writeCharCode(unit);
      written++;
    }
    return buffer.toString();
  }

  static String? detectNonImageMimeType(String fileName, Uint8List bytes) {
    final sanitized = sanitizeAttachmentName(fileName);
    if (sanitized == null) {
      return null;
    }
    final dotIndex = sanitized.lastIndexOf('.');
    if (dotIndex <= 0 || dotIndex == sanitized.length - 1) {
      return null;
    }
    final extension = sanitized.substring(dotIndex + 1).toLowerCase();
    return switch (extension) {
      'pdf' => _hasPdfMagic(bytes) ? 'application/pdf' : null,
      'txt' => 'text/plain',
      'csv' => 'text/csv',
      _ => null,
    };
  }

  static bool _hasPdfMagic(Uint8List bytes) {
    return bytes.length >= 5 &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46 &&
        bytes[4] == 0x2D;
  }

  static bool _isIsoBmffHeic(Uint8List bytes) {
    if (bytes.length < 16 ||
        bytes[4] != 0x66 ||
        bytes[5] != 0x74 ||
        bytes[6] != 0x79 ||
        bytes[7] != 0x70) {
      return false;
    }

    final data = ByteData.sublistView(bytes);
    final boxSize = data.getUint32(0, Endian.big);
    late final int boxEnd;
    late final int majorOffset;
    late final int compatStart;

    if (boxSize == 0) {
      boxEnd = bytes.length;
      majorOffset = 8;
      compatStart = 16;
    } else if (boxSize == 1) {
      if (bytes.length < 24) {
        return false;
      }
      final sizeHigh = data.getUint32(8, Endian.big);
      final sizeLow = data.getUint32(12, Endian.big);
      if (sizeHigh != 0 || sizeLow < 24 || sizeLow > bytes.length) {
        return false;
      }
      boxEnd = sizeLow;
      majorOffset = 16;
      compatStart = 24;
    } else if (boxSize >= 16) {
      if (boxSize > bytes.length) {
        return false;
      }
      boxEnd = boxSize;
      majorOffset = 8;
      compatStart = 16;
    } else {
      return false;
    }

    if (compatStart > boxEnd) {
      return false;
    }

    const heicBrands = <String>{
      'heic',
      'heix',
      'hevc',
      'hevx',
      'mif1',
      'msf1',
    };
    if (heicBrands.contains(_fourCcAt(bytes, majorOffset))) {
      return true;
    }

    var checkedCompat = 0;
    for (var pos = compatStart;
        pos + 4 <= boxEnd && checkedCompat < 32;
        pos += 4) {
      checkedCompat++;
      if (heicBrands.contains(_fourCcAt(bytes, pos))) {
        return true;
      }
    }
    return false;
  }

  static String _fourCcAt(Uint8List bytes, int offset) {
    return String.fromCharCodes([
      bytes[offset],
      bytes[offset + 1],
      bytes[offset + 2],
      bytes[offset + 3],
    ]);
  }

  static _NormalizedAttachment? _normalizeAttachment(
    WorkAttachment attachment,
    Set<String> seenIds, {
    required int remainingImagePixels,
  }) {
    return _normalizeAttachmentFields(
      rawId: attachment.id,
      rawName: attachment.name,
      rawDataBase64: attachment.dataBase64,
      rawMimeType: attachment.mimeType,
      seenIds: seenIds,
      remainingImagePixels: remainingImagePixels,
    );
  }

  static _NormalizedAttachment? _normalizeAttachmentFields({
    required Object? rawId,
    required Object? rawName,
    required Object? rawDataBase64,
    required Object? rawMimeType,
    required Set<String> seenIds,
    required int remainingImagePixels,
    bool allowLegacyHeicDowngrade = false,
  }) {
    if (rawName is! String || rawDataBase64 is! String) {
      return null;
    }

    var recovered = false;

    final sanitizedName = sanitizeAttachmentName(rawName);
    if (sanitizedName == null) {
      return null;
    }
    recovered = recovered || sanitizedName != rawName;

    if (rawDataBase64.length > maxAttachmentEncodedLength + 1024) {
      return null;
    }
    final dataBase64 = rawDataBase64.trim();
    if (dataBase64.isEmpty || dataBase64.length > maxAttachmentEncodedLength) {
      return null;
    }
    recovered = recovered || dataBase64 != rawDataBase64;

    final bytes = tryDecodeAttachmentBase64(dataBase64);
    if (bytes == null) {
      return null;
    }

    String? mimeType;
    if (rawMimeType != null) {
      if (rawMimeType is! String || rawMimeType.length > maxMimeTypeLength) {
        recovered = true;
      } else {
        final normalizedMime = rawMimeType.trim().toLowerCase();
        recovered = recovered || normalizedMime != rawMimeType;
        if (normalizedMime.isEmpty) {
          recovered = true;
        } else {
          mimeType = normalizedMime;
        }
      }
    }

    var imagePixels = 0;
    if (mimeType != null && mimeType.startsWith('image/')) {
      final inspection = inspectImageBytes(bytes);
      if (inspection.isRecognizedImage) {
        if (!inspection.isValid ||
            inspection.totalPixels > remainingImagePixels) {
          return null;
        }
        if (mimeType != inspection.mimeType) {
          mimeType = inspection.mimeType;
          recovered = true;
        }
        imagePixels = inspection.totalPixels;
      } else if (mimeType == 'image/heic' && _isIsoBmffHeic(bytes)) {
        mimeType = null;
        if (!allowLegacyHeicDowngrade) {
          recovered = true;
        }
      } else {
        return null;
      }
    } else if (mimeType != null) {
      if (!allowedNonImageMimeTypes.contains(mimeType) ||
          (mimeType == 'application/pdf' && !_hasPdfMagic(bytes))) {
        mimeType = null;
        recovered = true;
      }
    }

    final id = _normalizeId(rawId, seenIds);
    recovered = recovered || id.recovered;

    return _NormalizedAttachment(
      WorkAttachment(
        id: id.value,
        name: sanitizedName,
        dataBase64: dataBase64,
        mimeType: mimeType,
      ),
      recovered,
      imagePixels,
    );
  }

  static _StorageItem<String> _normalizeId(
    Object? raw,
    Set<String> seenIds,
  ) {
    var recovered = false;
    var id = '';

    if (raw is String) {
      if (raw.length <= maxIdLength * 2) {
        final sanitized = trySanitizeText(
          raw,
          maxLength: maxIdLength,
        );
        if (sanitized != null) {
          id = sanitized;
        }
      }
      recovered = id != raw;
    } else {
      recovered = true;
    }

    if (id.isEmpty || seenIds.contains(id)) {
      recovered = true;
      id = _uniqueNewId(seenIds);
    }

    seenIds.add(id);
    return _StorageItem(id, recovered);
  }

  static _StorageItem<String>? _normalizeRequiredText(
    Object? raw,
    int maxLength, {
    bool allowNewlines = false,
  }) {
    if (raw is! String) {
      return null;
    }

    final limited = _sanitizeBoundedText(
      raw,
      maxLength,
      allowNewlines: allowNewlines,
    );
    if (limited.isEmpty) {
      return null;
    }
    return _StorageItem(limited, raw != limited);
  }

  static String? _normalizeOptionalText(
    Object? raw,
    int maxLength, {
    bool allowNewlines = false,
  }) {
    if (raw is! String) {
      return null;
    }

    final limited = _sanitizeBoundedText(
      raw,
      maxLength,
      allowNewlines: allowNewlines,
    );
    return limited.isEmpty ? null : limited;
  }

  static String _sanitizeBoundedText(
    String raw,
    int maxLength, {
    required bool allowNewlines,
  }) {
    if (raw.isEmpty || maxLength <= 0) {
      return '';
    }
    final scanCap = max(maxRawTextScanLength, maxLength * 8);
    final scanLimit = raw.length < scanCap ? raw.length : scanCap;
    final buffer = StringBuffer();
    var written = 0;
    for (var i = 0; i < scanLimit && written < maxLength; i++) {
      var unit = raw.codeUnitAt(i);
      if (allowNewlines && unit == 0x0D) {
        if (i + 1 < scanLimit && raw.codeUnitAt(i + 1) == 0x0A) {
          i++;
        }
        unit = 0x0A;
      } else if (allowNewlines && (unit == 0x2028 || unit == 0x2029)) {
        unit = 0x0A;
      }
      if (_isUnsafeCodeUnit(unit, allowNewlines: allowNewlines)) {
        continue;
      }
      if (written == 0 && _isTrimWhitespace(unit)) {
        continue;
      }
      if (unit >= 0xD800 && unit <= 0xDBFF) {
        if (i + 1 < scanLimit) {
          final next = raw.codeUnitAt(i + 1);
          if (next >= 0xDC00 && next <= 0xDFFF) {
            if (written + 2 > maxLength) {
              break;
            }
            buffer
              ..writeCharCode(unit)
              ..writeCharCode(next);
            written += 2;
            i++;
          }
        }
        continue;
      }
      if (unit >= 0xDC00 && unit <= 0xDFFF) {
        continue;
      }
      buffer.writeCharCode(unit);
      written++;
    }
    return buffer.toString().trim();
  }

  static bool _isUnsafeCodeUnit(int unit, {required bool allowNewlines}) {
    if (unit <= 0x1F) {
      if (allowNewlines && (unit == 0x09 || unit == 0x0A)) {
        return false;
      }
      return true;
    }
    if (unit == 0x7F || (unit >= 0x80 && unit <= 0x9F)) {
      return true;
    }
    if (unit == 0x061C ||
        unit == 0x200E ||
        unit == 0x200F ||
        (unit >= 0x2028 && unit <= 0x202E) ||
        (unit >= 0x2066 && unit <= 0x2069) ||
        unit == 0xFEFF) {
      return true;
    }
    return false;
  }

  static bool _isTrimWhitespace(int unit) {
    return unit == 0x20 ||
        unit == 0x09 ||
        unit == 0x0A ||
        unit == 0x0B ||
        unit == 0x0C ||
        unit == 0x0D ||
        unit == 0x85 ||
        unit == 0xA0 ||
        unit == 0x1680 ||
        (unit >= 0x2000 && unit <= 0x200A) ||
        unit == 0x2028 ||
        unit == 0x2029 ||
        unit == 0x202F ||
        unit == 0x205F ||
        unit == 0x3000 ||
        unit == 0xFEFF;
  }

  static _StorageItem<DateTime> _normalizeStartedAt(Object? raw) {
    if (raw is String && raw.length <= 64) {
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) {
        return _StorageItem(parsed, false);
      }
    }

    return _StorageItem(DateTime.now(), true);
  }

  static _StorageItem<DateTime?> _normalizeEndedAt(Object? raw) {
    if (raw == null) {
      return const _StorageItem(null, false);
    }

    if (raw is String && raw.length <= 64) {
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) {
        return _StorageItem(parsed, false);
      }
    }

    return const _StorageItem(null, true);
  }

  static Map<String, dynamic>? _asStringKeyedMap(Object? item) {
    if (item is! Map || item.length > maxJsonObjectFields) {
      return null;
    }

    final mapped = <String, dynamic>{};
    for (final entry in item.entries) {
      final key = entry.key;
      if (key is! String) {
        return null;
      }
      mapped[key] = entry.value;
    }
    return mapped;
  }

  static final Random _random = Random.secure();
  static int _idSequence = 0;

  static String newId() => _newId();

  static String _uniqueNewId(Set<String> existingIds) {
    String id;
    do {
      id = _newId();
    } while (existingIds.contains(id));
    return id;
  }

  static String _newId() {
    _idSequence = (_idSequence + 1) % 1000000;
    final randomPart = _random.nextInt(0x3fffffff).toRadixString(16);
    return '${DateTime.now().microsecondsSinceEpoch}-$_idSequence-$randomPart';
  }
}

class HanassikCapacityException implements Exception {
  const HanassikCapacityException(this.message);

  final String message;

  @override
  String toString() => message;
}

class _PendingRecoveryWrite {
  const _PendingRecoveryWrite({
    required this.delta,
    required this.write,
  });

  final int delta;
  final Future<void> Function() write;
}

class _GifSubBlockResult {
  const _GifSubBlockResult(this.nextOffset, this.remainingSubBlocks);

  final int nextOffset;
  final int remainingSubBlocks;
}

class _StorageItem<T> {
  const _StorageItem(this.value, this.recovered);

  final T value;
  final bool recovered;
}

class _StorageList<T> {
  const _StorageList(this.values, this.recovered);

  final List<T> values;
  final bool recovered;
}

class _PreferenceRead<T> {
  const _PreferenceRead(this.value, this.corrupted);

  final T value;
  final bool corrupted;
}

class _NormalizedAttachment {
  const _NormalizedAttachment(this.value, this.recovered, this.imagePixels);

  final WorkAttachment value;
  final bool recovered;
  final int imagePixels;
}
