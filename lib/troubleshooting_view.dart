// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';

import 'hanassik_store.dart';
import 'models.dart';

class TroubleshootingSection extends StatefulWidget {
  const TroubleshootingSection({
    super.key,
    required this.run,
    required this.onAdd,
  });

  final WorkRun run;
  final Future<void> Function(TroubleshootingStage stage, String text) onAdd;

  @override
  State<TroubleshootingSection> createState() => _TroubleshootingSectionState();
}

class _TroubleshootingSectionState extends State<TroubleshootingSection>
    with AutomaticKeepAliveClientMixin<TroubleshootingSection> {
  final _textController = TextEditingController();
  TroubleshootingStage _stage = TroubleshootingStage.symptom;
  bool _editing = false;
  bool _saving = false;
  int _saveGeneration = 0;
  String? _error;

  @override
  bool get wantKeepAlive {
    final canAdd = widget.run.troubleshooting.length <
        HanassikStore.maxTroubleshootingEntries;
    return (_editing && canAdd) ||
        _saving ||
        _error != null ||
        _textController.text.isNotEmpty;
  }

  @override
  void didUpdateWidget(TroubleshootingSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.run.id != widget.run.id) {
      _saveGeneration++;
      _saving = false;
      _closeEditor();
      updateKeepAlive();
    } else if (oldWidget.run.troubleshooting.length !=
        widget.run.troubleshooting.length) {
      updateKeepAlive();
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final entries = widget.run.troubleshooting;
    final canAdd = entries.length < HanassikStore.maxTroubleshootingEntries;
    final textStyle = CupertinoTheme.of(context).textTheme.textStyle;
    final caption = textStyle.copyWith(
      fontSize: 13,
      color: CupertinoColors.secondaryLabel.resolveFrom(context),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '트러블슈팅 기록',
                style: textStyle.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (canAdd && !_editing)
              CupertinoButton(
                key: const ValueKey('troubleshooting_add'),
                minimumSize: const Size.square(48),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                onPressed: () {
                  setState(() => _editing = true);
                  updateKeepAlive();
                },
                child: const Text('기록 추가'),
              ),
          ],
        ),
        if (_editing && canAdd) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<TroubleshootingStage>(
              groupValue: _stage,
              children: {
                for (final stage in TroubleshootingStage.values)
                  stage: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 6,
                      ),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            stage.label,
                            maxLines: 1,
                            softWrap: false,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                  ),
              },
              onValueChanged: (stage) {
                if (stage != null && !_saving) {
                  setState(() => _stage = stage);
                }
              },
            ),
          ),
          const SizedBox(height: 8),
          CupertinoTextField(
            key: const ValueKey('troubleshooting_text'),
            controller: _textController,
            enabled: !_saving,
            placeholder: '기록 내용',
            minLines: 2,
            maxLines: 4,
            maxLength: HanassikStore.maxTroubleshootingTextLength,
            padding: const EdgeInsets.all(12),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
              updateKeepAlive();
            },
          ),
          if (_error case final message?)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: caption.copyWith(
                    color: const CupertinoDynamicColor.withBrightness(
                      color: Color(0xFFC62828),
                      darkColor: Color(0xFFFF453A),
                    ).resolveFrom(context),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                CupertinoButton(
                  minimumSize: const Size.square(48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  onPressed: _saving
                      ? null
                      : () {
                          setState(_closeEditor);
                          updateKeepAlive();
                        },
                  child: const Text('취소'),
                ),
                CupertinoButton.filled(
                  key: const ValueKey('troubleshooting_save'),
                  minimumSize: const Size.square(48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? Semantics(
                          label: '기록 저장 중',
                          child: CupertinoActivityIndicator(
                            color: CupertinoColors.label.resolveFrom(context),
                          ),
                        )
                      : const Text('기록 저장'),
                ),
              ],
            ),
          ),
        ],
        if (!canAdd)
          Text(
            '기록은 업무당 최대 ${HanassikStore.maxTroubleshootingEntries}개까지 추가할 수 있습니다.',
            style: caption,
          ),
        for (final entry in entries)
          Padding(
            key: ValueKey(entry.id),
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${entry.stage.label} · ${_formatLocalTime(entry.at)}',
                  style: caption,
                ),
                const SizedBox(height: 3),
                Text(entry.text, style: textStyle.copyWith(fontSize: 15)),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _save() async {
    if (_saving) return;

    final normalized = HanassikStore.trySanitizeText(
      _textController.text,
      maxLength: HanassikStore.maxTroubleshootingTextLength,
      allowNewlines: true,
    );
    if (normalized == null || normalized.isEmpty) {
      setState(() => _error = '장애 기록은 1~600자로 입력하세요.');
      updateKeepAlive();
      return;
    }

    final generation = ++_saveGeneration;
    final runId = widget.run.id;
    setState(() {
      _saving = true;
      _error = null;
    });
    updateKeepAlive();
    String? errorMessage;
    try {
      await widget.onAdd(_stage, normalized);
    } on OperationsException catch (error) {
      errorMessage = error.message;
    } on HanassikCapacityException catch (error) {
      errorMessage = error.message;
    } on Object {
      errorMessage = '기록을 저장하지 못했습니다.';
    }
    if (!mounted || generation != _saveGeneration || widget.run.id != runId) {
      return;
    }

    setState(() {
      _saving = false;
      if (errorMessage == null) {
        _closeEditor();
      } else {
        _error = errorMessage;
      }
    });
    updateKeepAlive();
  }

  void _closeEditor() {
    _editing = false;
    _stage = TroubleshootingStage.symptom;
    _error = null;
    _textController.clear();
  }

  String _formatLocalTime(DateTime value) {
    String twoDigits(int number) => number.toString().padLeft(2, '0');

    final date = value.toLocal();
    return '${date.year}.${twoDigits(date.month)}.${twoDigits(date.day)} '
        '${twoDigits(date.hour)}:${twoDigits(date.minute)}';
  }
}
