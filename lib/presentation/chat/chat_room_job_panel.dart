// lib/presentation/chat/chat_room_job_panel.dart
//
// 채팅방 상단 공고 요약 패널과 관련 배너 모음.
// - ChatRoomJobPanel      : 공고 요약 + 클라이언트/워커 액션 버튼
// - ChatRoomConsentBanner : 워커 수락/거절 배너
// - ChatRoomCancelledBanner : 알바생 취소 배너

import 'package:iljujob/widget/job_list_tile.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:iljujob/utils/pay_display.dart';
import 'package:iljujob/utils/chat_stage.dart';
import 'package:iljujob/config/app_theme.dart';
import 'chat_room_helpers.dart';
import '../../data/services/work_confirmation_service.dart';
import 'package:iljujob/widget/app_ui.dart' show keepWords, AppPrimaryButton;
import 'package:iljujob/widget/app_kit.dart' show AppGrayButton, AppHeadPill;

/// 확정된 여러 근무 중 오늘 이후 첫날. 날짜가 없는 옛 응답은 기존 문구를 쓴다.
WorkConfirmation? nextAcceptedWork(
  List<WorkConfirmation> works, {
  DateTime? now,
}) {
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  final upcoming = works.where((w) {
    final day = DateTime.tryParse(w.workDate);
    return day != null &&
        !DateUtils.dateOnly(day).isBefore(today) &&
        const {
          'accepted',
          'scheduled',
          'day_before_confirmed',
          'day_of_confirmed',
        }.contains(w.status);
  }).toList()..sort((a, b) => a.workDate.compareTo(b.workDate));
  return upcoming.firstOrNull;
}

String upcomingWorkLine(WorkConfirmation work) {
  final day = DateTime.tryParse(work.workDate);
  if (day == null) return '확정됐어요 · 근무일에 알림이 가요';
  final date = DateFormat('M월 d일(E)', 'ko_KR').format(day);
  final time = work.startTime.length >= 5
      ? work.startTime.substring(0, 5)
      : work.startTime;
  return '$date $time · 도착하면 여기서 [출근 확인]을 눌러 주세요';
}

String scheduleSummaryLine(WorkSchedule schedule) {
  const days = ['월', '화', '수', '목', '금', '토', '일'];
  final chosen = schedule.weekdays.map((d) => days[d - 1]).join('·');
  final next = DateTime.tryParse(schedule.nextDate ?? '');
  final nextText = next == null ? '' : ' · 다음 근무 ${days[next.weekday - 1]}요일';
  String hm(String s) => s.length >= 5 ? s.substring(0, 5) : s;
  return '📅 이번 주 $chosen ${hm(schedule.startTime)}~${hm(schedule.endTime)}$nextText';
}

// ─────────────────────────────────────────────
// 공고 요약 패널
// ─────────────────────────────────────────────

class ChatRoomJobPanel extends StatelessWidget {
  final Map<String, dynamic> jobSource;
  final String userType;

  // 공통 상태
  final bool isConfirmed;
  final bool isCompleted;
  final bool hasPendingWorkConfirmation;
  final String? workConfirmationStatus;
  /// 지금 열린 근무(제안~출근). 사장님 [확인]은 이 근무의 끝 시각이 지난 뒤에만, 오래 답 없는 제안 안내도 이걸로
  final WorkConfirmation? openWork;
  final List<WorkConfirmation> workConfirmations;
  final WorkSchedule? schedule;
  final String status;

  // 클라이언트 액션 콜백
  /// 사장님: 상태 줄을 누르면 근무 시트(계약서·노쇼 신고·대체 후보) — 맨 위 고정 카드 대신(12-06 대표 "난잡해")
  final VoidCallback? onOpenWork;
  /// 근무 끝난 알바생 평가 (true=또 부르고 싶어요). 이미 했으면 null
  final ValueChanged<bool>? onEvaluate;
  final VoidCallback? onMarkCompleted;
  /// 시범 가게(아리 배정이 붙은 근무): 사장님 [완료 처리] 대신 [확인] → 출퇴근 기록 화면(12-06 §0 '근무 끝나면 [확인] 하나')
  final VoidCallback? onConfirmRecord;

  /// 이 방의 근무가 이미 끝났다(끝난 근무 약속만 있고 열린 것 없음) — [완료 처리] 대신 [채용 제안하기]로 새 근무(12-06 시험: 끝난 방에서 제안을 보내려다 [완료 처리]를 눌렀다)
  final bool workDone;
  final VoidCallback? onProposeWorkConfirmation;
  /// 채용이 찼고 나머지 지원자가 있으면 [마감 안내](시범 가게 — 서버 closing 이 열린 곳만). null이면 안 보인다
  final VoidCallback? onCloseNotice;

  // 워커 액션 콜백
  final bool workLoading;
  final bool hasWorkSession;
  final bool canCancel;
  final bool checkedIn;
  /// 서버가 지금 출근을 막은 이유(can_checkin=false). null이면 출근 가능
  final String? checkinBlock;
  final CheckinRequest? checkinRequest;
  final bool checkinLoading;
  final bool hasReviewed;
  final bool workerWorkConfirmed;
  /// 시범 가게(아리 배정) 알바생: 출근(GPS·카드 어느 쪽이든) 뒤 [퇴근했어요]. 화면이 대상 근무·출근 여부를 골라 넘긴다
  final VoidCallback? onClockOut;
  /// 근무 칸이 있는 근무(아리 배정) — 출근·퇴근은 채팅이 아니라 '내 근무'에서(12-07 대표)
  final VoidCallback? onGoMyWork;
  final bool clockedOut; // 오늘 근무 퇴근을 남겼다(사장님 확인 전) — '출근했어요'로 남았다(12-07 퍼널 07e)
  final VoidCallback? onOpenCalendar;
  final VoidCallback? onCancelWorkSession;
  final VoidCallback? onCheckin;
  final VoidCallback? onCancelApplication;
  final VoidCallback? onGoReview;

  // 공고 상세 이동
  final VoidCallback? onOpenJobDetail;
  /// 알바생 말에 사장님이 아직 답하지 않은 때(알바생 마지막 말 시각) — 1시간 넘으면 단계 바 문구를 주황으로 재촉(12-15 대표 '계속 유도')
  final DateTime? waitingSince;
  /// 아리 카드가 대화 안에 제안 버튼을 보이고 있다 — 위 알약은 숨겨 주 행동을 하나로
  final bool coachShown;

  const ChatRoomJobPanel({
    super.key,
    required this.jobSource,
    required this.userType,
    required this.isConfirmed,
    required this.isCompleted,
    this.hasPendingWorkConfirmation = false,
    this.workConfirmationStatus,
    this.openWork,
    this.workConfirmations = const [],
    this.schedule,
    required this.status,
    // 클라이언트
    this.onOpenWork,
    this.onMarkCompleted,
    this.onConfirmRecord,
    this.workDone = false,
    this.onProposeWorkConfirmation,
    this.onCloseNotice,
    this.onEvaluate,
    // 워커
    this.workLoading = false,
    this.hasWorkSession = false,
    this.canCancel = false,
    this.checkedIn = false,
    this.checkinBlock,
    this.checkinRequest,
    this.checkinLoading = false,
    this.hasReviewed = false,
    this.workerWorkConfirmed = false,
    this.onClockOut,
    this.onGoMyWork,
    this.clockedOut = false,
    this.onOpenCalendar,
    this.onCancelWorkSession,
    this.onCheckin,
    this.onCancelApplication,
    this.onGoReview,
    this.onOpenJobDetail,
    this.waitingSince,
    this.coachShown = false,
  });

  // ── 공고 정보 추출 헬퍼
  dynamic _pick(List<String> keys) {
    for (final k in keys) {
      if (jobSource[k] != null) return jobSource[k];
    }
    return null;
  }

  // '일급 41,280원' — 급여 형태를 같이 (홈·상세와 같은 함수)
  String get _payText => formatJobPay(
    (_pick(['pay', 'salary', 'wage']) ?? '').toString(),
    (_pick(['pay_type', 'payType']) ?? '').toString(),
    includeType: true,
  );

  String get _timeText => formatTimeRange(
    _pick(['start_time', 'startTime']),
    _pick(['end_time', 'endTime']),
  );

  String get _title {
    final t = _pick(['title', 'job_title'])?.toString().trim() ?? '';
    return t.isNotEmpty ? t : '공고';
  }

  /// 마지막 근무일(벽시계 DATE 앞 10자리). 없으면 null
  String? get _lastWorkDay {
    final raw = (_pick(['end_date', 'endDate']) ??
            _pick(['start_date', 'startDate']))
        ?.toString();
    return raw != null && raw.length >= 10 ? raw.substring(0, 10) : null;
  }

  bool get _workDayPassed => isWorkDatePast(_lastWorkDay) && _workEnded;
  /// 마지막 근무가 끝났나(오늘이면 끝 시각까지 본다) — [후기 남기기]는 이때부터
  bool get _workEnded => workShiftEnded(
    openWork?.workDate ?? _lastWorkDay,
    startTime: openWork?.startTime ?? _pick(['start_time', 'startTime'])?.toString(),
    endTime: openWork?.endTime ?? _pick(['end_time', 'endTime'])?.toString(),
  );

  /// '6/9' 또는 '6/9 지난 근무'
  String? get _workDayLabel {
    final d = _lastWorkDay;
    if (d == null) return null;
    String fmt(String x) => '${int.parse(x.substring(5, 7))}/${int.parse(x.substring(8, 10))}';
    // 여러 날 공고는 '11/15~11/16' — 끝날만 쓰면 일주봇 안내('11월 15일')와 날짜가 달라 보였다(11-15)
    final s = (_pick(['start_date', 'startDate']) ?? '').toString();
    final md = s.length >= 10 && s.substring(0, 10) != d ? '${fmt(s)}~${fmt(d)}' : fmt(d);
    return _workDayPassed ? '$md 지난 근무' : md;
  }

  bool get _isWeekdaysJob {
    final s = (_pick(['weekdays', 'weekday', 'days']) ?? '').toString().trim();
    return s.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      decoration: const BoxDecoration(
        color: AppColors.bgCard,
        border: Border(bottom: BorderSide(color: AppColors.border, width: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 2026-10 (2차): 접기 줄 + 요약 줄 + 버튼 줄이 따로 놀았다 → 공고 카드 한 장.
          // 누르면 공고 상세. 근무일이 지나면 날짜 옆에 '지난 근무'
          InkWell(
            onTap: onOpenJobDetail,
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  // 업종 아이콘 칸 (목록과 같은 색). 업종이 없으면 회색 가방
                  JobCategoryIcon(
                    category: (_pick(['category']) ?? '').toString(),
                    size: 44,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body2.copyWith(
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: _payText,
                                style: AppTextStyles.jobTitle,
                              ),
                              TextSpan(
                                text: [
                                  '',
                                  if (_workDayLabel case final d?) d,
                                  // 줄바꿈이 '10:00 ~ / 18:00'처럼 시간 가운데서 끊겼다 → 시간은 한 덩어리
                                  if (_timeText.isNotEmpty) _timeText.replaceAll(' ', '\u00A0'),
                                ].join(' · '),
                                style: AppTextStyles.jobMeta,
                              ),
                            ],
                          ),
                          // 야간(22:00~07:00)·여러 날이면 한 줄을 넘는다 — 시간이 '07:0…'로 잘렸다
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (onOpenJobDetail != null)
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 22,
                      color: AppColors.textTertiary,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),

          if (schedule case final s?) ...[
            Text(
              scheduleSummaryLine(s),
              style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary),
            ),
            const SizedBox(height: 8),
          ],

          // 액션 버튼
          userType == 'client'
              ? _ClientActions(
                isConfirmed: isConfirmed,
                isCompleted: isCompleted,
                hasPendingWorkConfirmation: hasPendingWorkConfirmation,
                workConfirmationStatus: workConfirmationStatus,
                openWork: openWork,
                status: status,
                onOpenWork: onOpenWork,
                onMarkCompleted: onMarkCompleted,
                onConfirmRecord: onConfirmRecord,
                workDone: workDone,
                onProposeWorkConfirmation: onProposeWorkConfirmation,
                onCloseNotice: onCloseNotice,
                jobClosed: const {'closed', 'deleted', 'expired'}
                    .contains((_pick(['job_status']) ?? '').toString()),
                onEvaluate: onEvaluate,
                waitingSince: waitingSince,
                coachShown: coachShown,
              )
              : _WorkerActions(
                  status: status,
                  isCompleted: isCompleted,
                  isWeekdaysJob: _isWeekdaysJob,
                  workLoading: workLoading,
                  hasWorkSession: hasWorkSession,
                  canCancel: canCancel,
                  checkedIn: checkedIn,
                  checkinBlock: checkinBlock,
                  checkinRequest: checkinRequest,
                  checkinLoading: checkinLoading,
                  hasReviewed: hasReviewed,
                  isConfirmed: isConfirmed,
                  workerWorkConfirmed: workerWorkConfirmed,
                  workDayPassed: _workDayPassed,
                  workEnded: _workEnded,
                  proposalWaiting: workConfirmationStatus == 'proposed',
                  nextWork: nextAcceptedWork(workConfirmations),
                  onClockOut: onClockOut,
                  onGoMyWork: onGoMyWork,
                  clockedOut: clockedOut,
                  onOpenCalendar: onOpenCalendar,
                  onCancelWorkSession: onCancelWorkSession,
                  onCheckin: onCheckin,
                  onCancelApplication: onCancelApplication,
                  onGoReview: onGoReview,
                ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────
// 클라이언트 액션 버튼
// ─────────────────────────────────────────────

class _ClientActions extends StatelessWidget {
  final bool isConfirmed;
  final bool isCompleted;
  final bool hasPendingWorkConfirmation;
  final String? workConfirmationStatus;
  final WorkConfirmation? openWork;
  final String status;
  final VoidCallback? onOpenWork;
  final VoidCallback? onMarkCompleted;
  /// 시범 가게(아리 배정이 붙은 근무): 사장님 [완료 처리] 대신 [확인] → 출퇴근 기록 화면(12-06 §0 '근무 끝나면 [확인] 하나')
  final VoidCallback? onConfirmRecord;

  /// 이 방의 근무가 이미 끝났다(끝난 근무 약속만 있고 열린 것 없음) — [완료 처리] 대신 [채용 제안하기]로 새 근무(12-06 시험: 끝난 방에서 제안을 보내려다 [완료 처리]를 눌렀다)
  final bool workDone;
  final VoidCallback? onProposeWorkConfirmation;
  final VoidCallback? onCloseNotice;
  final bool jobClosed;
  final ValueChanged<bool>? onEvaluate;
  final DateTime? waitingSince;
  /// 아리 카드가 대화 안에 제안 버튼을 보이고 있다 — 위 알약은 숨겨 주 행동을 하나로
  final bool coachShown;

  const _ClientActions({
    required this.isConfirmed,
    required this.isCompleted,
    required this.hasPendingWorkConfirmation,
    this.workConfirmationStatus,
    this.openWork,
    required this.status,
    this.onOpenWork,
    this.onMarkCompleted,
    this.onConfirmRecord,
    this.workDone = false,
    this.onProposeWorkConfirmation,
    this.onCloseNotice,
    this.jobClosed = false,
    this.onEvaluate,
    this.waitingSince,
    this.coachShown = false,
  });

  @override
  Widget build(BuildContext context) {
    // 근무가 끝났고 아직 평가 전 — 한 번 누르면 알바생 프로필의 '또 부르고 싶대요'가 된다
    if (isCompleted && onEvaluate != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '이번 알바생, 또 부르고 싶으세요?', style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: AppGrayButton(
                  label: '아쉬웠어요', height: 40, onPressed: () => onEvaluate!(false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AppPrimaryButton(
                  label: '또 부를래요', height: 40, onPressed: () => onEvaluate!(true),
                ),
              ),
            ],
          ),
        ],
      );
    }
    final isActive = status == 'active';
    final openStatus = workConfirmationStatus ?? '';
    final isWaitingWorker = openStatus == 'proposed';
    final isWorkAccepted = {
      'accepted',
      'scheduled',
      'day_before_confirmed',
      'day_of_confirmed',
    }.contains(openStatus);
    final isCheckedIn = openStatus == 'checked_in';
    // 지난 근무가 있어 isConfirmed가 켜져 있어도, 새 제안이 수락을 기다리면 '확정'이 아니다
    final confirmed = isConfirmed && !isWaitingWorker;
    final hasOpenConfirmation =
        hasPendingWorkConfirmation ||
        isWaitingWorker ||
        isWorkAccepted ||
        isCheckedIn;
    // 큰 파란 버튼 + 버튼처럼 생긴 파란 안내 알약(누를 수 없음)이 나란히 있던 것 →
    // 지금 상태를 말하는 한 줄 + 할 일이 있을 때만 오른쪽 버튼 하나.
    String line;
    String? label;
    VoidCallback? onTap;
    IconData? icon;
    var urge = false; // 답장이 늦어 주황으로 재촉
    if (isCompleted) {
      line = '근무 완료';
      icon = Icons.check_circle_rounded;
    } else if (workDone && !isCheckedIn && isActive) {
      line = '지난 근무는 끝났어요 · 또 쓰려면 눌러 주세요';
      label = '채용 제안하기';
      onTap = onProposeWorkConfirmation;
    } else if ((confirmed || isCheckedIn) && onConfirmRecord != null) {
      // 채팅엔 제안·수락만 — 출퇴근 확인·근무 완료는 근무 칸에서(12-07 대표 "채팅에서는 제안과 수락 이것만")
      line = isCheckedIn ? '출근했어요 · 출퇴근은 근무 칸에서 확인해요' : '확정됐어요 · 출퇴근은 근무 칸에서 봐요';
      icon = isCheckedIn ? Icons.check_circle_rounded : Icons.event_available_rounded;
      label = '근무 칸';
      onTap = onConfirmRecord;
      if (onCloseNotice != null) {
        line = '확정됐어요 · 다른 지원자에게 마감을 알릴 수 있어요';
        label = '마감 안내';
        onTap = onCloseNotice;
      }
    } else if (confirmed || isCheckedIn) {
      line = isCheckedIn ? '출근 확인됐어요 · 끝나면 눌러 주세요' : '근무가 끝나면 눌러 주세요';
      label = '근무 끝났어요';
      onTap = onMarkCompleted;
      if (!isCheckedIn && onCloseNotice != null) {
        line = '확정됐어요 · 다른 지원자에게 마감을 알릴 수 있어요';
        label = '마감 안내';
        onTap = onCloseNotice;
      }
    } else if (isWorkAccepted) {
      line = '확정됐어요 · 근무일에 알림이 가요';
      icon = Icons.event_available_rounded;
    } else if (isWaitingWorker || hasOpenConfirmation) {
      // 24시간 넘게 답이 없으면 — 예전 입력창 위 '답 부탁하기' 줄을 이 줄로 합쳤다
      final at = openWork?.status == 'proposed' ? openWork?.proposedAt : null;
      final stale = at != null && DateTime.now().toUtc().difference(at) >= const Duration(hours: 24);
      line = stale ? '알바생이 아직 답하지 않았어요' : '알바생 수락을 기다리고 있어요';
      icon = Icons.hourglass_top_rounded;
    } else if (status == 'pending') {
      // 대화 수락 대기 — 예전엔 노란 띠·앱바·입력창까지 같은 말을 네 번 했다
      line = '알바생이 대화를 수락하면 바로 채팅할 수 있어요';
      icon = Icons.hourglass_top_rounded;
    } else if (!isActive) {
      line = '지금은 근무를 보낼 수 없어요';
    } else {
      // 옛 [채용 확정](수락 없이 즉시 확정)은 없앴다 — 채용은 제안 → 알바생 수락 하나(묶음 2a).
      // 12-14: 오른쪽 작은 알약 '채용 제안하기'를 14일 동안 사장님 1명만 눌렀다 → 공고가 열려 있으면 꽉 찬 버튼
      // 12-15 대표 '이분으로 할게요 버튼 별로·계속 유도': 큰 파란 판 → 단계 바 + 아리 카드(대화 안)가 주 행동, 여기는 작은 알약
      final waited = waitingSince == null ? null : DateTime.now().difference(waitingSince!);
      urge = waited != null && waited >= const Duration(hours: 1);
      line = urge
          ? '답장 기다린 지 ${waited.inHours >= 24 ? '${waited.inDays}일' : '${waited.inHours}시간'}째 · 늦으면 다른 곳에 먼저 가요'
          : '조건이 맞으면 채용 제안을 보내요';
      if (!coachShown) {
        label = '채용 제안';
        onTap = onProposeWorkConfirmation;
      }
    }

    final row = Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: AppColors.textSecondary),
          const SizedBox(width: 6),
        ],
        Expanded(child: Text(keepWords(line), style: urge ? AppTextStyles.body2.copyWith(color: AppColors.badgeUrgent, fontWeight: FontWeight.w600) : AppTextStyles.body2)),
        if (onOpenWork != null) const Icon(
            Icons.chevron_right_rounded, size: 20, color: AppColors.textTertiary,
          ),
        if (label != null) ...[
          const SizedBox(width: 12),
          AppHeadPill(label, onPressed: onTap),
        ],
      ],
    );
    // 채용 단계 바(12-15 대표 A+B 혼용): 지원 → 대화 → 제안 → 확정 → 출근
    final step = isCompleted || workDone || isCheckedIn ? 4
        : isWorkAccepted || confirmed ? 3
        : isWaitingWorker || hasOpenConfirmation ? 2
        : status == 'pending' ? 0 : 1;
    final withSteps = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [HireStepBar(step: step), const SizedBox(height: 8), if (onOpenWork == null) row else InkWell(onTap: onOpenWork, borderRadius: BorderRadius.circular(AppRadius.md), child: row)],
    );
    return withSteps;
  }
}

// ─────────────────────────────────────────────
// 워커 액션 버튼
// ─────────────────────────────────────────────

/// [출근 확인]을 막은 서버 이유(checkin-status reason) → 한 줄. 모르는 이유도 버튼은 숨긴다
String checkinBlockText(String? reason) => switch (reason) {
  'NO_WORK_TODAY' => '오늘 근무가 없어요',
  'TOO_EARLY' => '근무 2시간 전부터 출근할 수 있어요',
  'ENDED' => '근무 시간이 지났어요',
  _ => '지금은 출근할 수 없어요',
};

class _WorkerActions extends StatelessWidget {
  final String status;
  final bool isCompleted;
  final bool isWeekdaysJob;
  final bool workLoading;
  final bool hasWorkSession;
  final bool canCancel;
  final bool checkedIn;
  /// 서버가 지금 출근을 막음(checkin-status can_checkin=false) — [출근 확인] 숨기고 이유 한 줄(12-06 §4·§7-7)
  final String? checkinBlock;
  final CheckinRequest? checkinRequest;
  final bool checkinLoading;
  final bool hasReviewed;
  final bool isConfirmed;
  final bool workerWorkConfirmed;
  final WorkConfirmation? nextWork;

  /// 근무일이 지났으면 '캘린더 추가'·'지원 취소' 대신 후기만 — 6/9 공고에 큰 파란 '캘린더에 추가하기'가 떠 있었다
  final bool workDayPassed;
  /// 근무가 끝났다(오늘 근무면 끝 시각 뒤) — 출근 확인만으로는 후기를 띄우지 않는다
  final bool workEnded;
  /// 사장님 근무 제안이 와서 알바생 답을 기다린다
  final bool proposalWaiting;
  /// 시범 가게(아리 배정): 출근 뒤 [퇴근했어요]. null이면 예전 그대로
  final VoidCallback? onClockOut;
  /// 근무 칸이 있는 근무(아리 배정) — 출근·퇴근은 채팅이 아니라 '내 근무'에서(12-07 대표)
  final VoidCallback? onGoMyWork;
  final bool clockedOut; // 오늘 근무 퇴근을 남겼다(사장님 확인 전) — '출근했어요'로 남았다(12-07 퍼널 07e)
  final VoidCallback? onOpenCalendar;
  final VoidCallback? onCancelWorkSession;
  final VoidCallback? onCheckin;
  final VoidCallback? onCancelApplication;
  final VoidCallback? onGoReview;

  const _WorkerActions({
    required this.status,
    required this.isCompleted,
    required this.isWeekdaysJob,
    required this.workLoading,
    required this.hasWorkSession,
    required this.canCancel,
    required this.checkedIn,
    this.checkinBlock,
    this.checkinRequest,
    required this.checkinLoading,
    required this.hasReviewed,
    required this.isConfirmed,
    required this.workerWorkConfirmed,
    this.nextWork,
    this.workDayPassed = false,
    this.workEnded = false,
    this.proposalWaiting = false,
    this.onClockOut,
    this.onGoMyWork,
    this.clockedOut = false,
    this.onOpenCalendar,
    this.onCancelWorkSession,
    this.onCheckin,
    this.onCancelApplication,
    this.onGoReview,
  });

  bool get _isCancelled => status == 'cancelled' || status == 'canceled';
  bool get _blocked => status == 'blocked';
  bool get _expired => status == 'expired';
  bool get _hireConfirmed => isConfirmed || workerWorkConfirmed;

  Widget _loadingDot(Color color) => SizedBox(
    width: 14,
    height: 14,
    child: CircularProgressIndicator(strokeWidth: 2, color: color),
  );

  @override
  Widget build(BuildContext context) {
    final wouldCheckin =
        !checkedIn &&
        status == 'active' &&
        !isWeekdaysJob &&
        !_isCancelled &&
        !_blocked &&
        !_expired &&
        !isCompleted &&
        _hireConfirmed;
    final canCheckin = wouldCheckin && checkinBlock == null;
    // 진행 중엔 '지원 취소', 끝난 뒤엔 '후기' — 둘이 같이 보이면 서로 모순이었다.
    // 후기 자격(사장님 답장·근무일 지남)은 서버가 한 번 더 막는다 (reviewController)
    final ended = isCompleted || status != 'active' || workDayPassed || workEnded;

    // 연파랑·초록·빨간 테두리·알약·회색 글자가 가로 스크롤 한 줄에 섞여 있던 것 →
    // 사장님 쪽과 같은 뼈대: 지금 상태 한 줄 + 할 일 버튼 하나, 드문 행동은 아래 작은 글자.
    String line;
    IconData? icon;
    ({String label, VoidCallback? onTap, bool loading, bool primary})? action;
    if (_isCancelled) {
      line = '지원을 취소했어요';
    } else if (onClockOut != null && !isCompleted) {
      // 시범 가게: 퇴근은 '내 근무'에서(12-07 대표 — 채팅엔 제안·수락만)
      line = onGoMyWork == null ? '출근했어요 · 끝나면 눌러 주세요' : '출근했어요 · 퇴근은 내 근무에서 남겨요';
      icon = Icons.check_circle_rounded;
      action = onGoMyWork == null
          ? (label: '퇴근했어요', onTap: onClockOut, loading: false, primary: true)
          : (label: '내 근무', onTap: onGoMyWork, loading: false, primary: false);
    } else if (clockedOut && !isCompleted) {
      line = '퇴근했어요 · 사장님이 확인하면 끝나요';
      icon = Icons.check_circle_rounded;
    } else if (!checkedIn && checkinRequest?.state == 'pending') {
      line = checkinRequest!.workerLine;
    } else if (canCheckin && onGoMyWork != null) {
      line = checkinRequest?.state == 'rejected'
          ? checkinRequest!.workerLine
          : '근무지에 도착하면 내 근무에서 출근을 남겨요';
      action = (label: '내 근무', onTap: onGoMyWork, loading: false, primary: false);
    } else if (canCheckin && checkinRequest?.state == 'rejected') {
      line = checkinRequest!.workerLine;
      action = (
        label: '다시 요청', onTap: onCheckin, loading: checkinLoading, primary: true,
      );
    } else if (canCheckin) {
      line = '근무지에 도착하면 출근 확인을 눌러 주세요';
      action = (
        label: '출근 확인', onTap: onCheckin, loading: checkinLoading, primary: true,
      );
    } else if (ended) {
      line = '근무가 끝났어요';
      icon = checkedIn ? Icons.check_circle_rounded : null;
      action = hasReviewed
          ? null
          : (label: '후기 남기기', onTap: onGoReview, loading: false, primary: true);
      if (hasReviewed) line = '$line · 후기를 남겼어요';
    } else if (wouldCheckin && nextWork != null &&
        DateUtils.dateOnly(
          DateTime.parse(nextWork!.workDate),
        ).isAfter(DateUtils.dateOnly(DateTime.now()))) {
      line = upcomingWorkLine(nextWork!);
      icon = Icons.event_available_rounded;
    } else if (wouldCheckin) {
      // 서버가 지금 출근을 막았다 — 버튼 없이 이유만
      line = checkinBlockText(checkinBlock);
      icon = Icons.schedule_rounded;
    } else if (checkedIn) {
      // 출근 확인 뒤 근무 중 — 후기는 근무가 끝난 뒤에
      line = '출근했어요';
      icon = Icons.check_circle_rounded;
    } else if (proposalWaiting) {
      // 답하는 버튼은 바로 아래 근무 카드에 있다 — 여기선 알리기만
      line = '근무 제안이 왔어요 · 아래 카드에서 답해 주세요';
      icon = Icons.mark_email_unread_outlined;
    } else if (_hireConfirmed) {
      line = nextWork == null
          ? '확정됐어요 · 근무일에 알림이 가요'
          : isWorkDateToday(nextWork!.workDate)
              ? '도착하면 [출근했어요]만 누르면 돼요'
              : upcomingWorkLine(nextWork!);
      icon = Icons.event_available_rounded;
    } else {
      line = '사장님이 근무 제안을 보내면 여기서 [할게요]로 확정해요';
    }
    // 옛 [캘린더에 추가](/chat/confirm-work, work_sessions)는 없앴다(묶음 2a) — 캘린더는 근무 카드의 [캘린더에 추가]

    final links = <(String, VoidCallback?)>[
      if (!isWeekdaysJob && hasWorkSession) ('캘린더 보기', onOpenCalendar),
      if (!isWeekdaysJob && hasWorkSession && canCancel && !workDayPassed)
        ('일정 취소', workLoading ? null : onCancelWorkSession),
      // 확정 뒤 취소는 근무 카드 [못 가요] — 여기서 '지원 취소'까지 보이면 두 갈래가 된다
      if (!ended && !_isCancelled && !_hireConfirmed) ('지원 취소', workLoading ? null : onCancelApplication),
    ];

    Widget? button;
    if (action != null) {
      button =
          action.loading
              ? _loadingDot(AppColors.textSecondary)
              : AppHeadPill(action.label, onPressed: action.onTap, filled: action.primary);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: AppColors.textSecondary),
              const SizedBox(width: 6),
            ],
            Expanded(child: Text(line, style: AppTextStyles.body2)),
            if (button != null) ...[const SizedBox(width: 12), button],
          ],
        ),
        if (_hireConfirmed &&
            nextWork?.location?.trim().isNotEmpty == true &&
            !ended &&
            !canCheckin)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              nextWork!.location!.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body2.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
        if (links.isNotEmpty)
          Wrap(
            spacing: 16,
            children: [
              for (final (label, onTap) in links)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      label,
                      style: AppTextStyles.body2.copyWith(
                        color: label == '캘린더 보기' ? AppColors.primary : AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────────
// 공고 정보 바 위젯
// ─────────────────────────────────────────────

// ─────────────────────────────────────────────
// 공용 Pill 위젯
// ─────────────────────────────────────────────

// ─────────────────────────────────────────────
// 공용 액션 버튼
// ─────────────────────────────────────────────

// ─────────────────────────────────────────────
// 워커 수락/거절 배너
// ─────────────────────────────────────────────

class ChatRoomConsentBanner extends StatelessWidget {
  final bool show;
  final bool busy;
  final VoidCallback? onAccept;
  final VoidCallback? onReject;

  const ChatRoomConsentBanner({
    super.key,
    required this.show,
    required this.busy,
    this.onAccept,
    this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    if (!show) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: AppColors.primaryLight,
        border: Border(
          bottom: BorderSide(color: AppColors.primaryMid, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          // 안내 글은 누르는 게 아니라 중립색(CTA Blue — 12-15 디자인 점검). 누르는 건 오른쪽 [수락]만 파랑
          const Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              '사장님의 대화 요청입니다.\n수락 시 채팅이 시작되고 연락이 가능해요.',
              style: TextStyle(
                fontSize: AppFontSize.meta, color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: busy ? null : onReject,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.error,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              '거절', style: TextStyle(fontSize: AppFontSize.meta),
            ),
          ),
          const SizedBox(width: 4),
          ElevatedButton(
            onPressed: busy ? null : onAccept,
            style: ElevatedButton.styleFrom(
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child:
                busy
                    ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                    : const Text('수락'),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────
// 알바생 취소 배너 (클라이언트에게 표시)
// ─────────────────────────────────────────────

class ChatRoomCancelledBanner extends StatelessWidget {
  final bool show;
  final VoidCallback? onPostJob;

  const ChatRoomCancelledBanner({
    super.key,
    required this.show,
    this.onPostJob,
  });

  @override
  Widget build(BuildContext context) {
    if (!show) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: Color(0xFFFEE2E2),
        border: Border(
          bottom: BorderSide(color: Color(0xFFFCA5A5), width: 0.5),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: AppColors.error,
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              '알바생이 이 공고에 대한 지원을 취소했어요.\n'
              '지금 다른 공고도 한 번 올려보실래요?',
              style: TextStyle(
                fontSize: AppFontSize.meta, color: AppColors.error,
              ),
            ),
          ),
          const SizedBox(width: 8),
          AppHeadPill('공고 더 쓰기', onPressed: onPostJob),
        ],
      ),
    );
  }
}

/// 패널 안 작은 행동 버튼 — 연파랑 바탕·파랑 글자, 높이 34. 채팅이 주인공이라 큰 파란 알약은 쓰지 않는다


/// 채용 단계 바(12-15 대표 '계속 유도' — 시안 B). 지난 단계는 옅은 파랑, 지금 단계는 파랑 굵게
class HireStepBar extends StatelessWidget {
  final int step;
  const HireStepBar({super.key, required this.step});
  static const names = ['지원', '대화', '제안', '확정', '출근'];

  @override
  Widget build(BuildContext context) => Row(
        children: [
          for (var i = 0; i < names.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: Column(
                children: [
                  Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: i < step ? AppColors.primary.withValues(alpha: 0.35) : i == step ? AppColors.primary : AppColors.bgMuted,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(names[i], style: AppTextStyles.caption.copyWith(
                    color: i == step ? AppColors.primary : AppColors.textTertiary,
                    fontWeight: i == step ? FontWeight.w700 : FontWeight.w400,
                  )),
                ],
              ),
            ),
          ],
        ],
      );
}
