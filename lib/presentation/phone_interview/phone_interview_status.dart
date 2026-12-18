import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../widget/app_kit.dart';
import '../../widget/app_ui.dart';

/// 사장님 알림과 같은 한국 시각. 휴대폰의 시간대 설정에 따라 달라지지 않는다.
String? ariCallClock(Object? at) {
  final utc = DateTime.tryParse(at?.toString() ?? '')?.toUtc();
  if (utc == null) return null;
  final kst = utc.add(const Duration(hours: 9));
  return '${kst.hour.toString().padLeft(2, '0')}:${kst.minute.toString().padLeft(2, '0')}';
}

String _doneLabel(Object? verdict) =>
    ['아리 면접 끝', if (verdict != null && verdict != '') verdict].join(' · ');

class AriInterviewChip extends StatelessWidget {
  const AriInterviewChip(this.room, {super.key});
  final Map room;

  @override
  Widget build(BuildContext context) {
    final state = room['ari_status'];
    final text = switch (state) {
      'queued' => '아리 ${ariCallClock(room['ari_at']) ?? '곧'} 전화 예정',
      'done' => _doneLabel(room['ari_verdict']),
      'chat' => '아리 · 채팅으로 물어보는 중',
      _ => null,
    };
    if (text == null || room['application_status'] == 'cancelled') {
      return const SizedBox.shrink();
    }
    final (bg, fg) = switch (state) {
      'queued' => (AppColors.primaryLight, AppColors.primaryDark),
      'done' => (
        AppColors.success.withValues(alpha: 0.1),
        AppColors.badgeSameDay,
      ),
      _ => (AppColors.bgMuted, AppColors.textBody),
    };
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.xs),
      ),
      child: Text(
        text,
        style: AppTextStyles.captionBold.copyWith(
          color: fg,
          fontSize: AppFontSize.meta,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// 공고 게시·지원 직후·채팅방에서 공통으로 쓰는 아리 안내.
class AriInterviewIntro extends StatelessWidget {
  const AriInterviewIntro({
    super.key,
    required this.title,
    required this.message,
    this.trailing,
    this.onDetails,
    this.maxLines,
  });

  final String title;
  final String message;
  final Widget? trailing;
  final VoidCallback? onDetails;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                title,
                style: AppTextStyles.body1.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (onDetails != null)
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: AppColors.textBody,
              ),
          ],
        ),
        Text(
          message,
          style: AppTextStyles.body2.copyWith(color: AppColors.textBody),
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
        ),
      ],
    );
    return Row(
      children: [
        const ExcludeSemantics(
          child: CircleAvatar(
            radius: 17,
            backgroundColor: AppColors.bgCard,
            child: FittedBox(
              child: Text(
                '아리',
                style: TextStyle(
                  fontFamily: 'NotoSansKR',
                  fontSize: AppFontSize.meta,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primaryDark,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child:
              onDetails == null
                  ? copy
                  : Semantics(
                    button: true,
                    hint: '아리가 물어볼 것',
                    child: GestureDetector(
                      onTap: onDetails,
                      behavior: HitTestBehavior.opaque,
                      child: copy,
                    ),
                  ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

class AriInterviewBand extends StatelessWidget {
  const AriInterviewBand.scheduled({
    super.key,
    required this.at,
    required this.onDirect,
  }) : summary = null,
       verdict = null,
       onPropose = null,
       onAnswers = null;

  const AriInterviewBand.done({
    super.key,
    required String this.summary,
    required this.verdict,
    required this.onPropose,
    required this.onAnswers,
  }) : at = null,
       onDirect = null;

  final Object? at;
  final String? summary;
  final Object? verdict;
  final VoidCallback? onDirect;
  final VoidCallback? onPropose;
  final VoidCallback? onAnswers;

  @override
  Widget build(BuildContext context) {
    final done = summary != null;
    final time = ariCallClock(at);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: done ? AppColors.bgSoft : AppColors.primaryLight,
        border: Border.all(
          color: done ? AppColors.border : AppColors.primaryMid,
        ),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AriInterviewIntro(
            title:
                done
                    ? _doneLabel(verdict)
                    : '${time == null ? '곧' : '$time에'} 아리가 전화해요',
            message: summary ?? '가능한 날짜·운전·경험·시작일을 물어볼게요',
            maxLines: done ? 2 : null,
          ),
          const SizedBox(height: 10),
          if (!done)
            AppGrayButton(label: '직접 채팅할게요', onPressed: onDirect)
          else
            Row(
              children: [
                Expanded(
                  child: AppPrimaryButton(
                    height: 44,
                    label: '근무 제안',
                    onPressed: onPropose,
                  ),
                ),
                if (onAnswers != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppGrayButton(label: '답 자세히', onPressed: onAnswers),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}
