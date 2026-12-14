import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../config/app_theme.dart';
import '../../data/services/work_confirmation_service.dart';
import '../../widget/app_ui.dart';
import '../../widget/app_kit.dart';
import '../../widget/picker_sheets.dart';

class ChatRoomMoreMenu extends StatelessWidget {
  final bool isClient;
  final WorkSchedule? schedule;
  final VoidCallback? onProfile;
  final VoidCallback? onEndSchedule;
  final VoidCallback? onQuit;
  final VoidCallback? onLeave;

  const ChatRoomMoreMenu({
    super.key,
    required this.isClient,
    this.schedule,
    this.onProfile,
    this.onEndSchedule,
    this.onQuit,
    this.onLeave,
  });

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: '더보기',
    icon: const Icon(Icons.more_vert),
    onSelected: (value) {
      if (value == 'end') {
        onEndSchedule?.call();
      } else if (value == 'quit') {
        onQuit?.call();
      } else if (value == 'leave') {
        onLeave?.call();
      } else {
        onProfile?.call();
      }
    },
    itemBuilder: (_) => [
      if (onProfile != null)
        const PopupMenuItem(value: 'report', child: Text('신고·차단')),
      if (isClient && schedule != null && onEndSchedule != null)
        const PopupMenuItem(value: 'end', child: Text('그만 일하기로 했어요')),
      if (!isClient &&
          schedule != null &&
          schedule!.quit == null &&
          onQuit != null)
        const PopupMenuItem(value: 'quit', child: Text('그만둘게요')),
      if (onLeave != null)
        const PopupMenuItem(value: 'leave', child: Text('채팅방 나가기')),
    ],
  );
}

class ScheduleQuitSheet extends StatefulWidget {
  final WorkSchedule schedule;
  final Future<void> Function(String, String?) onSend;
  const ScheduleQuitSheet({
    super.key,
    required this.schedule,
    required this.onSend,
  });
  @override
  State<ScheduleQuitSheet> createState() => _ScheduleQuitSheetState();
}

class _ScheduleQuitSheetState extends State<ScheduleQuitSheet> {
  final reason = TextEditingController();
  late DateTime last;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    last = nextDays.firstOrNull ?? DateUtils.dateOnly(DateTime.now());
  }
  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  List<DateTime> get nextDays {
    final today = DateUtils.dateOnly(DateTime.now());
    final result = <DateTime>[];
    for (var i = 0; i < 30 && result.length < 2; i++) {
      final d = today.add(Duration(days: i));
      if (widget.schedule.weekdays.contains(d.weekday)) result.add(d);
    }
    return result;
  }

  Future<void> send() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.onSend(
        DateFormat('yyyy-MM-dd').format(last),
        reason.text.trim().isEmpty ? null : reason.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppSheetFrame(
    title: '그만둘게요',
    subtitle: '희망 마지막 근무일을 사장님에게 전해요. 사장님이 확인해야 정해져요.',
    bottom: AppPrimaryButton(
      label: '요청 보내기',
      onPressed: busy ? null : send,
      loading: busy,
    ),
    body: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (var i = 0; i < nextDays.length; i++)
              ChoiceChip(
                label: Text(i == 0 ? '다음 근무일' : '그다음'),
                selected: DateUtils.isSameDay(last, nextDays[i]),
                onSelected: (_) => setState(() => last = nextDays[i]),
              ),
            AppHeadPill(
              '날짜 고르기',
              filled: false,
              onPressed: () async {
                final chosen = await pickDateSheet(
                  context,
                  firstDate: DateUtils.dateOnly(DateTime.now()),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                  initial: last,
                  title: '마지막 근무일',
                );
                if (chosen != null && mounted) setState(() => last = chosen);
              },
            ),
          ],
        ),
        Text(
          '마지막 근무일: ${DateFormat('M월 d일(E)', 'ko_KR').format(last)}',
          style: AppTextStyles.body2,
        ),
        TextField(
          controller: reason,
          maxLength: 200,
          decoration: const InputDecoration(
            labelText: '이유 (선택)',
            helperText: '사장님에게 보여요',
          ),
        ),
        if (error != null)
          Text(
            error!,
            style: AppTextStyles.body2.copyWith(color: AppColors.error),
          ),
      ],
    ),
  );
}

class ScheduleQuitCard extends StatelessWidget {
  final WorkSchedule schedule;
  final bool isClient;
  final String workerName;
  final Future<void> Function() onCancel;
  final Future<void> Function(String) onAnswer;
  const ScheduleQuitCard({
    super.key,
    required this.schedule,
    required this.isClient,
    required this.workerName,
    required this.onCancel,
    required this.onAnswer,
  });
  @override
  Widget build(BuildContext context) {
    final quit = schedule.quit;
    if (quit == null || quit['status'] != 'notice')
      return const SizedBox.shrink();
    final date = DateTime.tryParse('${quit['last_date']}');
    final day = date == null
        ? '${quit['last_date']}'
        : DateFormat('M월 d일(E)', 'ko_KR').format(date);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: const BoxDecoration(
        color: AppColors.bgCard,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isClient
                ? '$workerName 님이 $day까지 일하고 싶다고 했어요'
                : '그만두기 요청 중 · $day까지',
            style: AppTextStyles.body2,
          ),
          if (isClient && (quit['reason']?.toString().isNotEmpty ?? false))
            Text('이유: ${quit['reason']}', style: AppTextStyles.caption),
          if (isClient)
            Row(
              children: [
                AppTextLink(
                  '알겠어요',
                  onPressed: () async {
                    final ok = await showAppSheet(
                      context,
                      title: '알겠어요',
                      message: '$day 뒤 근무는 지워져요',
                      cancelLabel: '돌아가기',
                      confirmLabel: '알겠어요',
                    );
                    if (ok) await onAnswer('agree');
                  },
                ),
                AppTextLink(
                  '이야기해 볼게요',
                  onPressed: () => onAnswer('talk'),
                ),
              ],
            )
          else
            AppTextLink('요청 취소', gray: true, onPressed: onCancel),
        ],
      ),
    );
  }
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
                  onSelected: (_) =>
                      setState(() => _lastDay = DateUtils.dateOnly(next)),
                ),
              AppHeadPill('날짜 고르기', filled: false, onPressed: _chooseDate),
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
