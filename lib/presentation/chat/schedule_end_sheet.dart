import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../config/app_theme.dart';
import '../../data/services/work_confirmation_service.dart';
import '../../widget/app_ui.dart';
import '../../widget/picker_sheets.dart';

class ChatRoomMoreMenu extends StatelessWidget {
  final bool isClient;
  final WorkSchedule? schedule;
  final VoidCallback? onProfile;
  final VoidCallback? onEndSchedule;

  const ChatRoomMoreMenu({
    super.key,
    required this.isClient,
    this.schedule,
    this.onProfile,
    this.onEndSchedule,
  });

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: '더보기',
    icon: const Icon(Icons.more_vert),
    onSelected: (value) {
      if (value == 'end') {
        onEndSchedule?.call();
      } else {
        onProfile?.call();
      }
    },
    itemBuilder:
        (_) => [
          if (onProfile != null)
            const PopupMenuItem(value: 'report', child: Text('신고·차단')),
          if (isClient && schedule != null && onEndSchedule != null)
            const PopupMenuItem(value: 'end', child: Text('그만 일하기로 했어요')),
        ],
  );
}

class ScheduleEndSheet extends StatefulWidget {
  final WorkSchedule schedule;
  final Future<void> Function(String lastDate, String? reason) onEnd;
  const ScheduleEndSheet({
    super.key,
    required this.schedule,
    required this.onEnd,
  });

  @override
  State<ScheduleEndSheet> createState() => _ScheduleEndSheetState();
}

class _ScheduleEndSheetState extends State<ScheduleEndSheet> {
  final _reason = TextEditingController();
  DateTime _lastDay = DateUtils.dateOnly(DateTime.now());
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await pickDateSheet(
      context,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
      initial: _lastDay,
      title: '마지막 근무일',
    );
    if (picked != null && mounted) setState(() => _lastDay = picked);
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onEnd(
        DateFormat('yyyy-MM-dd').format(_lastDay),
        _reason.text.trim().isEmpty ? null : _reason.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final next = DateTime.tryParse(widget.schedule.nextDate ?? '');
    final validNext = next != null && !DateUtils.dateOnly(next).isBefore(today);
    return AppSheetFrame(
      title: '그만 일하기로 했어요',
      subtitle: '마지막으로 일할 날을 골라 주세요.',
      bottom: AppPrimaryButton(
        label: '이날까지 근무해요',
        onPressed: _send,
        loading: _busy,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('오늘'),
                selected: DateUtils.isSameDay(_lastDay, today),
                onSelected: (_) => setState(() => _lastDay = today),
              ),
              if (validNext)
                ChoiceChip(
                  label: const Text('다음 근무일'),
                  selected: DateUtils.isSameDay(_lastDay, next),
                  onSelected:
                      (_) =>
                          setState(() => _lastDay = DateUtils.dateOnly(next)),
                ),
              OutlinedButton(
                onPressed: _chooseDate,
                child: const Text('날짜 고르기'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '마지막 근무일: ${DateFormat('M월 d일(E)', 'ko_KR').format(_lastDay)}',
            style: AppTextStyles.body2,
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _reason,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: '이유 (선택)',
              helperText: '알바생에게 안 보여요',
            ),
          ),
          if (_error != null)
            Text(
              _error!,
              style: AppTextStyles.body2.copyWith(color: AppColors.error),
            ),
        ],
      ),
    );
  }
}
