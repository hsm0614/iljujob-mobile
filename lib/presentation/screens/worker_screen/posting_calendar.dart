import 'package:flutter/material.dart';

import '../../../config/app_theme.dart';
import '../../../data/models/job.dart';
import '../../../widget/app_ui.dart';

/// 공고 상세와 지원 직전 모두 같은 날짜 원본을 읽는다. 달력은 읽기 전용이다.
class PostingCalendarLink extends StatelessWidget {
  final PostingDays schedule;
  final bool compact;
  const PostingCalendarLink(this.schedule, {super.key, this.compact = false});

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      padding: EdgeInsets.zero,
      foregroundColor: AppColors.primaryDark,
      minimumSize: const Size(0, 44),
      alignment: Alignment.centerLeft,
    ),
    onPressed: () {
      final months = <DateTime, Set<int>>{};
      for (final day in schedule.days) {
        (months[DateTime(day.year, day.month)] ??= {}).add(day.day);
      }
      final keys = months.keys.toList();
      var index = 0;
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder:
            (ctx) => StatefulBuilder(
              builder: (context, setSheet) {
                final month = keys[index], picked = months[month]!;
                final offset = month.weekday % 7;
                final length = DateUtils.getDaysInMonth(month.year, month.month);
                return AppSheetFrame(
                  title: '전체 근무일',
                  maxHeightFactor: MediaQuery.sizeOf(ctx).height < 650 ? .97 : .85,
                  closeTooltip: '근무일 달력 닫기',
                  onClose: () => Navigator.pop(ctx),
                  bottom: AppSheetFrame.actions(confirmLabel: '확인', onConfirm: () => Navigator.pop(ctx)),
                  body: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${schedule.pattern.weeks > 0 ? "${schedule.weeklyLabel} · " : ""}총 ${schedule.days.length}일'
                        '${MediaQuery.sizeOf(context).width < 360 ? "\n" : " · "}${schedule.workerRule}',
                        style: AppTextStyles.body2,
                      ),
                      Row(
                        children: [
                          IconButton(
                            tooltip: '이전 달',
                            onPressed: index == 0 ? null : () => setSheet(() => index--),
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Expanded(
                            child: Text(
                              '${month.year}년 ${month.month}월${MediaQuery.sizeOf(context).width < 360 ? "\n" : " · "}${picked.length}일 근무',
                              style: AppTextStyles.h3,
                              textAlign: TextAlign.center,
                            ),
                          ),
                          IconButton(
                            tooltip: '다음 달',
                            onPressed: index + 1 >= keys.length ? null : () => setSheet(() => index++),
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                      Table(
                        children: [
                          TableRow(
                            children: [
                              for (final label in '일월화수목금토'.split(''))
                                Center(child: Text(label, style: AppTextStyles.body2)),
                            ],
                          ),
                          for (int r = 0; r < offset + length; r += 7)
                            TableRow(
                              children: [for (int c = 0; c < 7; c++) _day(month, r + c - offset + 1, length, picked)],
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Icon(Icons.square_rounded, color: AppColors.primaryDark.withValues(alpha: .1), size: 18),
                          const SizedBox(width: 6),
                          const Text('근무일', style: AppTextStyles.body2),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
      );
    },
    child: compact ? const Text('달력 보기') : const Text('전체 날짜 보기  ›'),
  );

  Widget _day(DateTime month, int n, int length, Set<int> picked) {
    if (n < 1 || n > length) return const SizedBox.shrink();
    final work = picked.contains(n);
    return Semantics(
      label: '${month.month}월 $n일 ${work ? "근무일" : "근무 없음"}',
      excludeSemantics: true,
      child: Container(
        alignment: Alignment.center,
        margin: const EdgeInsets.all(1),
        constraints: const BoxConstraints(minHeight: 38),
        decoration:
            work
                ? BoxDecoration(
                  color: AppColors.primaryDark.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                )
                : null,
        child: Text(
          '$n',
          style: AppTextStyles.body2.copyWith(
            color: work ? AppColors.primaryDark : AppColors.textBody,
            fontWeight: work ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
