import 'package:flutter/material.dart';

import '../config/app_theme.dart';

/// 채팅 한 방의 '지금 단계' (2026-10). 목록·대화방이 같은 문구를 쓰게 한 곳에 둔다.
/// 흐름: 긴급호출 응답 → 근무 제안 → 확정 → 출근함 → 끝남(12-06 대표: 알바생·사장님 같은 말).
/// [needsAction]이면 주황(내가 할 일), 확정·완료는 초록, 나머지는 회색.
class ChatStage {
  final String label;
  final Color color;
  final bool needsAction;
  const ChatStage(this.label, this.color, {this.needsAction = false});
}

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 근무일(벽시계 'YYYY-MM-DD…')이 오늘(기기 날짜)보다 앞이면 true. 비어 있으면 false
bool isWorkDatePast(String? workDate, {DateTime? now}) {
  final d = (workDate ?? '').length >= 10 ? workDate!.substring(0, 10) : '';
  if (d.isEmpty) return false;
  return d.compareTo(_ymd(now ?? DateTime.now())) < 0;
}

DateTime? _shiftTime(String? date, int? minutes) {
  if (date == null || date.length < 10 || minutes == null) return null;
  return DateTime.tryParse('${date.substring(0, 10)}T00:00:00+09:00')?.add(Duration(minutes: minutes));
}

DateTime? _shiftEnd(String? date, String? startTime, String? endTime) {
  final start = _mins(startTime), end = _mins(endTime);
  if (end == null) return null;
  return _shiftTime(date, end + (start != null && end <= start ? 1440 : 0));
}

/// KST 근무 종료 시각부터 확인할 수 있다. 시각이 없는 옛 공고는 다음 날부터.
bool workShiftEnded(String? workDate, {String? startTime, String? endTime, DateTime? now}) {
  final end = _shiftEnd(workDate, startTime, endTime) ?? _shiftTime(workDate, 1440);
  return end != null && !(now ?? DateTime.now()).isBefore(end);
}

int? _mins(String? t) {
  final p = (t ?? '').split(':');
  final h = p.isNotEmpty ? int.tryParse(p[0]) : null, m = p.length > 1 ? int.tryParse(p[1]) : null;
  return h == null || m == null ? null : h * 60 + m;
}

/// 지금이 그 근무의 시간 창(시작 2시간 전 ~ 끝)인가. 밤샘(끝 ≤ 시작)은 다음 날 끝까지 — 자정을 넘겨도 같은 근무(§7-9)
bool inShiftWindow(String? workDate, {String? startTime, String? endTime, DateTime? now}) {
  final start = _shiftTime(workDate, _mins(startTime));
  final end = _shiftEnd(workDate, startTime, endTime);
  if (start == null || end == null) return false;
  final n = now ?? DateTime.now();
  return !n.isBefore(start.subtract(const Duration(hours: 2))) && n.isBefore(end);
}

/// 근무일이 오늘(기기 날짜)이면 true
bool isWorkDateToday(String? workDate, {DateTime? now}) =>
    (workDate ?? '').length >= 10 &&
    workDate!.substring(0, 10) == _ymd(now ?? DateTime.now());

/// [workStatus]: work_confirmations 최신 상태 · [urgentStatus]: direct_message_logs 상태
/// · [applicationStatus]: 서버 목록의 applied/confirmed/completed/cancelled
ChatStage? chatStageOf({
  required bool isWorker,
  String? workStatus,
  String? workDate,
  String? urgentStatus,
  bool isUrgent = false,
  String? applicationStatus,
  DateTime? now,
}) {
  const action = AppColors.badgeUrgent;
  const ok = AppColors.badgeSameDay;
  const plain = AppColors.textSecondary;
  final past = isWorkDatePast(workDate, now: now);

  switch (workStatus) {
    case 'proposed':
      if (past) return const ChatStage('지난 제안', plain);
      return isWorker
          ? const ChatStage('답해 주세요', action, needsAction: true)
          : const ChatStage('답 기다리는 중', plain);
    case 'accepted':
    case 'scheduled':
    case 'day_before_confirmed':
    case 'day_of_confirmed':
      return past ? const ChatStage('근무일 지남', plain) : const ChatStage('확정', ok);
    case 'checked_in':
      return const ChatStage('출근함', ok);
    case 'completed':
      return const ChatStage('끝남', ok);
    case 'no_show':
      return const ChatStage('노쇼', AppColors.error);
  }

  if (applicationStatus == 'cancelled') {
    return const ChatStage('지원 취소', plain);
  }
  if (applicationStatus == 'completed') return const ChatStage('끝남', ok);

  if (isUrgent) {
    switch (urgentStatus) {
      case 'sent':
        return isWorker
            ? const ChatStage('긴급호출 응답 필요', action, needsAction: true)
            : const ChatStage('긴급호출 보냄', plain);
      case 'accepted':
      case 'time_adjusted':
        // 긴급호출 수락 ≠ 확정 — 다음은 사장님의 근무 제안
        return isWorker
            ? const ChatStage('근무 제안 기다리는 중', plain)
            : const ChatStage('쓸지 정해 주세요', action, needsAction: true);
      case 'rejected':
        return const ChatStage('긴급호출 거절', plain);
    }
  }

  if (applicationStatus == 'confirmed') return const ChatStage('확정', ok);
  return null;
}

/// 존댓말로 끝나나(…요·…니다·…까, 뒤 문장부호·이모티콘 무시) — AI 빠른 답장 칩 거르기
bool isPoliteKo(String s) => RegExp(r'(요|니다|니까|까)[^가-힣]*$').hasMatch(s.trim());

/// 채팅에서 다음에 안내할 한 걸음(12-15 퍼널: 제안 6 → 수락 5 → 출근 1). 사장님은 카드, 알바생은 상태 줄.
/// 'propose' | 'waiting' | 'contract' | 'workday' | null
String? chatCoachStep({
  required bool isClient,
  required bool hasProposal,
  required bool accepted,
  required bool contractSent,
  required bool workToday,
  required bool checkedIn,
}) {
  if (!hasProposal) return 'propose';
  if (checkedIn) return null;
  if (!accepted) return isClient ? 'waiting' : null;
  if (isClient && !contractSent) return 'contract';
  return workToday ? 'workday' : null;
}
