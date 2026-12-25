import 'package:flutter/material.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/data/models/job.dart';
import 'package:iljujob/presentation/screens/client_screen/applicant_management_screen.dart' show JobApplicantGroup;
import 'package:iljujob/utils/work_days.dart';
import 'package:iljujob/widget/app_ui.dart';

/// 사장님 홈 맨 위 '지금 할 일' 하나
class OwnerTask {
  final String? when, sub;
  final String title, action;
  final bool urgent;
  final VoidCallback onTap;
  const OwnerTask({this.when, this.urgent = false, required this.title, this.sub, required this.action, required this.onTap});
}

DateTime _kst(DateTime t) => t.toUtc().add(const Duration(hours: 9));
DateTime _day(DateTime t) => DateTime.utc(t.year, t.month, t.day);

/// 근무 시작이 지났는데 출근 기록이 없는 사람(서버 기준: 시작 10분 뒤부터). 결근이라는 뜻이 아니다
List<Map> missingAttendance(Map? attendance) => [
  for (final t in attendance?['todos'] as List? ?? const [])
    if (t is Map && t['kind'] == 'not_in') t,
];

int? minutesLate(Map todo, {DateTime? now}) {
  final start = DateTime.tryParse('${todo['work_ymd']}T${todo['start_time']}:00+09:00');
  if (start == null) return null;
  final m = (now ?? DateTime.now()).difference(start).inMinutes;
  return m < 0 ? null : m;
}

int todayWorkers(Map attendance) {
  final shifts = (attendance['shifts'] as List? ?? const []).whereType<Map>();
  return {for (final s in shifts) s['staff_id'] ?? s['worker_id'] ?? s['assignment_id']}.length;
}

String todayWorkLine(Map attendance) {
  final shifts = (attendance['shifts'] as List? ?? const []).whereType<Map>().toList();
  if (shifts.isEmpty) return '오늘 잡힌 근무가 없어요';
  final missing = missingAttendance(attendance).length;
  if (missing > 0) return '출근 미확인 $missing명';
  return shifts.every((s) => s['in_at'] != null) ? '모두 출근 기록이 있어요' : '출근 기록 ${shifts.where((s) => s['in_at'] != null).length}건';
}

/// 확정 인원 — 서버가 날짜별 인원(hiring_days)을 안 주는 옛 응답에서만. 날짜가 하루인 공고만 셀 수 있다.
int? confirmedSeats(Job job, List<JobApplicantGroup>? groups) {
  final start = job.startDate, end = job.endDate ?? job.startDate;
  if (groups == null || start == null || _day(_kst(start)) != _day(_kst(end!))) return null;
  final g = groups.where((g) => '${g.jobId}' == '${job.id}').firstOrNull;
  return g?.applicants.where((a) => const {'confirmed', 'completed'}.contains(a.stage)).length ?? 0;
}

/// 앞으로 남은 날의 인원. null = 서버가 날짜별 인원을 모른다
List<HiringDay>? upcomingHiring(Job job, {DateTime? now}) =>
    job.hiringDays?.where((d) => isUpcomingDay(d.date, now: now == null ? null : _kst(now))).toList();

/// 여러 날 공고 카드의 한 줄 — 가장 가까운 부족한 날 먼저
String hiringSummary(List<HiringDay> days) {
  final short = days.where((d) => (d.remaining ?? 0) > 0).toList();
  if (short.isNotEmpty) {
    return '${shortDay(short.first.date)} ${short.first.remaining}명 부족${short.length > 1 ? ' · 외 ${short.length - 1}일도 부족' : ''}';
  }
  return days.every((d) => d.needed != null) ? '모든 날 인원이 찼어요' : '날짜별 확정·답변 대기 보기';
}

String? seatLine(Job job, List<JobApplicantGroup>? groups) {
  final days = job.hiringDays;
  if (days != null && days.length == 1) return hiringDayLine(days.single);
  final n = job.headcount ?? 0;
  if (n <= 0) return null;
  final done = confirmedSeats(job, groups);
  return done == null ? (job.headcountPerDay != null ? '하루 $n명 모집' : '모집 $n명') : '$n명 중 $done명 확정';
}

/// [day]는 서버가 준 날짜별 인원에서 찾았을 때만 — 그날 제안하지 않은 지원자로 바로 간다
typedef Vacancy = ({Job job, int need, int seats, int confirmed, int waiting, String dayLabel, String? day});

/// 오늘~모레 시작하는데 자리가 남은 공고 가운데 가장 빠른 것
Vacancy? nearestVacancy(Iterable<Job> live, List<JobApplicantGroup>? groups, {DateTime? now}) {
  final n = _kst(now ?? DateTime.now());
  Vacancy? best;
  DateTime? bestAt;
  for (final job in live) {
    final people = groups?.where((g) => '${g.jobId}' == '${job.id}').firstOrNull?.applicants ?? const [];
    final known = job.hiringDays;
    final seats = job.headcount ?? 0;
    final confirmed = known == null ? confirmedSeats(job, groups) : null;
    // (날짜, 필요, 확정, 서버 날짜)
    final open = <(DateTime, int, int, String?)>[
      if (known != null)
        for (final d in known)
          if ((d.remaining ?? 0) > 0) (DateTime.parse('${d.date}T00:00:00Z'), d.confirmed + d.remaining!, d.confirmed, d.date),
      if (known == null && seats > 0 && confirmed != null && confirmed < seats) (_day(_kst(job.startDate!)), seats, confirmed, null),
    ];
    for (final (day, need, done, ymd) in open) {
      final diff = day.difference(_day(n)).inDays;
      if (diff < 0 || diff > 2) continue;
      final hm = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(job.startTime);
      final at = day.add(Duration(hours: int.parse(hm?[1] ?? '23'), minutes: int.parse(hm?[2] ?? '59')));
      if (!at.isAfter(n) || (bestAt != null && !at.isBefore(bestAt))) continue;
      bestAt = at;
      best = (
        job: job,
        need: need - done,
        seats: need,
        confirmed: done,
        waiting: people.where((a) => ymd == null ? a.stage == 'pending' : a.canOfferOn(ymd)).length,
        dayLabel: '${const ['오늘', '내일', '모레'][diff]} ${day.month}/${day.day}(${'월화수목금토일'[day.weekday - 1]})',
        day: ymd,
      );
    }
  }
  return best;
}

String peopleCount(int n) =>
    n >= 1 && n <= 5 ? '${const ['한', '두', '세', '네', '다섯'][n - 1]} 명' : '$n명';

/// 할 일 하나 + 파란 버튼 하나. 할 일이 없으면 조용한 한 줄
class OwnerTaskCard extends StatelessWidget {
  final OwnerTask? task;
  const OwnerTaskCard(this.task, {super.key});

  @override
  Widget build(BuildContext context) {
    final t = task;
    if (t == null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.bgMuted, borderRadius: BorderRadius.circular(AppRadius.lg)),
        child: Row(
          children: [
            const Icon(Icons.check_rounded, size: 20, color: AppColors.textSecondary),
            const SizedBox(width: 8),
            Expanded(child: Text('지금 급한 일은 없어요', style: AppTextStyles.body1.copyWith(color: AppColors.textBody))),
          ],
        ),
      );
    }
    final tone = t.urgent ? AppColors.warningText : AppColors.textPrimary.withValues(alpha: 0.75);
    final roomy = MediaQuery.sizeOf(context).width >= 360 && MediaQuery.textScalerOf(context).scale(10) <= 11.5;
    return Container(
      key: const ValueKey('owner_home_top'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (t.when != null) ...[
                      Row(
                        children: [
                          Icon(t.urgent ? Icons.schedule_rounded : Icons.calendar_today_outlined, size: 16, color: tone),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(t.when!, style: AppTextStyles.body2.copyWith(color: tone, fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                    Text(keepWords(t.title), style: AppTextStyles.h1.copyWith(fontSize: AppFontSize.h2 + 2, height: 1.35)),
                    // 색 바탕 위 회색 금지(DESIGN) — 잉크 투명도로
                    if (t.sub != null) ...[
                      const SizedBox(height: 6),
                      Text(t.sub!, maxLines: 3, overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body2.copyWith(color: AppColors.textPrimary.withValues(alpha: 0.75))),
                    ],
                  ],
                ),
              ),
              // 급한 일 옆에 웃는 얼굴을 두지 않는다
              if (roomy && !t.urgent) ...[const SizedBox(width: 8), const Iljui(size: 72)],
            ],
          ),
          const SizedBox(height: 16),
          AppPrimaryButton(label: t.action, onPressed: t.onTap),
        ],
      ),
    );
  }
}

/// 아이콘 · 제목/설명 · 숫자 ›
class OwnerOverviewRow extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final String? count;
  final VoidCallback? onTap;
  final bool divider;
  const OwnerOverviewRow({super.key, required this.icon, required this.title, required this.sub, this.count, this.onTap, this.divider = false});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: divider ? const BoxDecoration(border: Border(top: BorderSide(color: AppColors.borderSub))) : null,
      child: Row(
        children: [
          Icon(icon, size: 24, color: AppColors.textSecondary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w600)),
                Text(sub, style: AppTextStyles.body2),
              ],
            ),
          ),
          if (count != null) ...[const SizedBox(width: 8), Text(count!, style: AppTextStyles.h3)],
          if (onTap != null) const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.textTertiary),
        ],
      ),
    ),
  );
}
