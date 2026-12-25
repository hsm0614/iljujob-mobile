import 'package:flutter/material.dart';

import '../config/app_theme.dart';

// 토스형 공용 부품 (#719, 대표 12-02 시안 A) — 회색 바탕 위 흰 카드 · 색 아이콘 줄 · 오른쪽 굵은 값 · 숫자 칸 · 연한 뱃지.
// 사장님 마이에서 처음 만든 것을 알바생 마이·이용권·구독·내 활동·캘린더가 같이 쓴다.
// 회색 설명 줄은 두지 않는다 — 설명 대신 오른쪽 값. 파랑은 누르는 것과 고른 것에만.

const tossValueStyle = TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary);
const tossChevron = Icon(Icons.chevron_right_rounded, size: 22, color: AppColors.textTertiary);

/// 줄 오른쪽 굵은 값 한 줄
Widget tossValue(String s, {Color color = AppColors.textPrimary}) =>
    Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: tossValueStyle.copyWith(color: color));

/// 흰 카드 한 묶음 (모서리 20, 좌우 12). 제목이 있으면 굵은 17 머리글, [action]은 머리글 오른쪽(링크·값).
class TossCard extends StatelessWidget {
  final String? title;
  final Widget? action;
  final List<Widget> children;
  const TossCard({super.key, this.title, this.action, required this.children});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    child: Material(
      color: AppColors.bgCard,
      borderRadius: BorderRadius.circular(AppRadius.xl),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.only(bottom: title == null ? 6 : 8, top: title == null ? 6 : 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: EdgeInsets.fromLTRB(20, action == null ? 20 : 12, action == null ? 20 : 8, 4),
                child: Row(children: [
                  Expanded(child: Text(title!, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.h3)),
                  if (action != null) action!,
                ]),
              ),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// 카드 머리글 오른쪽 링크 — 회색 '캘린더 ›', [blue]면 파란 '+ 근무 기록'
class TossHeaderLink extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool blue;
  const TossHeaderLink(this.label, {super.key, this.onTap, this.blue = false});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(AppRadius.sm),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: TextStyle(
            fontSize: 14,
            fontWeight: blue ? FontWeight.w700 : FontWeight.w500,
            color: blue ? AppColors.primary : AppColors.textSecondary,
          )),
          if (!blue && onTap != null) const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textSecondary),
        ]),
      ),
    ),
  );
}

/// 줄 한 개 — 색 아이콘 · 제목 · 오른쪽 값(없으면 ›). [onTap]이 없으면 누를 수 없는 정보 줄
class TossRow extends StatelessWidget {
  final Widget? icon;
  final String label;
  final Widget? trailing;
  final VoidCallback? onTap;
  const TossRow({super.key, this.icon, required this.label, this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(children: [
          if (icon != null) ...[icon!, const SizedBox(width: 14)],
          Expanded(
            child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
          ),
          const SizedBox(width: 8),
          trailing == null
              ? (onTap == null ? const SizedBox.shrink() : tossChevron)
              : ConstrainedBox(constraints: const BoxConstraints(maxWidth: 170), child: trailing),
        ]),
      ),
    ),
  );
}

/// 오른쪽 파란 작은 버튼 모양(줄 전체가 눌림)
class TossBlueChip extends StatelessWidget {
  final String label;
  const TossBlueChip(this.label, {super.key});

  @override
  Widget build(BuildContext context) => Container(
    height: 34,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    alignment: Alignment.center,
    decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(10)),
    child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.primary)),
  );
}

/// 숫자 칸 하나 — 위 이름 13, 아래 값 17 굵게. [selected]면 둘 다 파랑
class TossStat {
  final String label;
  final Widget value;
  final bool selected;
  final VoidCallback? onTap;
  const TossStat(this.label, this.value, {this.selected = false, this.onTap});

  /// 글자 값 — '130,000원'·'72점'
  TossStat.text(this.label, String value, {this.selected = false, this.onTap}) : value = Text(value);
}

/// 흰 카드 안 숫자 칸 줄 (연회색 바탕 모서리 14, 좌우 20)
class TossStats extends StatelessWidget {
  final List<TossStat> stats;
  const TossStats(this.stats, {super.key});

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 20),
    decoration: BoxDecoration(color: AppColors.bgSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
    clipBehavior: Clip.antiAlias,
    child: Row(children: [
      for (final s in stats)
        Expanded(
          child: InkWell(
            onTap: s.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              child: Column(children: [
                Text(s.label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: s.selected ? AppColors.primary : AppColors.textSecondary,
                        fontWeight: s.selected ? FontWeight.w600 : FontWeight.w400)),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: DefaultTextStyle.merge(
                    maxLines: 1,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700,
                        color: s.selected ? AppColors.primary : AppColors.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()]),
                    child: s.value,
                  ),
                ),
              ]),
            ),
          ),
        ),
    ]),
  );
}

/// 연한 뱃지 (높이 22) — 색은 [TossBadgeTone]
enum TossBadgeTone {
  orange(Color(0xFFFFF1E0), Color(0xFFD96B00)),
  blue(AppColors.primaryLight, AppColors.primary),
  green(Color(0xFFE3F8EF), Color(0xFF0E9F63)),
  neutral(AppColors.bgMuted, AppColors.textBody),
  red(Color(0xFFFFE8EA), Color(0xFFD22030));

  final Color bg;
  final Color fg;
  const TossBadgeTone(this.bg, this.fg);
}

class TossBadge extends StatelessWidget {
  final String label;
  final TossBadgeTone tone;
  const TossBadge(this.label, {super.key, this.tone = TossBadgeTone.neutral});

  @override
  Widget build(BuildContext context) => Container(
    height: 22,
    padding: const EdgeInsets.symmetric(horizontal: 7),
    decoration: BoxDecoration(color: tone.bg, borderRadius: BorderRadius.circular(AppRadius.xs)),
    // widthFactor 1 — Wrap 안에서도 글자만큼만(가로로 늘어나지 않게)
    child: Center(widthFactor: 1, child: Text(label, maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tone.fg))),
  );
}

/// 카드 안 구분선 (좌우 20)
const tossDivider = Divider(height: 1, thickness: 1, indent: 20, endIndent: 20, color: AppColors.bgPage);
