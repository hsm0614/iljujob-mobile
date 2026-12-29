import 'dart:convert';
import 'package:iljujob/data/models/job.dart' show PostingDays;
// lib/presentation/chat/work_confirmation_card.dart
import 'package:iljujob/utils/work_days.dart' show shortDay;
import 'package:flutter/material.dart';
import 'package:iljujob/widget/picker_sheets.dart';
import 'package:iljujob/utils/chat_stage.dart';
import 'package:iljujob/utils/apply_stage.dart';
import 'package:intl/intl.dart';
import 'message_list.dart' show proposalTotalText;
import 'checkin_request_sheet.dart';
import '../ari/ari_attendance_ui.dart';
import 'package:image_picker/image_picker.dart';
import '../../config/app_theme.dart';
import '../../data/services/work_confirmation_service.dart';
import '../../data/services/contract_service.dart';
import '../contract/contract_sheets.dart';
import '../contract/contract_change_screen.dart';
import '../ari/ari_assignment_screen.dart';
import '../ari/ari_ask_sheet.dart' show showAriAskSheet;
import '../../utils/condition_guard.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/data/services/ai_consent.dart';
import '../../widget/app_motion.dart';
export 'package:iljujob/utils/work_days.dart' show shortDay;

// ── 채팅 내 출근 확정 카드 ──────────────────────────────────
class WorkConfirmationCard extends StatelessWidget {
  final WorkConfirmation confirm;
  final String userType; // 'worker' | 'client'
  final VoidCallback? onAccept;
  final VoidCallback? onReject;
  final VoidCallback? onNoShow;
  /// 알바생 출근 확인 응답: day_before_confirmed / day_of_confirmed / checked_in / cancelled
  final void Function(String status)? onWorkerStatus;
  /// 계약서를 보냈거나 서명한 뒤 카드 다시 불러오기
  final VoidCallback? onChanged;
  final VoidCallback? onRetryCheckin;
  /// 알바생이 오늘 출근 확인(GPS)을 했다 — 약속 상태가 아직 확정이어도 '출근함'으로 보인다
  final bool checkedIn;

  const WorkConfirmationCard({
    super.key,
    required this.confirm,
    required this.userType,
    this.onAccept,
    this.onReject,
    this.onNoShow,
    this.onWorkerStatus,
    this.onChanged,
    this.onRetryCheckin,
    this.checkedIn = false,
  });

  // 수락된 약속(채팅 채용 확정으로 자동 생성된 것 포함)에 계약서가 없을 때 — #576.
  // 출근(checked_in)한 뒤에도 끝날 때까지 서명·보내기(§7-5: 출근하면 서명 버튼이 사라졌다). 출근 중이면 밤샘 자정 넘어도
  bool get _contractOpen =>
      (confirm.status == 'checked_in' || !isWorkDatePast(confirm.workDate)) &&
      [
        'accepted', 'scheduled', 'day_before_confirmed', 'day_of_confirmed', 'checked_in',
      ].contains(confirm.status);

  // 아리 '말한 대로 바꿔 주기'는 시작 전 단일 근무만(여러 날 묶음은 계약서 화면에서) — 서버 lib/ariChange.js와 같은 선
  bool get _timeChangeOpen =>
      confirm.groupId == null &&
      !isWorkDatePast(confirm.workDate) &&
      const ['accepted', 'scheduled', 'day_before_confirmed', 'day_of_confirmed'].contains(confirm.status);

  Future<void> _askAriTimeChange(BuildContext context) async {
    TimeOfDay t(String v, int h) {
      final p = v.split(':');
      return TimeOfDay(hour: int.tryParse(p.first) ?? h, minute: p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
    }
    final picked = await pickTimeRangeSheet(context, start: t(confirm.startTime, 9), end: t(confirm.endTime, 18));
    if (picked == null || !context.mounted) return;
    String hm(TimeOfDay x) => '${x.hour.toString().padLeft(2, '0')}:${x.minute.toString().padLeft(2, '0')}';
    final d = DateTime.tryParse(confirm.workDate);
    final day = d == null ? confirm.workDate : '${d.month}/${d.day}';
    await showAriAskSheet(context,
        first: '${confirm.workerName ?? '이 알바생'}님 $day 근무 계약서 시간을 ${hm(picked.$1)}~${hm(picked.$2)}로 바꿔 줘 (약속 ${confirm.id})');
  }

  Future<void> _sign(BuildContext context) async {
    final impUid = await verifyIdentityForSigning(context);
    if (impUid == null || !context.mounted) return;
    final m = ScaffoldMessenger.of(context);
    try {
      await ContractService.sign(confirm.id, identityImpUid: impUid);
      m.showSnackBar(const SnackBar(content: Text('근로계약서에 서명했어요.')));
      onChanged?.call();
    } catch (e) {
      m.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  /// 알바생 주 버튼 (라벨, 다음 상태). 근무일 오늘 여부로 갈린다 — 서버 workConfirmationRules와 같은 표
  (String, String)? _workerNext() {
    final s = confirm.status;
    final today = isWorkDateToday(confirm.workDate);
    if (confirm.progressStep == 2 && inShiftWindow(
          confirm.workDate, startTime: confirm.startTime, endTime: confirm.endTime,
        )) {
      return ('출근 확인', 'checked_in');
    }
    if (today && ['accepted', 'scheduled', 'day_before_confirmed'].contains(s)) {
      return ('출발해요', 'day_of_confirmed');
    }
    if (isWorkDateToday(confirm.workDate, now: DateTime.now().add(const Duration(days: 1))) &&
        ['accepted', 'scheduled'].contains(s)) {
      return ('갈게요', 'day_before_confirmed');
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // 근무가 끝난 '제안'은 수락할 수 없다(서버 expired, PROPOSAL_EXPIRED) — 확정처럼 보이지 않게 회색 '지난 제안'
    final expiredProposal = confirm.isExpiredProposal;
    final ariId = confirm.ariAssignmentId;
    final isProposed = confirm.status == 'proposed' && !expiredProposal;
    final isPast =
        expiredProposal ||
        ['cancelled', 'completed', 'no_show'].contains(confirm.status);
    final canReportNoShow = [
      'accepted',
      'scheduled',
      'day_before_confirmed',
      'day_of_confirmed',
    ].contains(confirm.status);
    final approved = confirm.checkinRequest?.state == 'approved';
    final arrived = (approved && canReportNoShow) || isArrived(confirm, checkedIn: checkedIn);
    final declined = confirm.isDeclinedProposal;
    // 바로 알아듣는 말(12-06 대표): 알바생 '답해 주세요 → 확정 → 출근함 → 끝남'
    final worker = userType != 'client';
    final request = canReportNoShow || approved ? confirm.checkinRequest : null;
    final waiting = request?.state == 'pending';
    final rejected = request?.state == 'rejected';
    final requestLine = switch (request?.state) {
      'approved' => '사장님이 ${request!.time} 출근을 확인했어요',
      'rejected' => request!.workerLine,
      'pending' when worker => request!.workerLine,
      'pending' => '${confirm.workerName ?? '알바생'}님이 ${request!.time}에 출근 요청했어요 · ${request.reason}',
      _ => null,
    };
    Future<void> decide({bool reject = false}) async {
      final reason = reject ? await showRejectCheckin(context) : null;
      if (!context.mounted || (reject && reason == null)) return;
      try {
        await WorkConfirmationService.decideCheckin(
          confirm.id, request!.id, rejectReason: reason,
        );
        ariAttendanceChanges.value++;
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                e is WorkConfirmationException ? e.message : '연결을 확인해 주세요.',
              ),
            ),
          );
        }
      }
      if (context.mounted) onChanged?.call();
    }
    final statusLabel = workPlainLabel(
      confirm, worker: worker, arrived: arrived,
    );
    // 알바생 제안: 총 금액과 [할게요]를 날짜·시간 바로 아래(12-06 대표)
    final offer = isProposed && worker;
    final total = offer ? workTotalPayText(confirm) : null;
    final statusColor =
        expiredProposal || declined
            ? AppColors.textTertiary
            : arrived
            ? AppColors.badgeSameDay
            : _statusColor(confirm.status);
    // 출근한 뒤엔 [못 가요]·[출발해요]가 없다
    final workerNext =
        userType == 'worker' && onWorkerStatus != null && !arrived && !waiting && !rejected ? _workerNext() : null;
    // 시범 가게(아리): 출발·도착은 채팅 위 [출근 확인] → [퇴근했어요] 한 길 — 카드에는 '갈게요'(전날 확인)·'못 가요'만 남긴다
    // 12-07 대표 "채팅에서는 제안과 수락 이것만": 근무 칸이 있는 근무는 전날 확인·출발도 '내 근무'에서 — 카드엔 [못 가요]만
    final ariPunch = ariId != null && workerNext != null;
    void openAri() => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AriAssignmentScreen(id: ariId!, fromChat: true),
      ),
    );
    final showAriLink = ariId != null && !ariPunch && !isProposed && !expiredProposal && confirm.status != 'cancelled';

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 헤더
            Row(
              children: [
                // 사장님이 일을 제안한 순간 — 놀란 일주이 톡(12-07, 알바생 쪽만)
                if (offer) ...[
                  const Iljui(size: 30, mood: IljuiMood.surprised, motion: IljuiMotion.pop),
                  const SizedBox(width: 8),
                ],
                Text(
                  offer ? '근무 제안' : '근무', style: AppTextStyles.body1.copyWith(
                    fontWeight: FontWeight.w700, color: AppColors.textPrimary,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(
                      fontSize: AppFontSize.caption,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Divider(height: 1, color: AppColors.bgMuted),
            const SizedBox(height: 14),

            // 근무 정보
            _Row(
              icon: Icons.event_rounded,
              label: '날짜',
              value: _formatDate(confirm.workDate),
            ),
            const SizedBox(height: 8),
            _Row(
              icon: Icons.access_time_rounded,
              label: '시간',
              value:
                  '${confirm.startTime.substring(0, 5)} ~ ${confirm.endTime.substring(0, 5)}',
            ),
            if (confirm.location != null && confirm.location!.isNotEmpty) ...[
              const SizedBox(height: 8),
              _Row(
                icon: Icons.location_on_rounded,
                label: '위치',
                value: confirm.location!,
              ),
            ],
            const SizedBox(height: 8),
            _Row(
              icon: Icons.payments_rounded,
              label: total != null ? '급여' : confirm.payUnit,
              value: total ?? '${NumberFormat('#,###').format(confirm.hourlyWage)}원',
            ),
            if (total != null && confirm.payUnit == '시급')
              Padding(
                padding: const EdgeInsets.only(left: 44, top: 2),
                child: Text(
                  '시급 ${NumberFormat('#,###').format(confirm.hourlyWage)}원', style: AppTextStyles.caption,
                ),
              ),

            if (requestLine != null) ...[
              const SizedBox(height: 12),
              Text(requestLine),
              // 근무 칸이 있는 근무: 사장님 [출근 맞아요]는 근무 칸 출퇴근 맨 위에서(12-07 A1·대표)
              if (!worker && waiting && ariId == null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                  Expanded(
                      child: AppGrayButton(
                        label: '거절', height: 40, onPressed: () => decide(reject: true),
                      ),
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                      flex: 2, child: AppPrimaryButton(
                        label: '출근 맞아요', height: 40, onPressed: decide,
                      ),
                    ),
                  ],
                ),
              ] else if (worker && rejected && ariId == null && inShiftWindow(
                    confirm.workDate, startTime: confirm.startTime, endTime: confirm.endTime,
                  ))
                AppGrayButton(
                  label: '다시 요청', height: 40, onPressed: onRetryCheckin,
                ),
            ],

            // 알바생 제안 답하기 — 카드 위쪽에
            if (offer) ...[
              // 클릭 동의 고지 — 버튼 바로 위에 있어야 [할게요]가 서명 의사표시가 된다. 계약서가 붙었을 때만
              if (confirm.contractStatus == 'client_signed') ...[
                const SizedBox(height: 12),
                _ContractNotice(
                  onView: () => openLaborContract(context, confirm.id),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: AppGrayButton(
                      label: '어려워요',
                      height: 40,
                      onPressed: onReject,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: AppPrimaryButton(
                      height: 40,
                      onPressed: onAccept,
                      label: confirm.contractStatus == 'client_signed' ? '동의하고 할게요' : '할게요',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // 감점 안내는 지원할 때가 아니라 수락하는 이 자리에서(12-06 대표 결정)
              const Text(
                '[어려워요]를 눌러도 감점은 없어요 · 수락 뒤 취소하면 매너 −3점·활동 −15점', style: AppTextStyles.caption,
              ),
            ],
            if (!isPast && !offer) ...[
              const SizedBox(height: 16),
              _StatusHint(
                confirm: confirm, userType: userType, arrived: arrived, showText: requestLine == null,
              ),
            ],
            if (declined) ...[
              const SizedBox(height: 12),
              Text(
                userType == 'client' ? '알바생이 이 제안을 어렵다고 했어요.' : '이 제안을 거절했어요. 감점은 없어요.',
                style: AppTextStyles.body2.copyWith(
                  color: AppColors.textTertiary,
                ),
              ),
            ],
            if (expiredProposal) ...[
              const SizedBox(height: 12),
              Text(
                '근무 시간이 지나 이 제안은 끝났어요.', style: AppTextStyles.body2.copyWith(
                  color: AppColors.textTertiary,
                ),
              ),
            ],
            // 시범 가게: 출퇴근·쉰 시간·정정은 아리 근무 기록에서(사장님 [대신 적기] 포함)
            if (showAriLink) ...[
              const SizedBox(height: 12),
              AppGrayButton(
                label: '출퇴근 기록 보기', height: 40, onPressed: openAri,
              ),
            ],

            // 근로계약서(자체 전자서명) — 양쪽 모두 언제든 열람·저장(교부)
            if (confirm.contractStatus == 'signed' ||
                (confirm.contractStatus == 'client_signed' && !(isProposed && userType == 'worker'))) ...[
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: AppTextLink(
                  confirm.contractStatus == 'signed' ? '근로계약서 보기 · 서명 완료' : '근로계약서 보기 · 알바생 서명 전',
                  icon: Icons.description_outlined,
                  onPressed: () => openLaborContract(context, confirm.id),
                ),
              ),
              // 아리로 바꾼 근무 시간 — 알바생이 서명해야 바뀐다(그 전엔 지금 계약 그대로)
              if (confirm.contractChangeId case final changeId?)
                userType == 'worker'
                    ? AppTextLink('사장님이 근무 시간을 바꾸자고 해요 · 확인하기',
                        onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => ContractChangeScreen(id: changeId, onChat: () => Navigator.of(context).pop()))))
                    : Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('바꾼 근무 시간 · 알바생 확인 기다리는 중',
                            style: AppTextStyles.body2.copyWith(color: AppColors.textSecondary)),
                      )
              // 사장님: 계약 시간을 보는 이 자리에서 바로 바꾸기 → 새 시간 고르면 아리가 전·후 카드를 만든다(12-24 #2134 Codex 관문1·2)
              else if (userType == 'client' && _timeChangeOpen)
                AppTextLink('근무 시간 바꾸기', icon: Icons.schedule, onPressed: () => _askAriTimeChange(context)),
            ],

            // 사장님: 확정됐는데 계약서가 없으면 [계약서 보내기] — 제안 시트의 계약서 칸·본인인증을 그대로 쓴다
            if (userType == 'client' && confirm.contractStatus == null && _contractOpen) ...[
              const SizedBox(height: 12),
              AppPrimaryButton(
                height: 40,
                onPressed: () => showSendContractSheet(
                  context, confirm, onDone: onChanged,
                ),
                icon: Icons.description_outlined,
                label: '계약서 보내기',
              ),
            ],
            // 알바생: 수락한 뒤에 받은 계약서 — 본인인증 후 서명
            if (userType == 'worker' && confirm.contractStatus == 'client_signed' && _contractOpen) ...[
              const SizedBox(height: 8),
              _ContractNotice(
                onView: () => openLaborContract(context, confirm.id),
                text: '사장님이 근로계약서를 보냈어요. 본인인증 후 위 조건으로 전자서명돼요.',
              ),
              const SizedBox(height: 8),
              AppPrimaryButton(
                label: '본인인증하고 서명하기', height: 40, onPressed: () => _sign(context),
              ),
            ],

            // 사장님: 알바생이 취소했거나 아직 출근 확인 전이면 대체 후보 찾기 (결원 복구)
            if (userType == 'client' && !isWorkDatePast(confirm.workDate) &&
                [
                  'cancelled', 'accepted', 'scheduled',
                ].contains(confirm.status)) ...[
              const SizedBox(height: 12),
              AppGrayButton(
                height: 40,
                onPressed: () => Navigator.pushNamed(
                  context, '/vacancy-recovery', arguments: confirm.id,
                ),
                label: confirm.status == 'cancelled' ? '대체 후보 찾기' : '답이 없나요? 대체 후보 보기',
              ),
            ],

            // 알바생 출근 확인 (수락 이후 ~ 출근 전)
            if (workerNext != null) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: AppGrayButton(
                      label: '못 가요',
                      height: 40,
                      onPressed: () => onWorkerStatus!('cancelled'),
                    ),
                  ),
                  // 시범 가게 당일: 출퇴근은 채팅 위 [출근 확인]에서만 — 여기엔 [못 가요]만
                  if (!ariPunch) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: AppPrimaryButton(
                        height: 40,
                        onPressed: () => onWorkerStatus!(workerNext.$2),
                        label: workerNext.$1,
                      ),
                    ),
                  ],
                ],
              ),
            ],

            // 수락한 근무 → 내 캘린더에(2시간 전 알림 포함). 노쇼 줄이기
            if (userType == 'worker' && confirm.calendarUrl != null && !isPast)
              Align(
                alignment: Alignment.centerLeft,
                child: AppTextLink(
                  '캘린더에 추가',
                  icon: Icons.event_outlined,
                  onPressed: () => launchUrl(
                    Uri.parse(confirm.calendarUrl!), mode: LaunchMode.externalApplication,
                  ),
                ),
              ),

            // 노쇼 신고 버튼 (사장님 전용, 수락 이후 ~ 출근 완료 전)
            if (userType == 'client' &&
                canReportNoShow &&
                onNoShow != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: onNoShow,
                  icon: const Icon(Icons.person_off_rounded, size: 15),
                  label: oneLine('노쇼 신고'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                  ).merge(appSmallButton),
                ),
              ),
              const SizedBox(height: 6),
              // 서버 workConfirmationController.AUTO_COMPLETE_HOURS 와 같은 값. 시범 가게(아리)는 출근 기록 기준(48시간 자동 완료 없음)
              Text(
                ariId != null
                    ? '근무가 끝나면 사장님이 기록을 확인해요'
                    : '근무가 끝나고 48시간 안에 신고가 없으면 출근한 것으로 완료돼요',
                style: AppTextStyles.caption,
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatDate(String raw) {
    try {
      final dt = DateTime.parse(raw);
      return DateFormat('M월 d일(E)', 'ko_KR').format(dt);
    } catch (_) {
      return raw;
    }
  }

  Color _statusColor(String s) => switch (s) {
    'proposed' => AppColors.pending,
    'accepted' ||
    'scheduled' ||
    'day_before_confirmed' ||
    'day_of_confirmed' => AppColors.textPrimary,
    'checked_in' || 'completed' => AppColors.badgeSameDay,
    'cancelled' || 'no_show' => AppColors.error,
    _ => AppColors.textSecondary,
  };
}

class _Row extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _Row({required this.icon, required this.label, required this.value});

  // 라벨 길이가 달라 값이 들쭉날쭉했다 — 라벨 칸을 고정폭으로
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(width: 44, child: Text(label, style: AppTextStyles.body2)),
      Expanded(
        child: Text(
          value, style: AppTextStyles.body2.copyWith(
            fontWeight: FontWeight.w600, color: AppColors.textPrimary,
          ),
        ),
      ),
    ],
  );
}

/// 근무 진행 단계(묶음 2a): 제안 → 답 → 확정 → 출근 → 완료. 배달 앱 주문 추적처럼 지금 어디인지 한눈에.
/// 단계 번호는 WorkConfirmation.progressStep. 알바생 제안 카드엔 안 그린다(12-06 대표) — 알바생에겐 둘째 칸이 늘 지난 일

class _StatusHint extends StatelessWidget {
  final WorkConfirmation confirm;
  final String userType;
  final bool arrived;
  final bool showText;
  const _StatusHint({
    required this.showText, required this.confirm, required this.userType, this.arrived = false,
  });

  // 알바생에겐 첫 단계가 '제안 받음'
  List<String> get _steps => userType == 'worker'
      ? const ['제안 받음', '답함', '확정', '출근', '완료']
      : const ['제안 보냄', '답 기다림', '확정', '출근', '완료'];

  int get _current => (arrived ? 3 : confirm.progressStep).clamp(0, _steps.length - 1);

  @override
  Widget build(BuildContext context) {
    final text = workStatusHint(confirm, userType, arrived: arrived);
    final cur = _current;

    // 단계가 바뀌면 선이 다음 점까지 차오르고, 지난 점엔 체크가 톡 튀어나온다 (2026-11-15).
    // begin==end라 카드가 처음 그려질 땐 움직이지 않고, 상태가 바뀔 때만 움직인다.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: cur.toDouble(), end: cur.toDouble()),
      duration: AppMotion.base,
      curve: AppMotion.out,
      builder: (context, v, _) {
        final now = v.round();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                for (var i = 0; i < _steps.length; i++) ...[
                  _dot(done: v - i > 0.98, now: i == now && v - i <= 0.98),
                  if (i < _steps.length - 1)
                    Expanded(
                      child: Container(
                        height: 2,
                        color: AppColors.border,
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: (v - i).clamp(0.0, 1.0),
                          child: Container(color: AppColors.textSecondary),
                        ),
                      ),
                    ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < _steps.length; i++)
                  Flexible(
                    child: Text(
                    _steps[i],
                    textAlign: TextAlign.center,
                    style: AppTextStyles.caption.copyWith(
                      color:
                          i == now
                              ? AppColors.textPrimary
                              : i < now
                              ? AppColors.textSecondary
                              : AppColors.textTertiary,
                      fontWeight: i == now ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            // 안내 문구도 바뀔 때 부드럽게
            if (showText) AnimatedSwitcher(
              duration: AppMotion.base,
              child: Text(
                  text, key: ValueKey(text), style: AppTextStyles.body2,
                ),
            ),
          ],
        );
      },
    );
  }

  Widget _dot({required bool done, required bool now}) {
    return AnimatedContainer(
      duration: AppMotion.fast,
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: now ? AppColors.textPrimary : done ? AppColors.textSecondary : AppColors.bgCard,
        border: Border.all(
          color:
              done
                  ? AppColors.textSecondary
                  : now
                  ? AppColors.textPrimary
                  : AppColors.border,
          width: now ? 4 : 2,
        ),
      ),
      child: AnimatedScale(
        scale: done ? 1 : 0,
        duration: AppMotion.base,
        curve: AppMotion.emph,
        child: const Icon(Icons.check_rounded, size: 10, color: Colors.white),
      ),
    );
  }
}

/// 출근했나: 약속이 checked_in 이거나, 오늘 근무인데 알바생이 출근 확인(GPS)을 했다
bool isArrived(WorkConfirmation c, {bool checkedIn = false, DateTime? now}) =>
    c.status == 'checked_in' ||
    (checkedIn &&
        isWorkDateToday(c.workDate, now: now) &&
        const [
          'accepted', 'scheduled', 'day_before_confirmed', 'day_of_confirmed',
        ].contains(c.status));

/// 채팅 안내(아리 코치)가 볼 근무 하나와 그 단계(12-15). 지난 근무·거절·만료 제외 →
/// 진행 중(오늘 시간대) → 오늘 확정 → 다가오는 확정 순, 확정이 없으면 답 기다리는 제안.
/// 계약서는 서명 대기·서명 완료만 '보냄'(void는 다시 보낼 수 있다).
({WorkConfirmation? target, String? step}) coachPick(
  List<WorkConfirmation> all, {
  required bool isClient, bool checkedIn = false, DateTime? now,
}) {
  const live = ['accepted', 'scheduled', 'day_before_confirmed', 'day_of_confirmed', 'checked_in'];
  final cs = all.where((c) =>
      (c.status == 'proposed' ? !c.isExpiredProposalAt(now: now) : live.contains(c.status)) &&
      !workShiftEnded(c.workDate, startTime: c.startTime, endTime: c.endTime, now: now)).toList()
    ..sort((a, b) => a.workDate.compareTo(b.workDate));
  final confirmed = cs.where((c) => c.status != 'proposed').toList();
  final WorkConfirmation? target = confirmed.where((c) => c.status == 'checked_in' ||
          inShiftWindow(c.workDate, startTime: c.startTime, endTime: c.endTime, now: now)).firstOrNull ??
      confirmed.where((c) => isWorkDateToday(c.workDate, now: now)).firstOrNull ??
      confirmed.firstOrNull ??
      cs.firstOrNull;
  final step = chatCoachStep(
    isClient: isClient,
    hasProposal: target != null,
    accepted: target != null && target.status != 'proposed',
    contractSent: const ['client_signed', 'signed'].contains(target?.contractStatus),
    workToday: target != null && isWorkDateToday(target.workDate, now: now),
    checkedIn: target != null && isArrived(target, checkedIn: checkedIn, now: now),
  );
  return (target: target, step: step);
}

/// 근무 카드 꼬리표 — 바로 알아듣는 말(12-06 대표). 이름은 내 활동과 같은 workStatusLabel 한 곳,
/// 지난 제안·거절됨·출근함(GPS)만 카드가 더 안다. 제안은 사장님에게 '답 기다리는 중'
String workPlainLabel(
  WorkConfirmation c, {
  required bool worker, bool arrived = false,
}) {
  if (c.isExpiredProposal) return '지난 제안';
  if (c.isDeclinedProposal) return '거절됨';
  if (arrived) return '출근함';
  if (c.status == 'proposed' && !worker) return '답 기다리는 중';
  return workStatusLabel(c.status);
}

/// '1/17(일)'
/// 여러 날 묶음의 날짜별 상태 한 줄 — '1/16(토) 확정 · 1/17(일) 답변 필요'(사장님은 '답변 대기').
/// 나흘부터는 '확정 3일 · 답변 필요 2일'. 하루라도 확정이라고 전체를 확정으로 뭉치지 않는다(12-25)
String workDaysLine(List<WorkConfirmation> group, {required bool worker, bool checkedIn = false}) {
  final shown = group.where((c) => c.status != 'cancelled' || (!worker && c.isDeclinedProposal)).toList();
  String label(WorkConfirmation c) => c.status == 'proposed' && !c.isExpiredProposal
      ? (worker ? '답변 필요' : '답변 대기')
      : workPlainLabel(c, worker: worker, arrived: isArrived(c, checkedIn: checkedIn));
  if (shown.length <= 3) return shown.map((c) => '${shortDay(c.workDate)} ${label(c)}').join(' · ');
  final n = <String, int>{};
  for (final c in shown) {
    n[label(c)] = (n[label(c)] ?? 0) + 1;
  }
  return n.entries.map((e) => '${e.key} ${e.value}일').join(' · ');
}

/// 답을 기다리는 날과 확정된 날이 같이 있는 묶음
bool isPartlyAccepted(List<WorkConfirmation> group) =>
    group.any((c) => c.status == 'proposed' && !c.isExpiredProposal) && group.any((c) => c.progressStep >= 2);

/// 알바생 [할게요] 전 마지막 확인 — 확정되는 날짜를 말한다(12-25 시안). 계약서가 붙었으면 이어서 본인인증
Future<bool> confirmAcceptProposal(BuildContext context, List<WorkConfirmation> days, {bool othersOpen = false}) {
  final c = days.first;
  final one = days.length == 1;
  String hm(String t) => t.length >= 5 ? t.substring(0, 5) : t;
  final signs = days.any((d) => d.contractStatus == 'client_signed');
  final total = proposalTotalText(days);
  return showAppSheet(
    context,
    title: one ? '${shortDay(c.workDate)} 근무를 확정할까요?' : '${days.length}일 모두 확정할까요?',
    message: [
      if (one && othersOpen) '선택한 날짜만 확정돼요. 다른 날짜는 답변 전으로 남아요.',
      if (signs) '확정하면 본인인증 후 근로계약서에 서명해요.',
      '수락 뒤 취소하면 매너 점수 3점, 활동 점수 15점이 깎여요.',
    ].join('\n'),
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.bgMuted, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Text(
        [
          if (!one) days.map((d) => shortDay(d.workDate)).join(' · '),
          '${hm(c.startTime)}~${hm(c.endTime)} · ${c.payUnit} ${NumberFormat('#,###').format(c.hourlyWage)}원',
          if (total.isNotEmpty) '$total · 수당·공제 전',
          if ((c.location ?? '').trim().isNotEmpty) c.location!.trim(),
        ].join('\n'),
        style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, height: 1.6),
      ),
    ),
    confirmLabel: one ? '${shortDay(c.workDate)} 확정' : '${days.length}일 확정',
    cancelLabel: '취소',
  );
}

/// 알바생 제안 카드 '총 N원' — 시간 × 시급(법정 휴게 뺌, 제안 시트 proposalPayText와 같은 기준).
/// 일급은 그대로(단위는 payUnit). 셈할 수 없으면 null
String? workTotalPayText(WorkConfirmation c) {
  final t = proposalTotalText([c]); // 계산은 한 곳(message_list)
  return t.isEmpty ? null : t;
}

/// 단계 아래 안내 한 줄. 오늘 근무면 '전날 18시에 물어봐요' 같은 지난 일 말을 하지 않는다
String workStatusHint(
  WorkConfirmation c, String userType, {
  bool arrived = false, DateTime? now,
}) {
  final client = userType == 'client';
  final today = isWorkDateToday(c.workDate, now: now);
  // 전날 18시가 이미 지났으면 '전날 18시에 물어봐요'는 지킬 수 없다(12-07 퍼널)
  final lateTomorrow = _pastEveBeforeWork(c.workDate, now);
  if (arrived) return client ? '알바생이 출근했어요. 근무가 끝나면 확인해 주세요.' : '출근했어요.';
  return switch (c.status) {
    'proposed' when client => '알바생이 [할게요]를 누르면 근무가 확정돼요.',
    'proposed' => '[할게요]를 누르면 근무가 확정돼요.',
    'accepted' || 'scheduled' when today =>
      client ? '오늘 근무예요. 알바생이 도착해 출근을 남기면 여기서 보여요.' : '오늘 근무예요. 도착하면 출근을 남겨 주세요.',
    'accepted' || 'scheduled' when lateTomorrow =>
      client ? '내일 근무예요. 알바생이 도착해 출근을 남기면 여기서 보여요.' : '내일 근무예요. 도착하면 출근을 남겨 주세요.',
    'accepted' || 'scheduled' when client => '알바생이 아직 출근 확인 전이에요. 전날 18시에 알바생에게 물어봐요.',
    'accepted' || 'scheduled' => '근무가 확정됐어요. 전날 18시에 출근 확인을 물어봐요.',
    'day_before_confirmed' when today => '출근하겠다고 답했어요. 오늘 근무예요.',
    'day_before_confirmed' => '내일 출근 확인 완료. 당일 시작 3시간 전에 한 번 더 물어봐요.',
    'day_of_confirmed' => '출발 확인 완료.',
    'checked_in' when client => '알바생이 출근했어요. 근무가 끝나면 확인해 주세요.',
    'checked_in' => '출근했어요.',
    'completed' => '근무가 끝났어요.',
    _ => '근무가 진행 중이에요.',
  };
}

/// 제안 시트 급여 줄 — 여러 날이면 '하루 N원' + 둘째 줄 'n일 합계 M원'(12-05 시험: 하루치가 '총'으로 읽혔다)
String proposalPayText({
  required double workHours,
  required int breakMinutes,
  required int wage,
  int days = 1,
}) {
  final fmt = NumberFormat('#,###');
  final h = workHours == workHours.roundToDouble() ? workHours.toInt().toString() : workHours.toStringAsFixed(1);
  final pay = (workHours * wage).round();
  // '실근로·휴게'는 사장님 말이 아니었다(12-06 점검) — 쉬는 시간이 있을 때만 말한다
  final head = breakMinutes > 0 ? '쉬는 시간 $breakMinutes분 빼고 $h시간' : '$h시간';
  if (days <= 1) return '$head · 총 ${fmt.format(pay)}원';
  return '$head · 하루 ${fmt.format(pay)}원\n$days일 합계 ${fmt.format(pay * days)}원';
}

/// 일급 제안 미리보기 — 하루 금액 그대로, 시간당은 참고로만
String dailyPayText({
  required double workHours,
  required int breakMinutes,
  required int daily,
  int days = 1,
}) {
  final fmt = NumberFormat('#,###');
  final h = workHours == workHours.roundToDouble() ? workHours.toInt().toString() : workHours.toStringAsFixed(1);
  final head = breakMinutes > 0 ? '쉬는 시간 $breakMinutes분 빼고 $h시간' : '$h시간';
  final perHour = workHours > 0 ? ' · 시간당 약 ${fmt.format((daily / workHours).round())}원' : '';
  if (days <= 1) return '$head$perHour · 총 ${fmt.format(daily)}원';
  return '$head$perHour\n$days일 합계 ${fmt.format(daily * days)}원';
}

/// 수락 완료 화면 안내 — 오늘 근무면 '전날' 알림 말을 뺀다
String acceptedReminderText(String workDate, {DateTime? now}) =>
    isWorkDateToday(workDate, now: now)
        ? '오늘 근무예요. 도착하면 출근을 남겨 주세요.'
        : _pastEveBeforeWork(workDate, now)
        ? '내일 근무예요. 시작 3시간 전에 알림으로 다시 알려드려요.'
        : '근무 전날과 3시간 전에 알림으로 다시 알려드려요.';

/// 근무가 내일이고 지금이 18시 이후인가(전날 18시 알림이 이미 지나감)
bool _pastEveBeforeWork(String? workDate, DateTime? now) {
  final n = now ?? DateTime.now();
  return n.hour >= 18 && isWorkDateToday(workDate, now: n.add(const Duration(days: 1)));
}

/// 알바생 [어려워요] 한 번 확인
Future<bool> confirmDeclineProposal(BuildContext context) => showAppSheet(
  context,
  title: '이 제안을 거절할까요?',
  message: '감점은 없어요. 사장님에게 어렵다고 알려요.',
  confirmLabel: '거절하기',
  cancelLabel: '돌아가기',
);

/// 사장님: 확정된 근무에 근로계약서 보내기 — 카드 버튼·'계약서도 바로' 푸시(hire_contract)가 연다 (#576)
Future<void> showSendContractSheet(
  BuildContext context, WorkConfirmation c, {
  VoidCallback? onDone,
}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => ProposeWorkConfirmationSheet(
        chatRoomId: c.chatRoomId,
        jobId: c.jobId,
        workerId: c.workerId,
        jobLocation: c.location,
        defaultWage: c.hourlyWage,
        payType: c.payUnit,
        defaultDate: c.workDate.split('T').first,
        defaultStartTime: c.startTime,
        defaultEndTime: c.endTime,
        attachConfirmId: c.id,
        onPropose: (_) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('근로계약서를 보냈어요. 알바생이 서명하면 알려 드려요.')),
      );
          onDone?.call();
        },
      ),
    );

// ── 근무 제안 시트 (사장님용, 묶음 2a) ────────────────
// 지원자 관리·채팅의 [채용]이 모두 여기로 온다(옛 '채용 확정' 즉시 확정은 없앴다). 공고 값(근무일·시간·급여·장소)으로 자동 채움. 근로계약서 정보도 이 시트 안에서 확인·수정(중첩 시트 없음)
class ProposeWorkConfirmationSheet extends StatefulWidget {
  final int? chatRoomId; // 없으면 서버가 공고·알바생 방을 찾거나 만든다
  final int jobId;
  final int workerId;
  final String? jobLocation;
  final int? defaultWage; // 공고 급여 그대로 — 시급이 아니면 시트가 시급으로 바꾼다
  final String? payType; // 시급·일급·주급·월급
  final String? defaultDate; // 공고 start_date
  final PostingDays? postingDays;
  final String? defaultEndDate; // 공고 end_date — 여러 날 공고면 날짜를 하나씩 고른다
  final String? workerName;
  /// 이미 보냈거나 확정된 날('yyyy-MM-dd' → '확정'·'답변 대기') — 다시 고를 수 없다
  final Map<String, String> takenDates;
  final String? defaultStartTime; // "09:00"
  final String? defaultEndTime; // "18:00"
  final String? weekdays; // 장기 공고 여부 ("월화수" 등, 있으면 장기)
  final String? jobType;

  /// 있으면 새 제안 대신 이 (수락된) 약속에 계약서만 붙인다 — 날짜·시간·급여 칸은 숨긴다(#576)
  final int? attachConfirmId;
  final Function(Map<String, dynamic>) onPropose;

  const ProposeWorkConfirmationSheet({
    super.key,
    this.chatRoomId,
    required this.jobId,
    required this.workerId,
    this.jobLocation,
    this.defaultWage,
    this.payType,
    this.defaultDate,
    this.defaultEndDate,
    this.postingDays,
    this.workerName,
    this.takenDates = const {},
    this.defaultStartTime,
    this.defaultEndTime,
    this.weekdays,
    this.jobType,
    this.attachConfirmId,
    required this.onPropose,
  });

  @override
  State<ProposeWorkConfirmationSheet> createState() =>
      _ProposeWorkConfirmationSheetState();
}

// 급여 지급일 — 당일·다음 날·매주 N요일·매월 N일(숫자로 고른다). 저장은 계약서에 그대로 들어갈 문장
const _payModes = ['근무 당일', '근무 다음 날', '매주', '매월'];
const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

class _ProposeWorkConfirmationSheetState
    extends State<ProposeWorkConfirmationSheet> {
  DateTime? _date;
  final List<DateTime> _moreDates = []; // 여러 날 제안(묶음 2b) — _date 말고 더 고른 날
  /// 고른 날 전부(날짜순, 중복 없음)
  List<DateTime> get _allDates => {if (_date != null) _date!, ..._moreDates}.toList()..sort();
  bool get _multi => _allDates.length > 1;
  void _setDates(Iterable<DateTime> days) {
    final sorted = days.toSet().toList()..sort();
    _date = sorted.firstOrNull;
    _moreDates
      ..clear()
      ..addAll(sorted.skip(1));
  }

  /// 여러 날 공고의 날짜들. 공고에 있는 날이지 지원자가 된다고 한 날이 아니라 미리 고르지 않는다(12-25)
  List<DateTime> _postingDays = const [];
  bool _review = false; // 보내기 전 조건 확인
  String? _taken(DateTime d) => widget.takenDates[DateFormat('yyyy-MM-dd').format(d)];

  // 제안 시트엔 계약서 칸이 없다(12-06 대표 '채용 제안하기는 날짜·시간·급여·보내기만') — 확정 뒤 카드 [계약서 보내기]에서만
  bool get _contractOn => _attach;
  TimeOfDay? _startTime;
  TimeOfDay? _endTime;
  final _wageCtrl = TextEditingController();
  final Set<int> _scheduleDays = {};
  String _schedulePayType = '시급';
  bool _loading = false;
  String? _error;

  // 근로계약서 정보 (사장님 1회 입력)
  bool _profileLoaded = false;
  bool _profileEditing = false;
  final _bizName = TextEditingController(); // 상호 — 앱 계정 이름과 사업자등록증 상호가 다를 수 있다
  final _rep = TextEditingController();
  final _biz = TextEditingController();
  bool _hasCertificate = false;
  bool _scanning = false;
  final _addr = TextEditingController();
  final _dutyCtrl = TextEditingController(); // 계약서 업무 내용 — 비우면 공고 분야·제목
  int? _breakMinutes; // 계약서 휴게시간 — null이면 공고 값 또는 법정 최소
  int? _minBreak; // 미리보기에서 받은 법정 최소
  bool _previewing = false;
  String _payMode = _payModes.first;
  String _payWeekday = '금';
  String _payMonthDay = '10'; // '1'~'31' 또는 '말일'
  String get _payDay => switch (_payMode) {
        '매주' => '매주 $_payWeekday요일',
        '매월' => _payMonthDay == '말일' ? '매월 말일' : '매월 $_payMonthDay일',
        _ => _payMode,
      };
  // 저장된 문장 → 고르는 값. 못 알아보면 false(펼쳐서 다시 고르게)
  bool _readPayDay(String s) {
    if (s == '근무 당일' || s == '근무 다음 날') { _payMode = s; return true; }
    final w = RegExp(r'^매주 ([월화수목금토일])요일$').firstMatch(s);
    if (w != null) { _payMode = '매주'; _payWeekday = w.group(1)!; return true; }
    final m = RegExp(r'^매월 (\d{1,2})일$').firstMatch(s);
    if (m != null && int.parse(m.group(1)!) >= 1 && int.parse(m.group(1)!) <= 31) { _payMode = '매월'; _payMonthDay = m.group(1)!; return true; }
    if (s == '매월 말일') { _payMode = '매월'; _payMonthDay = '말일'; return true; }
    return false;
  }
  String _payMethod = '계좌이체';

  static TimeOfDay? _parseTime(String? s) {
    final p = (s ?? '').split(':');
    if (p.length < 2) return null;
    final h = int.tryParse(p[0]), m = int.tryParse(p[1]);
    return h == null || m == null ? null : TimeOfDay(hour: h, minute: m);
  }

  @override
  void initState() {
    super.initState();
    _startTime = _parseTime(widget.defaultStartTime);
    _endTime = _parseTime(widget.defaultEndTime);

    // 근무일: 공고 첫 근무일이 오늘 이후면 그대로
    final d = DateTime.tryParse((widget.defaultDate ?? '').trim());
    if (d != null) {
      final day = DateTime(d.year, d.month, d.day);
      final now = DateTime.now();
      if (!day.isBefore(DateTime(now.year, now.month, now.day))) _date = day;
    }
    final end = DateTime.tryParse((widget.defaultEndDate ?? '').trim());
    final posted = widget.postingDays;
    if (posted != null && !_attach) {
      final now = DateTime.now().toUtc().add(const Duration(hours: 9));
      final today = DateTime(now.year, now.month, now.day);
      _postingDays = posted.days.where((day) => !day.isBefore(today)).toList();
      if (d != end || !_postingDays.contains(_date)) _date = null;
    } else if (d != null && end != null && !_attach && !_isLong) {
      final now = DateTime.now(), wd = widget.weekdays ?? '';
      final today = DateTime(now.year, now.month, now.day);
      var day = DateTime(d.year, d.month, d.day);
      if (day.isBefore(today)) day = today;
      final days = <DateTime>[
        for (; !day.isAfter(end) && day.difference(today).inDays <= 60; day = DateTime(day.year, day.month, day.day + 1))
          if (wd.trim().isEmpty || wd.contains(_weekdays[day.weekday - 1])) day,
      ];
      // 14일이 넘는 공고는 줄이 너무 길다 — 달력에서 고른다
      if (days.length > 1 && days.length <= maxProposalDays) _postingDays = days;
      if (end.isAfter(d)) _date = null;
    }
    if (_date != null && _taken(_date!) != null) _date = null;
    // 요일 공고면 공고 요일 중 가장 가까운 날로 — 월~금 공고에 '11월 15일(일)'이 채워져 있었다(11-15)
    final wd = widget.weekdays ?? '';
    if (_date != null && wd.trim().isNotEmpty && !_isLong) {
      for (
        var i = 0; i < 7 && !wd.contains(_weekdays[_date!.weekday - 1]); i++
      ) {
        _date = _date!.add(const Duration(days: 1));
      }
    }

    if (_isLong) {
      for (var i = 1; i <= 7; i++) {
        if (wd.contains('$i') || wd.contains(_weekdays[i - 1]))
          _scheduleDays.add(i);
      }
      if (_scheduleDays.isEmpty && _date != null)
        _scheduleDays.add(_date!.weekday);
      if (const ['시급', '일급', '주급', '월급', '협의'].contains(widget.payType)) {
        _schedulePayType = widget.payType!;
      }
      if (_schedulePayType != '협의' && (widget.defaultWage ?? 0) > 0) {
        _wageCtrl.text = NumberFormat('#,###').format(widget.defaultWage);
      }
      return;
    }

    // 급여: 공고 단위 그대로(시급은 시급, 일급은 일급). 예전엔 일급을 시급으로 바꿔 보내
    // 일급 16만 원이 '총 2만 원'으로 저장됐다(12-16 바텀시트 검사)
    final pay = widget.defaultWage ?? 0;
    final type = widget.payType ?? '시급';
    if (pay > 0 && (type == '시급' || type == '일급')) {
      _wageCtrl.text = NumberFormat('#,###').format(pay);
    }
    if (_attach) _loadProfile();
  }

  // 사업자등록증 → 상호·사업자번호·대표자·주소. 등록한 서류가 있으면 그걸, 없거나 못 읽으면 사진을 받는다
  Future<void> _scanCertificate() async {
    if (!await ensureAiConsent(context) || !mounted) return; // 서류 읽기도 외부 AI(12-08)
    setState(() {
      _scanning = true;
      _error = null;
    });
    try {
      Map<String, dynamic>? d;
      if (_hasCertificate) {
        try {
          d = await ContractService.scanCertificate();
        } catch (_) {}
      }
      if (d == null) {
        final x = await ImagePicker().pickImage(
          source: ImageSource.camera, imageQuality: 85, maxWidth: 2000,
        );
        if (x == null) return;
        final bytes = await x.readAsBytes();
        d = await ContractService.scanCertificate(
          imageBase64: base64Encode(bytes), mime: 'image/jpeg',
        );
      }
      if (!mounted) return;
      setState(() {
        if (d!['bizName'] != null) _bizName.text = d['bizName'].toString();
        if (d['bizNumber'] != null) _biz.text = d['bizNumber'].toString();
        if (d['repName'] != null) _rep.text = d['repName'].toString();
        if (d['bizAddress'] != null) _addr.text = d['bizAddress'].toString();
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _loadProfile() async {
    try {
      final p = await ContractService.profile();
      final m = p.profile;
      _hasCertificate = p.hasCertificate;
      _bizName.text = m['bizName']?.toString() ?? '';
      _rep.text = m['repName']?.toString() ?? '';
      _biz.text = m['bizNumber']?.toString() ?? '';
      _addr.text = m['bizAddress']?.toString() ?? '';
      final pdOk = _readPayDay(m['payDay']?.toString() ?? '');
      final pm = m['payMethod']?.toString() ?? '';
      if (pm == '현금' || pm == '계좌이체') _payMethod = pm;
      // 처음이거나 지급일이 고를 수 있는 값이 아니면 펼쳐서 확인받는다
      _profileEditing = !p.complete || !pdOk;
    } catch (_) {}
    if (mounted) setState(() => _profileLoaded = true);
  }

  @override
  void dispose() {
    _wageCtrl.dispose();
    _bizName.dispose();
    _rep.dispose();
    _biz.dispose();
    _addr.dispose();
    _dutyCtrl.dispose();
    super.dispose();
  }

  bool get _attach => widget.attachConfirmId != null;

  bool get _isLong => !_attach && (widget.jobType == 'long' ||
      (widget.jobType == null && (widget.weekdays?.trim().isNotEmpty ?? false)));
  bool get _firstDayMatches =>
      _date != null && _scheduleDays.contains(_date!.weekday);

  bool get _isWeekdaysJob =>
      widget.weekdays != null && widget.weekdays!.trim().isNotEmpty;

  // 서버가 형식까지 검사한다(대표자 숫자 금지·사업자번호 10자리·주소). 여기선 빈 칸만 막는다
  bool get _profileReady =>
      _bizName.text.trim().isNotEmpty &&
      _rep.text.trim().isNotEmpty &&
      _biz.text.replaceAll(RegExp(r'\D'), '').length == 10 &&
      _addr.text.trim().isNotEmpty;

  // 계약서 붙이기는 서버가 약속 값으로 만든다 — 숨긴 칸(장소·급여)은 보지 않는다. 날짜·시간은 미리보기에 쓴다
  bool get _sameTime => _startTime != null && _startTime == _endTime;

  bool get _canSubmit => !_sameTime && (_attach
      ? _date != null && _startTime != null && _endTime != null && _profileLoaded && _profileReady
      : _date != null &&
      _startTime != null &&
      _endTime != null &&
      (_isLong
                ? _scheduleDays.isNotEmpty &&
                      _firstDayMatches &&
                      (_schedulePayType == '협의' || (_wage ?? 0) > 0)
                : _wageCtrl.text.trim().isNotEmpty));

  // 밤샘 근무(종료 < 시작)는 다음 날 종료로 계산
  double? get _estimatedHours {
    if (_startTime == null || _endTime == null || _sameTime) return null;
    var diff = (_endTime!.hour * 60 + _endTime!.minute) -
        (_startTime!.hour * 60 + _startTime!.minute);
    if (diff < 0) diff += 24 * 60;
    return diff / 60.0;
  }

  // 계약서와 같은 기준: 고른 휴게시간, 없으면 법정 최소
  int _breakFor(double spanH) => _breakMinutes ?? legalBreakMinutes((spanH * 60).round());
  double _workHours(double spanH) => ((spanH * 60).round() - _breakFor(spanH)) / 60.0;

  int? get _wage => int.tryParse(_wageCtrl.text.replaceAll(',', ''));
  /// 단기 일급 공고 — 금액 칸이 하루 금액이다
  bool get _daily => !_isLong && widget.payType == '일급';

  static String _hm(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:00';
  String? get _location => widget.jobLocation?.trim();
  Map<String, dynamic> get _contractTerms => {
        if (_dutyCtrl.text.trim().isNotEmpty) 'contractDuty': _dutyCtrl.text.trim(),
        if (_breakMinutes != null) 'contractBreakMinutes': _breakMinutes,
      };

  Future<void> _saveProfileIfEditing() async {
    if (!_contractOn || !_profileEditing) return;
    await ContractService.saveProfile({
      'bizName': _bizName.text.trim(),
      'repName': _rep.text.trim(),
      'bizNumber': _biz.text.trim(),
      'bizAddress': _addr.text.trim(),
      'payDay': _payDay,
      'payMethod': _payMethod,
    });
  }

  // 보내기 전에 실제 계약서를 본다 — 서버가 제안과 같은 규칙으로 만든다(저장·서명 없음)
  Future<void> _preview() async {
    if (!_canSubmit) return;
    setState(() {
      _previewing = true;
      _error = null;
    });
    try {
      await _saveProfileIfEditing();
      final r = await ContractService.preview({
        'jobId': widget.jobId,
        'workerId': widget.workerId,
        'workDate': DateFormat('yyyy-MM-dd').format(_date!),
        'startTime': _hm(_startTime!),
        'endTime': _hm(_endTime!),
        // 계약서 붙이기는 확정된 약속 금액·단위 그대로 — 급여 칸이 숨어 있어 월급·주급이 0원·시급으로 갔다(12-16 출시 전 검사)
        'hourlyWage': _attach ? (widget.defaultWage ?? 0) : (_wage ?? 0),
        'payType': _attach ? (widget.payType ?? '시급') : (_daily ? '일급' : '시급'),
        'location': _location,
        ..._contractTerms,
      });
      if (!mounted) return;
      setState(() {
        _previewing = false;
        if (_dutyCtrl.text.trim().isEmpty) _dutyCtrl.text = r['duty']?.toString() ?? '';
        _minBreak = (r['minBreakMinutes'] as num?)?.toInt();
        _breakMinutes ??= (r['breakMinutes'] as num?)?.toInt();
        if (_profileEditing) _profileEditing = false; // 저장됐다
      });
      await showContractPreview(context, r['html'].toString());
    } catch (e) {
      if (mounted) {
        setState(() {
          _previewing = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _send(String? impUid) async {
    if (_attach) {
      await ContractService.attach(
        widget.attachConfirmId!, terms: _contractTerms, identityImpUid: impUid,
      );
      return;
    }
    await WorkConfirmationService.propose(
      chatRoomId: widget.chatRoomId,
      jobId: widget.jobId,
      workerId: widget.workerId,
      workDate: DateFormat('yyyy-MM-dd').format(_date!),
      workDates: _multi ? [for (final d in _allDates) DateFormat('yyyy-MM-dd').format(d)] : null,
      startTime: _hm(_startTime!),
      endTime: _hm(_endTime!),
      hourlyWage: !_isLong || _schedulePayType == '시급' ? _wage : null,
      payType: _daily ? '일급' : '시급',
      schedule: _isLong
          ? {
              'weekdays': (_scheduleDays.toList()..sort()),
              'pay_type': _schedulePayType,
              if (_schedulePayType != '협의') 'pay': _wage,
            }
          : null,
      location: _location,
    );
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _saveProfileIfEditing();
      // 사장님 서명 본인인증은 첫 계약만(묶음 2a) — 먼저 인증 없이 보내고, 서버가 NEED_IDENTITY면 인증 뒤 다시
      try {
        await _send(null);
      } on WorkConfirmationException catch (e) {
        if (e.code != 'NEED_IDENTITY' || !mounted) rethrow;
        final impUid = await verifyIdentityForSigning(context);
        if (impUid == null) throw Exception('처음 계약서를 보낼 때는 본인인증을 마쳐야 해요.');
        await _send(impUid);
      }
      if (mounted) {
        widget.onPropose({'success': true});
        Navigator.pop(context);
      }
    } catch (e) {
      // 스낵바는 시트 뒤에 가려져 안 보였다 — 시트 안에 보여준다
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString().replaceFirst('Exception: ', '');
          // 사업주 정보가 형식에 안 맞으면 그 칸들을 펼쳐서 고치게 한다
          if (e is WorkConfirmationException && e.code == 'NEED_CONTRACT_PROFILE') _profileEditing = true;
        });
      }
    }
  }

  String _payPreview(double hours, int wage) => _daily
      ? dailyPayText(workHours: _workHours(hours), breakMinutes: _breakFor(hours), daily: wage, days: _allDates.length)
      : proposalPayText(workHours: _workHours(hours), breakMinutes: _breakFor(hours), wage: wage, days: _allDates.length);

  /// 보낼 조건 확인 — 누구에게 어느 날을 보내는지 한 번 더(12-25 시안). 창을 겹치지 않고 같은 시트에서 바뀐다
  Widget _reviewSheet() {
    final name = (widget.workerName ?? '').trim();
    final hours = _estimatedHours, wage = _wage;
    Widget row(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: MediaQuery.textScalerOf(context).scale(76), child: Text(k, style: AppTextStyles.body2)),
          Expanded(
            child: Text(v, style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w600, height: 1.5)),
          ),
        ],
      ),
    );
    final amount = NumberFormat('#,###').format(wage ?? 0);
    return AppSheetFrame(
      title: '${name.isEmpty ? '알바생' : '$name님'}에게 보낼까요?',
      subtitle: _isLong ? '알바생이 [할게요]를 누르면 근무표에 들어가요.' : '수락한 날짜만 근무표에 들어가요.',
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppPrimaryButton(
            loading: _loading,
            onPressed: _canSubmit ? _submit : null,
            label: _isLong ? '제안 보내기' : '${_allDates.length}일 제안 보내기',
          ),
          AppTextLink('조건 수정하기', onPressed: _loading ? null : () => setState(() { _review = false; _error = null; })),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: AppColors.bgMuted, borderRadius: BorderRadius.circular(AppRadius.md)),
            child: Column(
              children: [
                row(_isLong ? '첫 근무' : '날짜', [for (final d in _allDates) DateFormat('M월 d일(E)', 'ko_KR').format(d)].join('\n')),
                if (_isLong) row('요일', (_scheduleDays.toList()..sort()).map((i) => _weekdays[i - 1]).join('·')),
                row('시간', '${_hm(_startTime!).substring(0, 5)} ~ ${_hm(_endTime!).substring(0, 5)}'),
                row(_isLong ? _schedulePayType : _daily ? '일급' : '시급', _isLong && _schedulePayType == '협의' ? '협의' : '$amount원'),
                if (!_isLong && hours != null && wage != null) row('기본급 참고', '${_payPreview(hours, wage)}\n수당과 공제 전'),
                if ((_location ?? '').isNotEmpty) row('모이는 곳', _location!),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(keepWords('근무만 제안해요. 계약서는 수락한 뒤 따로 보낼 수 있어요.'), style: AppTextStyles.body2),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: AppTextStyles.body2.copyWith(color: AppColors.error)),
          ],
        ],
      ),
    );
  }

  Widget _postingDayRows() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final d in {..._postingDays, ..._allDates}.toList()..sort())
        CheckboxListTile(
          value: _allDates.contains(d),
          enabled: _taken(d) == null && (_allDates.contains(d) || _allDates.length < maxProposalDays),
          onChanged: _taken(d) != null || (!_allDates.contains(d) && _allDates.length >= maxProposalDays)
              ? null
              : (on) => setState(() => _setDates(on == true ? [..._allDates, d] : _allDates.where((x) => x != d))),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          activeColor: AppColors.primaryDark,
          title: Text(
            DateFormat('M월 d일(E)', 'ko_KR').format(d),
            style: AppTextStyles.body1.copyWith(color: _taken(d) == null ? AppColors.textPrimary : AppColors.textTertiary, fontWeight: FontWeight.w600),
          ),
          secondary: _taken(d) == null ? null : Text(_taken(d)!, style: AppTextStyles.body2),
        ),
      if (widget.postingDays case final days?)
        Text(keepWords(_postingDays.isEmpty
            ? '공고에 남은 근무일이 없어요.'
            : '${days.ruleLabel} · 한 번에 최대 $maxProposalDays일까지 제안할 수 있어요.'), style: AppTextStyles.caption)
      else
        Text(keepWords('공고에 올린 날짜예요. 지원자가 가능한 날인지 먼저 확인해 주세요.'), style: AppTextStyles.caption),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (_review) return _reviewSheet();
    final hours = _estimatedHours;
    final wage = _wage;
    // 일급은 쉬는 시간 뺀 시간으로 나눠 최저시급과 비교
    final perHour = wage == null || wage <= 0
        ? null
        : _daily
        ? (hours == null || _workHours(hours) <= 0 ? null : wage / _workHours(hours))
        : (!_isLong || _schedulePayType == '시급') ? wage.toDouble() : null;
    final lowWage = perHour != null && perHour < minWageOn(_date);

    String fmt(TimeOfDay t) =>
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

    Future<void> pickTime(bool start) async {
      final t = await pickTimeSheet(
        context,
        initial: (start ? _startTime : _endTime) ??
            TimeOfDay(hour: start ? 9 : 18, minute: 0),
        title: start ? '시작 시간' : '종료 시간',
      );
      if (t != null) setState(() => start ? _startTime = t : _endTime = t);
    }

    // 공용 시트 틀(제목 · 회색 한 줄 · 본문 스크롤 · 아래 [보내기] 고정, 12-06 대표 '바텀시트 실망')
    return AppSheetFrame(
      title: _attach ? '근로계약서 보내기' : '근무 제안',
      subtitle: _attach
          ? '알바생이 휴대폰으로 서명해요.'
          : _isLong
          ? '첫 근무일과 매주 일하는 요일을 확인해 주세요.'
          : _isWeekdaysJob
          ? '${widget.weekdays!.replaceAll(',', '·')} 공고예요 · 첫 출근 날짜를 골라 주세요'
          : '알바생이 [할게요]를 누르면 채용이 확정돼요.',
      bottom: AppPrimaryButton(
        loading: _loading,
        onPressed: !_canSubmit
            ? null
            : _attach
            ? _submit
            : () { FocusScope.of(context).unfocus(); setState(() { _review = true; _error = null; }); },
        // 계약서가 같이 간다는 걸 버튼에서 보이게(#576 — 30일 계약서 보낸 사장님 1명)
        label: _attach
            ? '계약서 보내기'
            : _date == null && !_isLong
            ? '날짜를 골라 주세요'
            : '보낼 조건 확인',
      ),
      body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),

            if (!_attach) ...[
            _FieldLabel('근무 날짜'),
            const SizedBox(height: 6),
            if (_postingDays.isNotEmpty || widget.postingDays != null) _postingDayRows() else _Tile(
              text: _date == null
                  ? '날짜를 선택하세요'
                  : DateFormat('M월 d일(E)', 'ko_KR').format(_date!),
              isEmpty: _date == null,
              icon: Icons.calendar_today_rounded,
              onTap: () async {
                final now = DateTime.now();
                final d = await pickDateSheet(
                  context,
                  initial: _date ?? now.add(const Duration(days: 1)),
                  firstDate: DateTime(now.year, now.month, now.day),
                  lastDate: now.add(const Duration(days: 60)),
                  title: '근무 날짜',
                );
                if (d != null) setState(() { _date = d;
                    if (_isLong && _scheduleDays.isEmpty)
                      _scheduleDays.add(d.weekday);
                  });
              },
            ),
            if (!_isLong && widget.postingDays == null) _moreDatesRow(),
            if (_isLong) ...[
              const SizedBox(height: 16),
              const _FieldLabel('일하는 요일'),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 1; i <= 7; i++)
                    FilterChip(
                      label: Text(_weekdays[i - 1]),
                      selected: _scheduleDays.contains(i),
                      onSelected: (selected) => setState(() {
                        if (selected) {
                          _scheduleDays.add(i);
                        } else {
                          _scheduleDays.remove(i);
                        }
                      }),
                    ),
                ],
              ),
              if (_date != null && !_firstDayMatches)
                Text(
                  '첫 근무일의 요일을 선택해 주세요.',
                  style: AppTextStyles.caption.copyWith(color: AppColors.error),
                ),
            ],
            const SizedBox(height: 16),

            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _FieldLabel('시작'),
                      const SizedBox(height: 6),
                      _Tile(
                        text: _startTime == null ? '시작 시간' : fmt(_startTime!),
                        isEmpty: _startTime == null,
                        icon: Icons.access_time_rounded,
                        onTap: () => pickTime(true),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _FieldLabel('종료'),
                      const SizedBox(height: 6),
                      _Tile(
                        text: _endTime == null ? '종료 시간' : fmt(_endTime!),
                        isEmpty: _endTime == null,
                        icon: Icons.access_time_rounded,
                        onTap: () => pickTime(false),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_sameTime)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '시작과 종료가 같아요. 시간을 다시 선택해 주세요.',
                  style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary),
                ),
              ),
            const SizedBox(height: 16),

            if (_isLong) ...[
              const _FieldLabel('급여 형태'),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final type in const ['시급', '일급', '주급', '월급', '협의'])
                    ChoiceChip(
                      label: Text(type),
                      selected: _schedulePayType == type,
                      // 단위를 바꾸면 금액도 새로 받는다 — 월급 250만 원이 시급으로 남았다(12-16)
                      onSelected: (_) => setState(() {
                        if (type != _schedulePayType) _wageCtrl.clear();
                        _schedulePayType = type;
                      }),
                    ),
                ],
              ),
              if (_schedulePayType != '시급') ...[
                const SizedBox(height: 6),
                const Text(
                  '시급이 아닌 급여는 출퇴근 시간만 기록해요(인건비 계산은 시급제만). 매주 이 요일에 근무가 자동으로 잡혀요. 쉬는 날은 그날만 빼면 돼요.',
                  style: AppTextStyles.caption,
                ),
              ],
              const SizedBox(height: 16),
            ],
            if (!_isLong || _schedulePayType != '협의') ...[
              _FieldLabel(_isLong ? '금액' : _daily ? '일급' : '시급'),
            const SizedBox(height: 6),
            TextField(
              controller: _wageCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: const [
                  CommaNumberInputFormatter(),
                ], // 금액은 쉼표 — '13750'으로 보였다(11-15)
              decoration: _inputDeco(
                  _isLong ? '금액을 입력하세요' : _daily ? '하루 금액을 입력하세요' : '시급을 입력하세요', suffix: '원',
                ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 6),
            if (lowWage)
              Text(
                '최저시급(${NumberFormat('#,###').format(minWageOn(_date))}원)보다 낮아요',
                style: AppTextStyles.caption.copyWith(color: AppColors.error),
              ),
            if (!_isLong && hours != null && wage != null && wage > 0) ...[
              const SizedBox(height: 2),
              Text(
                _payPreview(hours, wage),
                style: AppTextStyles.body2.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            ],
          ],

          // 계약서 보내기(확정 뒤 카드에서 열 때만)
            if (_contractOn) ...[
              const SizedBox(height: 10),
              if (!_profileLoaded)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: SizedBox(
                        width: 18, height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  ),
                )
              else if (!_profileEditing)
                _profileSummary()
              else
                _profileForm(),
              const SizedBox(height: 12),
              _FieldLabel('업무 내용'),
              const SizedBox(height: 6),
              TextField(
                controller: _dutyCtrl,
                maxLength: 100,
                decoration: _inputDeco(
                '비우면 공고 분야·제목으로 들어가요',
              ).copyWith(counterText: ''),
              ),
              const SizedBox(height: 12),
              _FieldLabel(
              _minBreak == null ? '휴게시간' : '휴게시간 (법정 최소 $_minBreak분)',
            ),
              const SizedBox(height: 6),
              _Choices(
                options: const ['자동', '30분', '60분', '90분'],
                value: _breakMinutes == null ? '자동' : '$_breakMinutes분',
                onChanged: (o) => setState(
                () => _breakMinutes = o == '자동' ? null : int.parse(o.replaceAll('분', '')),
              ),
              ),
              const SizedBox(height: 4),
              const Text(
              '자동은 공고의 휴게시간, 없으면 법정 최소(4시간 근무 30분·8시간 근무 60분)예요.',
                  style: AppTextStyles.caption,
            ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _canSubmit && !_previewing && !_loading ? _preview : null,
                  icon: _previewing
                      ? const SizedBox(
                        width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2),
                      )
                      : const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('계약서 미리보기'),
                ),
              ),
            ],

            // 오류는 버튼 바로 위 빨간 글자 한 줄(상자 없이)
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
              _error!, style: AppTextStyles.body2.copyWith(color: AppColors.error),
            ),
            ],
          ],
        ),
    );
  }

  // 여러 날 제안: 더 고른 날 칩(빼기) + [다른 날도 추가](최대 14일). 하루면 버튼만
  Widget _moreDatesRow() {
    if (_date == null && _postingDays.isEmpty) return const SizedBox.shrink();
    final extra = _postingDays.isNotEmpty ? const <DateTime>[] : _allDates.where((d) => d != _date).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final d in extra)
            InputChip(
              label: Text(DateFormat('M/d(E)', 'ko_KR').format(d)),
              onDeleted: () => setState(() => _moreDates.remove(d)),
              deleteButtonTooltipMessage: '빼기',
            ),
          // 작은 글자 링크 하나 — 누르기 전엔 칸이 없다(12-06 대표)
          if (_allDates.length < maxProposalDays)
            AppTextLink(
              _postingDays.isNotEmpty ? '공고에 없는 날 고르기' : extra.isEmpty ? '다른 날도 함께 보내기' : '날짜 더하기 (${_allDates.length}/$maxProposalDays)',
              gray: true,
              onPressed: () async {
                final now = DateTime.now();
                final days = await pickDatesSheet(
                  context,
                  initial: _allDates,
                  max: maxProposalDays,
                  firstDate: DateTime(now.year, now.month, now.day),
                  lastDate: now.add(const Duration(days: 60)),
                  title: '함께 제안할 날',
                );
                if (days == null || days.isEmpty) return;
                setState(() => _setDates(days.where((d) => _taken(d) == null)));
              },
            ),
        ],
      ),
    );
  }

  Widget _profileSummary() => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        decoration: BoxDecoration(
          color: AppColors.bgMuted,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                '${_bizName.text} · 대표 ${_rep.text} · ${_biz.text}',
                      style: AppTextStyles.body2.copyWith(
                  color: AppColors.textPrimary,
                ),
              ),
                  const SizedBox(height: 2),
                  Text(
                '$_payDay 지급 · $_payMethod · ${_addr.text}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption,
              ),
                ],
              ),
            ),
            AppTextLink(
              '수정',
              onPressed: () => setState(() => _profileEditing = true),
            ),
          ],
        ),
      );

  Widget _profileForm() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
        '계약서에 들어갈 사업장 정보예요. 한 번 저장하면 다음부터 자동으로 채워져요.',
              style: AppTextStyles.caption,
      ),
          const SizedBox(height: 8),
          // 사업자등록증을 AI가 읽어 채운다 — 사업자번호는 검증번호까지 맞을 때만. 다르면 아래에서 직접 고친다
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _scanning ? null : _scanCertificate,
              icon: _scanning
                  ? const SizedBox(
                  width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2),
                )
                  : const Icon(Icons.document_scanner_outlined, size: 18),
              label: Text(_hasCertificate ? '등록한 사업자등록증으로 채우기' : '사업자등록증 찍어서 채우기'),
            ),
          ),
          const SizedBox(height: 12),
          _FieldLabel('상호 (사업자등록증 기준)'),
          const SizedBox(height: 6),
          TextField(
            controller: _bizName,
            decoration: _inputDeco('사업자등록증의 상호 — 앱 가게 이름과 달라도 돼요'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          _FieldLabel('대표자 이름'),
          const SizedBox(height: 6),
          TextField(
            controller: _rep,
            decoration: _inputDeco('사업자등록증의 대표자 실명'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          _FieldLabel('사업자등록번호'),
          const SizedBox(height: 6),
          TextField(
            controller: _biz,
            keyboardType: TextInputType.number,
            decoration: _inputDeco('숫자 10자리'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          _FieldLabel('사업장 주소'),
          const SizedBox(height: 6),
          TextField(
            controller: _addr,
            decoration: _inputDeco('도로명·지번까지 (예: 인천 연수구 송도동 1)'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          _FieldLabel('급여 지급일'),
          const SizedBox(height: 6),
          _Choices(
            options: _payModes,
            value: _payMode,
            onChanged: (v) => setState(() => _payMode = v),
          ),
          if (_payMode == '매주') ...[
            const SizedBox(height: 8),
            _Choices(
          options: _weekdays, value: _payWeekday, onChanged: (v) => setState(() => _payWeekday = v),
        ),
          ],
          if (_payMode == '매월') ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                color: AppColors.bgMuted, borderRadius: BorderRadius.circular(AppRadius.md),
              ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _payMonthDay,
                      items: [
                        for (var d = 1; d <= 31; d++) DropdownMenuItem(value: '$d', child: Text('$d일')),
                        const DropdownMenuItem(value: '말일', child: Text('말일')),
                      ],
                      onChanged: (v) => setState(() => _payMonthDay = v ?? _payMonthDay),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Text('에 지급', style: AppTextStyles.body2),
              ],
            ),
          ],
          const SizedBox(height: 4),
          Text('계약서에 "$_payDay 지급"으로 들어가요', style: AppTextStyles.caption),
          const SizedBox(height: 12),
          _FieldLabel('지급 방법'),
          const SizedBox(height: 6),
          _Choices(
            options: const ['계좌이체', '현금'],
            value: _payMethod,
            onChanged: (v) => setState(() => _payMethod = v),
          ),
        ],
      );
}


InputDecoration _inputDeco(String hint, {String? suffix}) => InputDecoration(
      hintText: hint,
      suffixText: suffix,
      filled: true,
      fillColor: AppColors.bgMuted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
    );

/// 고르는 칸 — 선택된 것만 파랑(선택 표시)
class _Choices extends StatelessWidget {
  final List<String> options;
  final String value;
  final ValueChanged<String> onChanged;
  const _Choices({
    required this.options, required this.value, required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Row(
        children: [
          for (final o in options) ...[
            Expanded(
              child: Material(
                color: o == value ? AppColors.primaryLight : AppColors.bgMuted,
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  onTap: () => onChanged(o),
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(
                        color: o == value ? AppColors.primary : Colors.transparent,
                      ),
                    ),
                    child: Text(
                      o,
                      style: AppTextStyles.body2.copyWith(
                        color: o == value ? AppColors.primary : AppColors.textSecondary,
                        fontWeight: o == value ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (o != options.last) const SizedBox(width: 8),
          ],
        ],
      );
}

class _ContractNotice extends StatelessWidget {
  final VoidCallback onView;
  final String text;
  const _ContractNotice({
    required this.onView,
    this.text = '수락하면 본인인증 후 위 조건의 근로계약서에 전자서명돼요. 서명한 계약서는 언제든 다시 볼 수 있어요.',
  });

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        decoration: BoxDecoration(
          color: AppColors.bgMuted,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            const Icon(
          Icons.description_outlined, size: 18, color: AppColors.textSecondary,
        ),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: AppTextStyles.caption)),
            AppTextLink('계약서 보기', onPressed: onView),
          ],
        ),
      );
}

class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: AppFontSize.body2,
      fontWeight: FontWeight.w600,
      color: AppColors.textSecondary,
    ),
  );
}

/// 값 칸은 채워도 회색 그대로 — 채우면 파랑+테두리+체크로 바뀌던 것이 화면을 파랗게 만들었다(값 칸 규칙)
class _Tile extends StatelessWidget {
  final String text;
  final bool isEmpty;
  final IconData icon;
  final VoidCallback onTap;
  const _Tile({
    required this.text,
    required this.isEmpty,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.bgMuted,
    borderRadius: BorderRadius.circular(AppRadius.md),
    child: InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 16, color: AppColors.textSecondary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.body2.copyWith(
                  fontWeight: isEmpty ? FontWeight.w400 : FontWeight.w600,
                  color: isEmpty ? AppColors.textTertiary : AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// ── 여러 날 제안(묶음 2b) ────────────────────────────────────
/// 같은 group_id 근무 약속을 카드 하나로. 시간·급여·장소는 모든 날 같다.
/// 알바생은 날짜마다 [어려워요]/[할게요] + [모두 할게요]. 답한 날을 누르면 그날 근무 약속 카드(출근 확인·계약서·노쇼)를 시트로 연다.
class WorkConfirmationGroupCard extends StatelessWidget {
  final List<WorkConfirmation> items; // 날짜순
  final String userType;
  final void Function(WorkConfirmation c)? onAccept;
  final void Function(WorkConfirmation c)? onReject;
  final void Function(List<WorkConfirmation> open)? onAcceptAll;
  final bool checkedIn;
  /// 그날 하나의 전체 카드 — 시트 안에 그린다. 눌러서 무언가 하면 시트를 닫는다
  final Widget Function(WorkConfirmation c, VoidCallback closeSheet) cardFor;

  const WorkConfirmationGroupCard({
    super.key,
    required this.items,
    required this.userType,
    required this.cardFor,
    this.onAccept,
    this.onReject,
    this.onAcceptAll,
    this.checkedIn = false,
  });

  static bool _open(WorkConfirmation c) => c.status == 'proposed' && !c.isExpiredProposal;

  void _openDay(BuildContext context, WorkConfirmation c) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => AppSheetFrame(
      title: DateFormat(
            'M월 d일(E)', 'ko_KR',
          ).format(DateTime.parse(c.workDate.split('T').first)),
      bodyPadding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
      // 위에 계약서 시트가 떠 있을 때도 이 시트만 닫는다(그 시트는 스스로 닫힌다)
      body: cardFor(c, () {
        final r = ModalRoute.of(ctx);
        if (r == null || !r.isActive) return;
        r.isCurrent ? Navigator.pop(ctx) : Navigator.of(ctx).removeRoute(r);
      }),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final first = items.first;
    final open = items.where(_open).toList();
    final worker = userType == 'worker';

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // 한 날 제안 카드와 같이 놀란 일주이(12-07 퍼널 — 여러 날 묶음엔 없었다)
              if (worker && open.isNotEmpty) ...[
                const Iljui(size: 30, mood: IljuiMood.surprised, motion: IljuiMotion.pop),
                const SizedBox(width: 8),
              ],
              Text(
                '${worker && open.isNotEmpty ? '근무 제안' : '근무'} · ${items.length}일',
                style: AppTextStyles.body1.copyWith(
                  fontWeight: FontWeight.w700, color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _Row(
            icon: Icons.access_time_rounded,
            label: '시간',
            value: '${first.startTime.substring(0, 5)} ~ ${first.endTime.substring(0, 5)}',
          ),
          const SizedBox(height: 8),
          _Row(
            icon: Icons.payments_rounded,
            label: first.payUnit,
            value: '${NumberFormat('#,###').format(first.hourlyWage)}원',
          ),
          if ((first.location ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            _Row(
              icon: Icons.location_on_rounded, label: '위치', value: first.location!,
            ),
          ],
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.bgMuted),
          for (final c in items) ...[
            InkWell(
              onTap: _open(c) && worker ? null : () => _openDay(context, c),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            DateFormat('M월 d일(E)', 'ko_KR').format(DateTime.parse(c.workDate.split('T').first)),
                            style: AppTextStyles.body2.copyWith(fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                          ),
                          Text(
                            workPlainLabel(c, worker: worker, arrived: isArrived(c, checkedIn: checkedIn)),
                            style: AppTextStyles.body2,
                          ),
                        ],
                      ),
                    ),
                    if (!worker || !_open(c)) const Icon(Icons.chevron_right_rounded, color: AppColors.textTertiary),
                  ],
                ),
              ),
            ),
            // 어느 날에 답하는지 버튼에 쓴다 — 작은 화면에서도 안 잘리게 날짜 아래 한 줄
            if (worker && _open(c))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(child: AppGrayButton(label: '어려워요', height: 48, onPressed: onReject == null ? null : () => onReject!(c))),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: AppPrimaryButton(
                        label: '${shortDay(c.workDate)} 할게요', height: 48,
                        onPressed: onAccept == null ? null : () => onAccept!(c),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (worker && open.isNotEmpty) ...[
            if (open.length > 1 && onAcceptAll != null) ...[
              const SizedBox(height: 12),
              AppGrayButton(
                label: '모두 할게요 (${open.length}일)', height: 48, onPressed: () => onAcceptAll!(open),
              ),
            ],
            const SizedBox(height: 8),
            const Text(
              '날짜마다 답할 수 있어요. 수락 전에 [어려워요]를 눌러도 감점은 없어요.', style: AppTextStyles.caption,
            ),
          ] else if (!worker && open.isNotEmpty) ...[
            const SizedBox(height: 4),
            const Text(
              '알바생이 날짜마다 답해요. 날짜를 누르면 자세히 볼 수 있어요.', style: AppTextStyles.caption,
            ),
          ],
        ],
      ),
    );
  }
}
