import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../data/services/ari_service.dart';
import '../../widget/app_kit.dart';
import '../../widget/app_ui.dart';
import '../screens/plan_hub_screen.dart';

/// 근무 칸 가격(12-08, plans/2026-12-08-work-tab-pricing.md) — 막힘 시트와 홈 '무료 기간' 한 줄.
/// 막는 곳은 서버가 정한다(근무 넣기·복사·공개·급여 참고·엑셀). 출퇴근·알바생 쪽은 안 막는다.

/// 402 WORK_TAB_PAID — 서버 문구 그대로 + 구독 보기. 여러 현장이면 '급하게 구하는 사장님'을 골라 둔다
Future<void> showWorkTabPaidSheet(BuildContext context, WorkTabPaid e) async {
  final ok = await showAppSheet(
    context,
    title: '근무 관리 구독이 필요해요',
    message: e.message,
    confirmLabel: '구독 보기',
    cancelLabel: '나중에',
  );
  if (!ok || !context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => PlanHubScreen(source: 'work_tab_paywall', initialPick: e.multiSite ? 'fast' : 'many'),
    ),
  );
}

/// 오류가 막힘이면 시트를 띄우고 true. 화면마다 catch에서 먼저 부른다
Future<bool> handleWorkTabPaid(BuildContext context, Object e) async {
  if (e is! WorkTabPaid) return false;
  if (context.mounted) await showWorkTabPaidSheet(context, e);
  return true;
}

/// 홈 한 줄 '무료 기간 D-12 · 12월 20일까지 · 지금 근무 중 4명' — free_days_left가 없으면(직원 없음·구독 중) 안 보인다
class WorkTabFreeLine extends StatelessWidget {
  final Map? plan;
  const WorkTabFreeLine(this.plan, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = plan;
    final left = (p?['free_days_left'] as num?)?.toInt();
    if (p == null || left == null || p['plan'] != null) return const SizedBox.shrink();
    final ends = DateTime.tryParse('${p['trial_ends_on'] ?? ''}');
    final count = (p['staff_count'] as num?)?.toInt();
    final limit = (p['limit'] as num?)?.toInt();
    final over = left <= 0 || (limit != null && count != null && count > limit);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        [
          left > 0 ? '무료 기간 D-$left' : '무료 기간 끝',
          if (ends != null && left > 0) '${ends.month}월 ${ends.day}일까지',
          if (left <= 0 && limit != null) '근무 중 $limit명까지 무료',
          if (count != null) '지금 근무 중 $count명',
        ].join(' · '),
        style: KitText.meta.copyWith(color: over ? const Color(0xFFB45309) : AppColors.textSecondary),
      ),
    );
  }
}
