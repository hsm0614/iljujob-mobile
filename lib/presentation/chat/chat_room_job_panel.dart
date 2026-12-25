// lib/presentation/chat/chat_room_job_panel.dart
//
// 채팅방 상단 공고 요약 패널과 관련 배너 모음.
// - ChatRoomJobPanel      : 공고 요약 + 클라이언트/워커 액션 버튼
// - ChatRoomConsentBanner : 워커 수락/거절 배너
// - ChatRoomCancelledBanner : 알바생 취소 배너

import 'package:iljujob/widget/job_list_tile.dart';
import 'package:flutter/material.dart';
import 'package:iljujob/utils/pay_display.dart';
import 'package:iljujob/utils/chat_stage.dart';
import 'package:iljujob/config/app_theme.dart';
import 'chat_room_helpers.dart';
import 'message_list.dart' show pinnedWorkGroup;
import 'work_confirmation_card.dart' show workDaysLine;
import '../../data/services/work_confirmation_service.dart';
import 'package:iljujob/widget/app_ui.dart' show AppPrimaryButton;
import 'package:iljujob/widget/app_kit.dart' show AppGrayButton, AppHeadPill, AppTextLink;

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

/// 날짜·시간은 바로 아래 근무 카드에 있어 여기서 되풀이하지 않는다
const upcomingWorkLine = '도착하면 여기서 [출근 확인]을 눌러 주세요';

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

  /// 출근을 막을 이유. 서버가 아직 답하지 않았어도(null) 확정한 근무가 지금 시간대가 아니면 [출근 확인]을 먼저 보이지 않는다
  /// (12-25: 다음 달 근무에 [출근 확인]이 떠 있었다). 장기 일정·날짜 없는 옛 공고는 서버 답을 따른다
  String? get _checkinBlock {
    if (checkinBlock != null || schedule != null) return checkinBlock;
    final accepted = workConfirmations.where((c) => c.progressStep == 2).toList();
    if (accepted.isEmpty) {
      final start = DateTime.tryParse('${_pick(['start_date', 'startDate']) ?? ''}'.split('T').first);
      return start != null && DateUtils.dateOnly(start).isAfter(DateUtils.dateOnly(DateTime.now())) ? 'NO_WORK_TODAY' : null;
    }
    if (accepted.any((c) => inShiftWindow(c.workDate, startTime: c.startTime, endTime: c.endTime))) return null;
    final today = accepted.where((c) => isWorkDateToday(c.workDate)).firstOrNull;
    if (today == null) return 'NO_WORK_TODAY';
    return workShiftEnded(today.workDate, startTime: today.startTime, endTime: today.endTime) ? 'ENDED' : 'TOO_EARLY';
  }

  /// 날짜마다 답이 다를 수 있는 여러 날 제안의 상태 줄
  String? get _daysLine {
    final g = pinnedWorkGroup(groupWorkConfirmations(workConfirmations));
    return g == null || g.length < 2 ? null : workDaysLine(g, worker: userType == 'worker', checkedIn: checkedIn);
  }

  bool get _isWeekdaysJob {
    final s = (_pick(['weekdays', 'weekday', 'days']) ?? '').toString().trim();
    return s.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    if (userType == 'client') return _buildOwner();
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
                                  // 근무 카드가 아래 붙으면 날짜·시간은 거기서만
                                  if (nextAcceptedWork(workConfirmations) == null) ...[
                                  if (_workDayLabel case final d?) d,
                                  // 줄바꿈이 '10:00 ~ / 18:00'처럼 시간 가운데서 끊겼다 → 시간은 한 덩어리
                                  if (_timeText.isNotEmpty) _timeText.replaceAll(' ', '\u00A0'),
                                  ],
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

          // 액션 버튼(사장님은 위에서 _buildOwner로 갈라졌다)
          _WorkerActions(
                  status: status,
                  isCompleted: isCompleted,
                  isWeekdaysJob: _isWeekdaysJob,
                  workLoading: workLoading,
                  hasWorkSession: hasWorkSession,
                  canCancel: canCancel,
                  checkedIn: checkedIn,
                  checkinBlock: _checkinBlock,
                  checkinRequest: checkinRequest,
                  checkinLoading: checkinLoading,
                  hasReviewed: hasReviewed,
                  isConfirmed: isConfirmed,
                  workerWorkConfirmed: workerWorkConfirmed,
                  workDayPassed: _workDayPassed,
                  workEnded: _workEnded,
                  proposalWaiting: workConfirmationStatus == 'proposed',
                  answerBelow: workConfirmations.any((c) => c.status == 'proposed' && !c.isExpiredProposal),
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
// 사장님 공고 줄 (12-16 시안 owner-home-chat-final)
// 회색 칸 하나: 공고명 · 날짜 시간 · 급여, 오른쪽 버튼 하나. 단계 바·상태 문장은 앱바 상태 칩이 대신한다
// ─────────────────────────────────────────────

extension on ChatRoomJobPanel {
  /// '12/21(월)' — 여러 날·지난 근무는 예전 표기('11/15~11/16', '6/9 지난 근무')
  String? get _ownerDay {
    final d = _lastWorkDay;
    final s = '${_pick(['start_date', 'startDate']) ?? ''}';
    final day = d == null ? null : DateTime.tryParse(d);
    if (day == null || _workDayPassed || (s.length >= 10 && s.substring(0, 10) != d)) return _workDayLabel;
    return '${day.month}/${day.day}(${'월화수목금토일'[day.weekday - 1]})';
  }

  /// 오른쪽 버튼 하나(글자, 누르면, 꽉 찬 파랑). 시간이 걸린 일(마감 안내·근무 끝)은 그때만 [근무 보기] 자리에 온다
  (String, VoidCallback?, bool)? get _ownerAction {
    if (isCompleted || status != 'active') return null;
    final open = workConfirmationStatus ?? '';
    final waiting = open == 'proposed';
    final arrived = open == 'checked_in';
    final accepted = const {'accepted', 'scheduled', 'day_before_confirmed', 'day_of_confirmed'}.contains(open);
    if (workDone && !arrived) return ('근무 제안', onProposeWorkConfirmation, true);
    if ((isConfirmed && !waiting) || accepted || arrived) {
      if (onCloseNotice != null && !arrived) return ('마감 안내', onCloseNotice, false);
      // 근무 칸이 있는 근무(시범 가게)는 출퇴근 확인·완료를 근무 칸에서(12-07 대표 "채팅에서는 제안과 수락 이것만")
      if (arrived || _workEnded || onOpenWork == null) {
        return onConfirmRecord != null ? ('근무 칸', onConfirmRecord, false) : ('근무 끝났어요', onMarkCompleted, false);
      }
      return ('근무 보기', onOpenWork, false);
    }
    if (waiting || hasPendingWorkConfirmation) return ('제안 확인', onOpenWork, false); // 앱바 칩이 '제안 보냄' — 같은 말 두 번 하지 않게(시안)
    if (onProposeWorkConfirmation == null) return null; // 아리 면접 결과 띠에 이미 있다.
    return ('근무 제안', onProposeWorkConfirmation, true);
  }

  Widget _buildOwner() {
    final action = _ownerAction;
    final when = [if (_ownerDay case final d?) d, if (_timeText.isNotEmpty) _timeText.replaceAll(' ', '')].join(' ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      decoration: const BoxDecoration(
        color: AppColors.bgCard,
        border: Border(bottom: BorderSide(color: AppColors.border, width: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: onOpenJobDetail,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text.rich(
                          TextSpan(children: [
                            if (when.isNotEmpty) TextSpan(text: '$when · '),
                            TextSpan(
                              text: _payText,
                              style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
                            ),
                          ]),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.jobMeta,
                        ),
                      ],
                    ),
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(width: 8),
                  _BarButton(action.$1, onTap: action.$2, solid: action.$3),
                ],
              ],
            ),
          ),
          if (_daysLine case final line?)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
              child: Text(line, style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
            ),
          // 오른쪽 버튼이 [근무 끝났어요]·[근무 칸]·[마감 안내]·[근무 제안]으로 바뀌어도 근무 시트(출근 확인·노쇼 신고·계약서)는
          // 늘 열 수 있게 — 끝 시각이 지나 [근무 보기]가 빠지면 출근 확인·노쇼 신고·계약서 길이 없었다(12-16 출시 전 검사)
          if (onOpenWork != null && action?.$2 != onOpenWork)
            Align(
              alignment: Alignment.centerRight,
              child: AppTextLink(
                workConfirmations.any((c) => c.contractStatus == 'signed' || c.contractStatus == 'client_signed')
                    ? '근무·계약서 보기'
                    : '근무 보기',
                onPressed: onOpenWork,
              ),
            ),
          if (schedule case final s?) ...[
            const SizedBox(height: 8),
            Text(scheduleSummaryLine(s), style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary)),
          ],
          // 근무가 끝났고 아직 평가 전 — 한 번 누르면 알바생 프로필의 '또 부르고 싶대요'가 된다
          if (isCompleted && onEvaluate != null) ...[
            const SizedBox(height: 8),
            Text('이번 알바생, 또 부르고 싶으세요?', style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: AppGrayButton(label: '아쉬웠어요', height: 40, onPressed: () => onEvaluate!(false))),
                const SizedBox(width: 8),
                Expanded(child: AppPrimaryButton(label: '또 부를래요', height: 40, onPressed: () => onEvaluate!(true))),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 공고 줄 오른쪽 버튼 — 할 일이면 꽉 찬 파랑, 보기만 하는 것은 연파랑
class _BarButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool solid;
  const _BarButton(this.label, {required this.onTap, required this.solid});

  @override
  Widget build(BuildContext context) => Material(
        color: solid ? AppColors.primaryDark : AppColors.primaryLight,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  maxLines: 1,
                  style: AppTextStyles.body2.copyWith(
                    color: solid ? Colors.white : AppColors.primaryDark,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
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
  /// 바로 아래 고정 카드에 날짜별 상태와 답 버튼이 있다 — 누를 게 없으면 안내 줄을 접는다(320에서 대화가 한 줄도 안 보였다, 12-25)
  final bool answerBelow;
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
    this.answerBelow = false,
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
      line = '도착하면 [출근 확인]만 누르면 돼요';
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
      line = upcomingWorkLine;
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
          : upcomingWorkLine;
      icon = Icons.event_available_rounded;
    } else {
      line = '아직 확정 전이에요. 제안이 오면 조건을 확인하세요';
    }
    if (answerBelow && action == null && !_isCancelled && !ended) return const SizedBox.shrink();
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
