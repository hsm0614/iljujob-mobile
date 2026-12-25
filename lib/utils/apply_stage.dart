import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'work_days.dart';

/// 지원 한 건의 지금 상태와 다음 할 일.
/// 내 활동 · 지원 완료 안내 · 채팅 출근확정 카드가 **같은 이름**을 쓴다.
class ApplyStage {
  final String label;
  final String? next; // 다음 할 일 (없으면 null)
  final Color color;
  const ApplyStage(this.label, this.next, this.color);

  /// 내 활동 탭 묶음: 'todo'(내가 할 일 있음) · 'waiting'(사장님 답장 대기) · 'done'(지난 지원)
  String get group =>
      next == null
          ? 'done'
          : (this == waiting || this == waitingLong ? 'waiting' : 'todo');

  static const waiting = ApplyStage(
    '답장 기다리는 중',
    '채팅에서 먼저 인사하기',
    AppColors.textSecondary,
  );

  /// 하루 넘게 답이 없다 — 답장의 90%는 24시간 안에 온다(2026-10 실측).
  /// 기다리게 두지 말고 다음 지원으로 보낸다
  static const waitingLong = ApplyStage(
    '답장 기다리는 중',
    '근처 비슷한 공고 보기',
    AppColors.textSecondary,
  );
}

/// 사장님 답장 속도 (my-jobs 의 client_reply_*). 표본 3건 미만이거나 느리면 null —
/// '느린 편' 같은 낙인은 공고가 적은 지역에서 지원 자체를 줄여서 안 쓴다
String? replySpeedLabel(int n, int within1h, int within24h) {
  if (n < 3) return null;
  if (within1h * 2 >= n) return '보통 1시간 안에 답장해요';
  if (within24h * 2 >= n) return '보통 하루 안에 답장해요';
  return null;
}

/// 근무(work_confirmations.status) 이름 — 채팅 근무 카드(workPlainLabel)와 내 활동이 이 한 곳을 쓴다.
/// 알바생 말 넷: 답해 주세요 → 확정 → 출근함 → 끝남(12-06 대표)
String workStatusLabel(String s) => switch (s) {
  'proposed' => '답해 주세요',
  'accepted' || 'scheduled' || 'day_before_confirmed' || 'day_of_confirmed' => '확정',
  'checked_in' => '출근함',
  'completed' => '끝남',
  'cancelled' => '취소됨',
  'no_show' => '안 옴',
  _ => s,
};

/// my-jobs 응답 한 줄 → 상태. 우선순위: 출근확정 > 채용 확정·완료 > 마감 > 사장님 답장 여부
ApplyStage applyStageOf({
  required String jobStatus,
  String? workStatus,
  bool isConfirmed = false,
  bool isCompleted = false,
  bool clientReplied = false,
  DateTime? appliedAt,
  DateTime? now,
  bool multiDay = false, // 여러 날 공고 — 서버는 마지막 하루의 상태만 준다
  List<WorkDay>? workDays, // 날짜별 상태. null이면 서버가 주지 않았다
  Object? lastWorkDay, // end_date ?? start_date (my-jobs). 장기(날짜 없음)는 null
}) {
  if (workDays != null && workDays.isNotEmpty && (multiDay || workDays.length > 1)) {
    final s = splitWorkDays(workDays, now: now);
    if (s.hired.isNotEmpty && s.open.isNotEmpty) return const ApplyStage('일부 확정', '남은 날 답하기', AppColors.badgeUrgent);
    if (s.open.isNotEmpty) return ApplyStage(workStatusLabel('proposed'), '채팅에서 답하기', AppColors.badgeUrgent);
    if (s.hired.isNotEmpty) return ApplyStage(workStatusLabel('accepted'), '채팅에서 일정 확인', AppColors.badgeSameDay);
    if (workDays.any((d) => hiredDayStatus.contains(d.status))) return const ApplyStage('지난 근무', null, AppColors.textSecondary);
  }
  switch (workStatus) {
    case 'proposed':
      return ApplyStage(workStatusLabel(workStatus!), '채팅에서 답하기', AppColors.badgeUrgent);
    case 'accepted' || 'scheduled' || 'day_before_confirmed' || 'day_of_confirmed':
      // 하루만 확정이고 다른 날은 답 전일 수 있다 — 묶음 전체를 '확정'이라 하지 않는다
      if (multiDay) return const ApplyStage('날짜별 확인', '채팅에서 일정 확인', AppColors.textPrimary);
      return ApplyStage(workStatusLabel(workStatus!), '채팅에서 일정 확인', AppColors.textPrimary);
    case 'checked_in' || 'completed':
      return ApplyStage(workStatusLabel(workStatus!), null, AppColors.badgeSameDay);
    case 'no_show':
      return ApplyStage(workStatusLabel(workStatus!), null, AppColors.error);
  }
  if (isCompleted) return ApplyStage(workStatusLabel('completed'), null, AppColors.badgeSameDay);
  if (isConfirmed || jobStatus == 'hired' || jobStatus == 'confirmed') {
    return ApplyStage(workStatusLabel('accepted'), '채팅에서 일정 확인', AppColors.badgeSameDay);
  }
  if (jobStatus != 'active') return const ApplyStage('마감', null, AppColors.textTertiary);
  // 근무일이 다 지났는데 확정이 안 됐으면 기다릴 게 없다 — 공고가 '진행 중'이어도 지난 지원으로(12-15 검토)
  final last = _localDay(lastWorkDay);
  if (last != null) {
    final t = now ?? DateTime.now();
    if (last.isBefore(DateTime(t.year, t.month, t.day))) return const ApplyStage('근무일 지남', null, AppColors.textTertiary);
  }
  if (clientReplied) {
    // 파랑 뱃지는 누르는 것처럼 보였다(CTA Blue, 12-15 디자인 점검) → '지금 봐야 할 것'은 근무 제안과 같은 주황
    return const ApplyStage('사장님이 답장했어요', '채팅 확인하기', AppColors.badgeUrgent);
  }
  final since = (now ?? DateTime.now()).difference(appliedAt ?? DateTime.now());
  return since.inHours >= 24 ? ApplyStage.waitingLong : ApplyStage.waiting;
}

/// 서버 DATE는 'YYYY-MM-DD' 또는 UTC 자정 ISO로 온다 — 둘 다 KST 날짜로
DateTime? _localDay(Object? v) {
  final d = DateTime.tryParse('${v ?? ''}');
  if (d == null) return null;
  final l = d.isUtc ? d.toLocal() : d;
  return DateTime(l.year, l.month, l.day);
}
