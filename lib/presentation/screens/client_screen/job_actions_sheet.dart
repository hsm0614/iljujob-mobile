import 'package:flutter/material.dart';

import '../../../config/app_theme.dart';
import '../../../data/models/job.dart';
import '../../../utils/pay_display.dart';
import '../../../widget/app_color_icons.dart';
import '../../../widget/app_ui.dart';
import 'instant_pass_flow.dart' show aboutRank;

/// 공고 관리 시트 — 토스형 (#719, 대표 12-02 시안 A).
/// 상태 뱃지·제목·급여 → 숫자 칸(본 사람·지원자·남은 기간) → 상태별 파란 버튼 하나 → 색 아이콘 줄 → 맨 아래 빨강 삭제.
/// 줄을 누르면 그 값을 `Navigator.pop`으로 돌려준다 — 무엇을 할지는 부르는 쪽(client_home_screen switch)이 정한다.
class JobActionsSheet extends StatelessWidget {
  final Job job;
  final bool reserved;
  /// 노출 기간이 남아 있는지(홈 카드와 같은 기준) — 뱃지·남은 기간만 쓴다
  final bool live;
  /// 예약 공고 공개 시각('12월 10일 22:00' · '3시간 5분 후')
  final String publishText;
  /// 상태별 주 행동 (이름, 돌려줄 값)
  final (String, String)? primary;
  /// AI 전화 면접이 열린 사장님(시범)이면 줄을 보인다(12-15)
  final bool phoneInterview;
  /// 주변 공고 중 내 순위 — 홈 카드의 노출 상자를 뺀 뒤 여기서 연다(12-16 홈 정리)
  final int? rank;

  const JobActionsSheet({
    super.key,
    required this.job,
    required this.reserved,
    required this.live,
    required this.publishText,
    required this.primary,
    this.phoneInterview = false,
    this.rank,
  });

  @override
  Widget build(BuildContext context) {
    final isClosed = job.status == 'closed';
    final shownClosed = isClosed || !live;
    final days = job.postingDays?.shortLabel ?? formatWorkDays(job.startDate, job.endDate, job.weekdays);
    final hours = job.workingHours.replaceAll('~', '').trim().isNotEmpty ? job.workingHours : null;
    final timeText = reserved ? '$publishText 공개' : (days ?? '');
    final tail = [if (reserved && days != null) days, if (hours != null) hours].join(' ');
    final payFull = formatJobPay(job.pay, job.payType, includeType: true);
    final payAmount = formatJobPay(job.pay, job.payType);
    final payPrefix = payFull.substring(0, payFull.length - payAmount.length);

    String? left;
    if (!shownClosed && job.expiresAt != null) {
      final d = job.expiresAt!.toUtc().difference(DateTime.now().toUtc());
      if (!d.isNegative) left = d.inDays > 0 ? '${d.inDays}일' : d.inHours > 0 ? '${d.inHours}시간' : '${d.inMinutes}분';
    }

    final (String, Color, Color) badge = shownClosed
        ? ('마감', AppColors.bgMuted, AppColors.textSecondary)
        : reserved
        ? ('예약', AppColors.warningLight, AppColors.warningDark)
        : ('모집 중', AppColors.primaryLight, AppColors.primary);

    void pop(String v) => Navigator.pop(context, v);

    Widget row(Widget icon, String label, String value, {Widget? trailing}) => InkWell(
      onTap: () => pop(value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(children: [
            icon,
            const SizedBox(width: 14),
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
            ),
            const SizedBox(width: 8),
            trailing ?? const Icon(Icons.chevron_right_rounded, size: 22, color: AppColors.textTertiary),
          ]),
        ),
      ),
    );
    const subBadge = _SubBadge();

    Widget stat(String label, String value) => Expanded(
      child: Column(children: [
        Text(label, style: const TextStyle(fontSize: AppFontSize.body2, color: AppColors.textSecondary)),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(fontSize: AppFontSize.titleLg, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
      ]),
    );

    return AppSheetFrame(
      bodyPadding: EdgeInsets.zero,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: badge.$2, borderRadius: BorderRadius.circular(AppRadius.xs)),
                  child: Text(badge.$1, style: TextStyle(fontSize: AppFontSize.meta, fontWeight: FontWeight.w700, color: badge.$3)),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(timeText, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: AppFontSize.button, color: AppColors.textSecondary)),
                ),
              ]),
              const SizedBox(height: 6),
              Text(job.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: AppFontSize.h2, fontWeight: FontWeight.w700, color: AppColors.textPrimary, letterSpacing: -0.4, height: 1.3)),
              const SizedBox(height: 2),
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: payPrefix),
                  // 한 줄이면 급여가 '120,0…'로 숫자 중간에서 잘렸다 — 낱말 단위로 두 줄까지
                  TextSpan(text: keepWords(payAmount), style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                  if (tail.isNotEmpty) TextSpan(text: ' · ${keepWords(tail)}'),
                ]),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: AppFontSize.body1, color: AppColors.textBody, height: 1.4),
              ),
            ]),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(color: AppColors.bgSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
            child: Row(children: [
              stat('본 사람', '${job.viewCount}'),
              stat('지원자', '${job.applicantCount}'),
              if (left != null) stat('남은 기간', left),
            ]),
          ),
          if (primary case final p?)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
              child: AppPrimaryButton(height: 48, label: p.$1, onPressed: () => pop(p.$2)),
            ),
          const SizedBox(height: 6),
          // 12-14 리팩: 11줄 → 자주 쓰는 4줄 + '더 보기'. 지원 0명 모집 중이면 '공고 살리기'가 맨 위
          if (!isClosed && job.applicantCount == 0) row(AppColorIcon.rescue, '공고 살리기', 'rescue'),
          row(AppColorIcon.applicants, '지원자 보기', 'applicants',
              trailing: Text('${job.applicantCount}명', style: _valueStyle)),

          if (!isClosed)
            row(AppColorIcon.edit, '공고 수정', 'edit')
          else
            row(AppColorIcon.detail, '공고 보기', 'detail'),
          if (!isClosed && !reserved) row(AppColorIcon.share, '공고 퍼뜨리기', 'share'),
          if (rank != null) row(AppColorIcon.insight, '주변 공고 중 내 순위', 'rank', trailing: Text(aboutRank(rank!), style: _valueStyle)),
          _More(children: [
            row(AppColorIcon.regulars, '단골 다시 부르기', 'regulars'),
            if (!isClosed && job.applicantCount > 0) row(AppColorIcon.rescue, '공고 살리기', 'rescue'),
            // 쓸 수 있는지는 서버가 판단(막히면 안내 문구). 스위치 모양이지만 누르면 줄과 같이 바로 켜고 끈다
            if (!isClosed)
              row(AppColorIcon.aiReply, '아리 설정 (채팅 응대·전화)', 'ai-reply'),
            if (!isClosed) row(AppColorIcon.recommend, '맞춤 인재 추천', 'recommend', trailing: subBadge),
            row(AppColorIcon.insight, '공고 인사이트', 'insight', trailing: subBadge),
            row(AppColorIcon.wage, '임금 리포트', 'wage'),
          ]),
          const SizedBox(height: 6),
          const ColoredBox(color: AppColors.bgPage, child: SizedBox(height: 8)),
          InkWell(
            onTap: () => pop('delete'),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Text('공고 삭제', style: TextStyle(fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w500, color: AppColors.error)),
            ),
          ),
        ],
      ),
    );
  }
}

/// '더 보기' — 누르면 아래 줄들이 펼쳐진다
class _More extends StatefulWidget {
  final List<Widget> children;
  const _More({required this.children});
  @override
  State<_More> createState() => _MoreState();
}

class _MoreState extends State<_More> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    if (_open) return Column(mainAxisSize: MainAxisSize.min, children: widget.children);
    return InkWell(
      onTap: () => setState(() => _open = true),
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: const Row(children: [
          Expanded(child: Text('더 보기', style: TextStyle(fontSize: AppFontSize.buttonLg, fontWeight: FontWeight.w500, color: AppColors.textSecondary))),
          Text('단골·AI 응대·인사이트', style: TextStyle(fontSize: AppFontSize.body2, color: AppColors.textTertiary)),
          SizedBox(width: 4),
          Icon(Icons.expand_more_rounded, size: 22, color: AppColors.textTertiary),
        ]),
      ),
    );
  }
}

const _valueStyle = TextStyle(fontSize: AppFontSize.body1, fontWeight: FontWeight.w700, color: AppColors.textPrimary);

/// 오른쪽 파란 작은 '구독' 뱃지 (구독 상품 기능)
class _SubBadge extends StatelessWidget {
  const _SubBadge();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(AppRadius.xs)),
    child: const Text('구독', style: TextStyle(fontSize: AppFontSize.meta, fontWeight: FontWeight.w700, color: AppColors.primary)),
  );
}
