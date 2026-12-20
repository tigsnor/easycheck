import 'package:flutter/material.dart';
import '../../../shared/presentation/display_text.dart';
import '../../../shared/presentation/input_range.dart';
import '../../../shared/presentation/mobile_input.dart';
import '../../experiments/domain/experiment.dart';

class TaskTimerSettings extends StatefulWidget {
  const TaskTimerSettings({
    super.key,
    required this.task,
    this.canScheduleReminder = true,
  });
  final ExperimentTask task;
  final bool canScheduleReminder;
  @override
  State<TaskTimerSettings> createState() => _TaskTimerSettingsState();
}

class _TaskTimerSettingsState extends State<TaskTimerSettings> {
  late final TextEditingController _minutes;
  final _minutesFocus = FocusNode();
  late bool _reminder;
  String? _error;
  @override
  void initState() {
    super.initState();
    _minutes = TextEditingController(
        text: widget.task.plannedMinutes?.toString() ?? '');
    _reminder = widget.canScheduleReminder && widget.task.reminderEnabled;
  }

  @override
  void dispose() {
    _minutesFocus.dispose();
    _minutes.dispose();
    super.dispose();
  }

  void _apply() {
    final text = _minutes.text.trim();
    final value = int.tryParse(text, radix: isNativeMobile ? 10 : null);
    final invalid = text.isNotEmpty && !validMinutes(value);
    if (invalid || (_reminder && value == null)) {
      setState(() => _error = widget.canScheduleReminder
          ? '$minuteMessage 알림에는 예정 시간이 필요합니다.'
          : minuteMessage);
      if (isNativeMobile) _minutesFocus.requestFocus();
      return;
    }
    Navigator.pop(
        context,
        widget.task
            .copyWith(plannedMinutes: value, reminderEnabled: _reminder));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('${widget.task.title.orPlaceholder('단계명 미입력')} 예정 시간'),
        content: SingleChildScrollView(
            keyboardDismissBehavior: isNativeMobile
                ? ScrollViewKeyboardDismissBehavior.onDrag
                : null,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              mobileRangeField(
                  controller: _minutes,
                  focus: _minutesFocus,
                  validate: minuteRange,
                  builder: (rangeError) => TextField(
                      focusNode: _minutesFocus,
                      onChanged: isNativeMobile
                          ? (_) {
                              if (_error != null) setState(() => _error = null);
                            }
                          : null,
                      key: const ValueKey('task-planned-minutes'),
                      autofocus: isNativeMobile && !widget.canScheduleReminder,
                      textInputAction: mobileDone,
                      controller: _minutes,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                          labelText: '예정 시간 (분)',
                          hintText: '예: 30, 60, 1440',
                          errorMaxLines: isNativeMobile ? 4 : null,
                          errorText: _error ?? rangeError))),
              if (widget.canScheduleReminder) ...[
                SwitchListTile(
                    key: const ValueKey('task-reminder-enabled'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('종료 알림'),
                    value: _reminder,
                    onChanged: (value) => setState(() {
                          _reminder = value;
                          if (isNativeMobile &&
                              !value &&
                              _minutes.text.trim().isEmpty) {
                            _error = null;
                          }
                        })),
                const Text(
                    '적용 후 상단 저장 또는 이 단계의 시작·완료 저장을 해야 예약에 반영됩니다. 알림 권한은 실행 화면에서 허용하세요. Android 절전·집중 모드 등으로 알림이 지연되거나 소리가 나지 않을 수 있습니다.'),
              ] else
                const Text('예정 시간은 실험 노트에 저장합니다. 기기 알림은 로컬 실험에서 설정할 수 있습니다.'),
              if (widget.task.startedAt != null)
                Text(widget.canScheduleReminder
                    ? '진행 중인 단계는 기존 시작 시각을 기준으로 예정 시각이 바뀝니다. 이미 지난 시각은 다시 알리지 않습니다.'
                    : '진행 중인 단계는 기존 시작 시각을 기준으로 예정 시각이 바뀝니다.'),
            ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('취소')),
          TextButton(
              onPressed: () => Navigator.pop(
                  context,
                  widget.task
                      .copyWith(plannedMinutes: null, reminderEnabled: false)),
              child: const Text('예정 시간 해제')),
          FilledButton(
              key: const ValueKey('apply-task-timer'),
              onPressed: _apply,
              child: const Text('적용')),
        ],
      );
}
