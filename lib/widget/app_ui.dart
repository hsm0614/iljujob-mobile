import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:iljujob/config/app_theme.dart';
import 'app_motion.dart';

/// 공고 신호 뱃지. 색 의미가 고정돼 있다 (DESIGN.md — The Two-Signal Rule):
///   time  = 시간이 급함 (긴급·마감임박)
///   trust = 검증된 상대 (안심기업)
///   money = 돈이 빨리 들어옴 (당일지급)
///   plain = 분류 (장기 등) — 색 없음
///
/// 화면마다 직접 그리다 보니 상세화면은 `Colors.green`, 목록은 토큰을 쓰는 식으로
/// 갈라졌다. 뱃지를 새로 만들지 말고 이걸 쓴다.
enum JobSignal { time, trust, money, plain }

class JobSignalBadge extends StatelessWidget {
  final String label;
  final JobSignal signal;
  final IconData? icon;

  /// 알약형(상세화면) / 사각형(목록 카드)
  final bool pill;

  const JobSignalBadge({
    super.key,
    required this.label,
    this.signal = JobSignal.plain,
    this.icon,
    this.pill = false,
  });

  Color get _color => switch (signal) {
    JobSignal.time => AppColors.badgeUrgent,
    JobSignal.trust => AppColors.badgeSafe,
    JobSignal.money => AppColors.badgeSameDay,
    JobSignal.plain => AppColors.textSecondary,
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: pill ? 10 : 7,
        vertical: pill ? 4 : 3,
      ),
      decoration: BoxDecoration(
        color: _color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(
          pill ? AppRadius.full : AppRadius.xs,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: pill ? 14 : 12, color: _color),
            const SizedBox(width: 4),
          ],
          // 좁은 칸·큰 글자에서 넘치지 않게 줄임표(12-12 지원자 카드 사실 알약)
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _color,
                fontSize: pill ? AppFontSize.meta : AppFontSize.caption,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 한글은 Flutter가 글자 사이 아무 데서나 줄을 바꾼다('8,900원부/터', '더하/면'). 낱말 안 글자 사이에
/// 단어 결합자(U+2060)를 넣어 띄어쓰기에서만 꺾이게 한다. 두 줄 넘게 갈 수 있는 짧은 설명 문구에 쓴다.
String keepWords(String s) => s.split(' ').map((w) => w.characters.join('\u2060')).join(' ');

/// 버튼 글자는 한 줄 — 좁은 안드로이드·큰 글씨에서 두 줄로 깨지지 않게 넘치면 줄여서 맞춘다(12-06 대표)
Widget oneLine(String label) => FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, softWrap: false));

/// 채팅 안 작은 버튼(높이 40) — 맨 위 근무 카드·채팅 위 줄·근무 카드가 같이 쓴다
const appSmallButton = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size(0, 40)),
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
);

class AppPrimaryButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final double height;
  /// 처리 중 — 누를 수 없고 글자 대신 작은 원
  final bool loading;

  const AppPrimaryButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.height = 52,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final onPressed = loading ? null : this.onPressed;
    // 나란히 놓는 작은 행동 버튼(44)은 기존 한 줄 표시를 유지한다.
    final compact = height < kMinInteractiveDimension;
    final style = ElevatedButton.styleFrom(
      minimumSize: Size(0, height),
      padding: EdgeInsets.symmetric(horizontal: 20, vertical: compact ? 0 : 8),
    );
    final text = compact ? oneLine(label) : Text(label, textAlign: TextAlign.center);
    final button = SizedBox(
      width: double.infinity,
      child: icon == null || loading
          ? ElevatedButton(
              onPressed: onPressed,
              style: style,
              child: loading
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : text,
            )
          : ElevatedButton.icon(
              onPressed: onPressed,
              style: style,
              icon: Icon(icon, size: 18),
              label: text,
            ),
    );
    return onPressed == null ? button : AppPressScale(child: button);
  }
}

/// 화면 맨 아래 고정 버튼 띠 (저장·공고 등록·구매 공용). 흰 바탕 + 위로 옅은 그림자 — 본문 위에 떠 있다.
/// 보통 `bottomNavigationBar: AppBottomBar(child: AppPrimaryButton(..., height: 52))`
// 하단 주 버튼 좌우 20 — 본문 가장자리와 같게. 구매 16·공고 작성 20·완료 24로 달랐다(교차 검토 #16)
class AppBottomBar extends StatelessWidget {
  final Widget child;
  const AppBottomBar({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.bgCard,
        boxShadow: AppShadows.bottomNav,
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
          child: child,
        ),
      ),
    );
  }
}

class AppActionBand extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onTap;
  final Color accent;

  const AppActionBand({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onTap,
    this.accent = AppColors.primary,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
          decoration: BoxDecoration(
            color: AppColors.bgCard,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            boxShadow: AppShadows.card,
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.h3.copyWith(
                        fontSize: AppFontSize.body1,
                        fontWeight: FontWeight.w900,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: AppTextStyles.body2.copyWith(
                        fontSize: AppFontSize.meta,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(AppRadius.full),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      actionLabel,
                      style: AppTextStyles.btnSm.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 15,
                      color: Colors.white,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AppBottomNavItem extends StatelessWidget {
  final bool isActive;
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final VoidCallback onTap;
  final String? badgeLabel;
  final Color badgeColor;

  const AppBottomNavItem({
    super.key,
    required this.isActive,
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.onTap,
    this.badgeLabel,
    this.badgeColor = AppColors.badgeUrgent,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          curve: AppMotion.out,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // 선택 표시는 채운 아이콘 + 파란 글씨만. 예전 연파랑 알약은 선택될 때만 여백이 생겨
              // 라벨이 4px 내려앉았다(S22 실측 11-15)
              Padding(
                padding: const EdgeInsets.all(4),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // 고른 탭 아이콘이 작아졌다 튕기며 커진다 (열쇠가 바뀌면 다시 재생)
                    TweenAnimationBuilder<double>(
                      key: ValueKey(isActive),
                      tween: Tween(begin: isActive ? 0.72 : 1.0, end: 1.0),
                      duration: AppMotion.slow,
                      curve: AppMotion.emph,
                      builder: (_, sc, c) => Transform.scale(scale: sc, child: c),
                      child: Icon(
                        isActive ? activeIcon : icon,
                        size: 21,
                        color:
                            isActive
                                ? AppColors.primaryDark
                                : AppColors.textSecondary,
                      ),
                    ),
                    if (badgeLabel != null)
                      Positioned(
                        top: -8,
                        right: -10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            // 안 읽음 = 주황(시간 신호) — 채팅 목록 뱃지와 같은 색
                            color: badgeColor,
                            borderRadius: BorderRadius.circular(AppRadius.full),
                          ),
                          child: Text(
                            badgeLabel!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: AppFontSize.caption,
                              fontWeight: FontWeight.w700,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: AppFontSize.caption,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  color: isActive ? AppColors.primaryDark : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 빈 화면 공용 (2026-10). 아이콘 → 제목 → 한 줄 설명 → 버튼 **최대 1개**.
/// 빈 화면에서 할 수 있는 다음 행동은 하나여야 한다(급구 참고). 버튼이 없으면 설명만.
class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// 새로고침·다시 시도처럼 보조 행동이면 테두리 버튼
  final bool secondaryAction;

  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.secondaryAction = false,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 일주이(시무룩) + 화면 맥락 아이콘 작은 배지 (2026-11)
            SizedBox(
              width: 84,
              height: 84,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Iljui(size: 84, mood: IljuiMood.sad),
                  Positioned(
                    right: -2,
                    bottom: 2,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: AppColors.bgCard,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Icon(icon, size: 15, color: AppColors.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: AppTextStyles.h3),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: AppTextStyles.body2,
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 20),
              SizedBox(
                height: 44,
                child:
                    secondaryAction
                        ? OutlinedButton(
                          onPressed: onAction,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                          ),
                          child: Text(actionLabel!),
                        )
                        : FilledButton(
                          onPressed: onAction,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            textStyle: AppTextStyles.btnMd,
                          ),
                          child: Text(actionLabel!),
                        ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── 바텀시트 공통 틀 (2026-12 #719) ──────────────────────────────
/// 목록은 제목과 설명을 나란히, 확인 시트는 설명을 제목 아래에 놓는다.
class AppSheetHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool stacked;
  final EdgeInsetsGeometry padding;

  const AppSheetHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.stacked = false,
    this.padding = const EdgeInsets.fromLTRB(20, 6, 20, 4),
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Wrap(
      direction: Axis.horizontal,
      spacing: 8,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(title, style: AppTextStyles.h2.copyWith(fontSize: 16, fontWeight: FontWeight.w700)),
        if (subtitle != null)
          SizedBox(
            width: stacked ? double.infinity : null,
            child: Text(
              keepWords(subtitle!),
              style: AppTextStyles.body2.copyWith(fontSize: 13, color: AppColors.textSecondary),
            ),
          ),
      ],
    ),
  );
}

/// 모달과 화면 안 끌어올림 패널의 공용 손잡이.
class AppSheetHandle extends StatelessWidget {
  const AppSheetHandle({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 20,
    child: Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(top: 4),
        child: SizedBox(
          width: 36,
          height: 4,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.textDisabled,
              borderRadius: BorderRadius.all(Radius.circular(2)),
            ),
          ),
        ),
      ),
    ),
  );
}

class AppSheetFrame extends StatelessWidget {
  final double maxHeightFactor;
  final String? title;

  /// 제목 아래 회색 한 줄(무엇이 되는지). 문단을 넣지 않는다
  final String? subtitle;
  final Widget body;
  final Widget? bottom;
  final EdgeInsetsGeometry bodyPadding;

  /// 기존 호출부의 확인 시트(false)는 설명을 제목 아래에 둔다.
  final bool closeButton;

  /// 주면 제목 오른쪽에 ×를 그린다([closeTooltip]이 읽어 주는 이름). 처리 중엔 null로 꺼 둔다
  final VoidCallback? onClose;
  final String? closeTooltip;

  const AppSheetFrame({
    super.key,
    this.maxHeightFactor = .85,
    this.title,
    this.subtitle,
    required this.body,
    this.bottom,
    EdgeInsetsGeometry? bodyPadding,
    this.closeButton = true,
    this.onClose,
    this.closeTooltip,
  }) : bodyPadding =
           bodyPadding ??
           (bottom == null
               ? const EdgeInsets.fromLTRB(20, 4, 20, 30)
               : const EdgeInsets.fromLTRB(20, 6, 20, 8));

  /// 시트 아래 버튼 줄. 둘이면 [회색 보조 1 : 파란 주 2], 되돌릴 수 없는 일([destructive])은 [1 : 1] 빨강.
  static Widget actions({
    String? cancelLabel,
    VoidCallback? onCancel,
    required String confirmLabel,
    required VoidCallback? onConfirm,
    bool destructive = false,
    bool loading = false,
  }) {
    final cancel = cancelLabel == null
        ? null
        : SizedBox(
            height: 48,
            // 좁은 폭에서 '직원 넣기'가 두 줄로 깨졌다(12-06 점검) — 한 줄로
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
              onPressed: onCancel,
              child: Text(cancelLabel, maxLines: 1, softWrap: false, overflow: TextOverflow.fade),
            ),
          );
    final confirm = destructive
        ? SizedBox(
            height: 48,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.error),
              onPressed: loading ? null : onConfirm,
              child: oneLine(confirmLabel),
            ),
          )
        : AppPrimaryButton(height: 48, label: confirmLabel, onPressed: onConfirm, loading: loading);
    // '시간 다시 고르기'처럼 긴 보조 버튼은 1/3 폭에서 글자가 잘린다 → 위아래로
    if (cancel != null && cancelLabel!.length > 6) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [confirm, const SizedBox(height: 8), cancel],
      );
    }
    return Row(
      children: [
        if (cancel != null) ...[Expanded(child: cancel), const SizedBox(width: 8)],
        Expanded(flex: cancel == null || destructive ? 1 : 2, child: confirm),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bodyBottom = bodyPadding.resolve(Directionality.of(context)).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: mq.size.height * maxHeightFactor),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: AppColors.bgCard,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            boxShadow: [BoxShadow(color: Color(0x0F191F28), offset: Offset(0, -4), blurRadius: 24)],
          ),
          child: SafeArea(
            top: false,
            bottom: bottom != null,
            minimum: EdgeInsets.only(bottom: bottom == null ? 0 : 34),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppSheetHandle(),
                if (closeTooltip != null)
                  Row(
                    children: [
                      Expanded(child: AppSheetHeader(title ?? '', subtitle: subtitle)),
                      IconButton(tooltip: closeTooltip, onPressed: onClose, icon: const Icon(Icons.close_rounded)),
                      const SizedBox(width: 8),
                    ],
                  )
                else if (title != null || subtitle != null)
                  AppSheetHeader(title ?? '', subtitle: subtitle, stacked: !closeButton),
                Flexible(
                  child: SingleChildScrollView(padding: bodyPadding, child: body),
                ),
                if (bottom != null) Padding(padding: const EdgeInsets.fromLTRB(20, 6, 20, 0), child: bottom),
                if (bottom == null && mq.padding.bottom > bodyBottom)
                  SizedBox(height: mq.padding.bottom - bodyBottom),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 고르기 시트의 목록 줄. 직원 추가 같은 동작은 파란색으로 표시한다.
/// [selected]면 굵게 + 오른쪽 파란 체크. [destructive]면 빨간 글자(신고·나가기).
class AppSheetTile extends StatelessWidget {
  final IconData? icon;
  final Widget? leading;
  final bool addition;
  final String title;
  final String? subtitle;
  final bool selected;
  final bool destructive;
  final Widget? trailing;
  final VoidCallback? onTap;

  const AppSheetTile({
    super.key,
    this.icon,
    this.leading,
    this.addition = false,
    required this.title,
    this.subtitle,
    this.selected = false,
    this.destructive = false,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = addition
        ? AppColors.primary
        : destructive
        ? AppColors.error
        : AppColors.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: [
                if (leading != null || icon != null || addition) ...[
                  SizedBox(
                    width: 28,
                    child:
                        leading ??
                        Icon(
                          addition ? Icons.add : icon,
                          size: 20,
                          color: addition || destructive ? color : AppColors.textSecondary,
                        ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      Text(
                        title,
                        style: AppTextStyles.body1.copyWith(
                          color: color,
                          fontSize: 15,
                          fontWeight: selected || addition ? FontWeight.w700 : FontWeight.w400,
                        ),
                      ),
                      if (subtitle != null)
                        Text(subtitle!, style: AppTextStyles.body2.copyWith(fontSize: 13)),
                    ],
                  ),
                ),
                if (trailing != null)
                  trailing!
                else if (selected)
                  const Icon(Icons.check_rounded, size: 22, color: AppColors.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 확인·안내용 바텀시트 (가운데 AlertDialog 대신 — DESIGN.md 바텀시트 원칙).
/// [cancelLabel] 이 없으면 버튼 하나짜리 안내. 확인을 누르면 true.
/// [child]: 설명 아래 요약 상자·선택 카드 등(상태가 필요하면 StatefulBuilder로 감싸 넘긴다).
Future<bool> showAppSheet(
  BuildContext context, {
  required String title,
  String? message,
  Widget? child,
  String confirmLabel = '확인',
  String? cancelLabel,
  bool destructive = false,
}) async =>
    await showAppChoiceSheet(
      context,
      title: title,
      message: message,
      child: child,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      destructive: destructive,
    ) ==
    true;

/// [showAppSheet]와 같지만 두 버튼이 모두 답일 때(넣기/빼기 등) 쓴다.
/// 확인 true · 취소 버튼 false · 바깥 누르기·뒤로 가기 null(아무 답도 안 함).
Future<bool?> showAppChoiceSheet(
  BuildContext context, {
  required String title,
  String? message,
  Widget? child,
  String confirmLabel = '확인',
  String? cancelLabel,
  bool destructive = false,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => AppSheetFrame(
      title: title,
      subtitle: message, // 확인 시트 설명은 제목 아래 한 줄
      closeButton: false,
      body: child ?? const SizedBox.shrink(),
      bodyPadding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
      bottom: AppSheetFrame.actions(
        cancelLabel: cancelLabel,
        onCancel: () => Navigator.pop(ctx, false),
        confirmLabel: confirmLabel,
        onConfirm: () => Navigator.pop(ctx, true),
        destructive: destructive,
      ),
    ),
  );
}

/// 신고 바텀시트 (공고·알바생·사장님 공용). 사유를 고르기 전엔 버튼이 꺼져 있다.
/// 보내기는 부르는 쪽이 한다 — 고른 사유와 상세 내용만 돌려준다. 닫으면 null.
Future<({String reason, String detail})?> showReportSheet(
  BuildContext context, {
  required String title,
  required List<String> reasons,
}) {
  final detail = TextEditingController();
  String? picked;
  return showModalBottomSheet<({String reason, String detail})>(
    context: context,
    isScrollControlled: true,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, setState) => AppSheetFrame(
                title: title,
                body: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '운영팀이 확인하고 24시간 안에 조치해요.',
                      style: AppTextStyles.body1.copyWith(color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 8),
                    for (final r in reasons)
                      Semantics(
                        button: true,
                        selected: picked == r,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          onTap: () => setState(() => picked = r),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    r,
                                    style: AppTextStyles.body1.copyWith(
                                      fontWeight: picked == r ? FontWeight.w700 : FontWeight.w400,
                                    ),
                                  ),
                                ),
                                Icon(
                                  picked == r
                                      ? Icons.check_circle_rounded
                                      : Icons.circle_outlined,
                                  size: 22,
                                  color:
                                      picked == r
                                          ? AppColors.primary
                                          : AppColors.textDisabled,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: detail,
                      maxLines: 3,
                      style: AppTextStyles.body1,
                      decoration: const InputDecoration(hintText: '자세한 내용 (선택)'),
                    ),
                  ],
                ),
                bottom: AppPrimaryButton(
                  label: '신고하기',
                  onPressed:
                      picked == null
                          ? null
                          : () => Navigator.pop(ctx, (
                            reason: picked!,
                            detail: detail.text.trim(),
                          )),
                ),
              ),
        ),
  );
}

/// 설정·메뉴 묶음 (2026-10 마이 리디자인, 토스·당근 설정 화면 참고).
/// 화면 폭 가득 흰 블록 + 작은 회색 머리글. 블록 사이 간격은 바탕(bgPage)이 만든다.
class AppMenuSection extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  const AppMenuSection({super.key, this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.bgCard,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Text(
                title!,
                style: AppTextStyles.captionBold.copyWith(
                  color: AppColors.textSecondary,
                  fontSize: AppFontSize.body2,
                ),
              ),
            ),
          ...children,
        ],
      ),
    );
  }
}

/// 메뉴 한 줄. 아이콘은 회색 — 파랑은 누를 수 있는 '버튼'에만 (DESIGN.md CTA Blue).
/// [trailing]이 없으면 오른쪽 화살표, [value]가 있으면 화살표 앞에 회색 값.
class AppMenuRow extends StatelessWidget {
  final IconData? icon;
  final String label;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;

  const AppMenuRow({
    super.key,
    this.icon,
    required this.label,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 22, color: AppColors.textSecondary),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: AppTextStyles.body1),
                    if (subtitle != null)
                      Text(subtitle!, style: AppTextStyles.body2),
                  ],
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: 8),
                Text(value!, style: AppTextStyles.body2),
              ],
              trailing ??
                  (onTap == null
                      ? const SizedBox.shrink()
                      : const Padding(
                        padding: EdgeInsets.only(left: 4),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: AppColors.textTertiary,
                        ),
                      )),
            ],
          ),
        ),
      ),
    );
  }
}

/// 목록 로딩 자리표시 (2026-10, 토스식 회색 줄). 가운데 빙글이 대신 — 무엇이 올지 모양을 먼저 보여준다.
/// [avatar]: 채팅처럼 왼쪽 동그라미가 있는 목록. 천천히 밝아졌다 어두워진다(0.9초).
class AppSkeletonList extends StatefulWidget {
  final int rows;
  final bool avatar;

  /// 채팅방: 말풍선이 왼쪽·오른쪽 번갈아 놓인 모양
  final bool bubbles;
  const AppSkeletonList({
    super.key,
    this.rows = 6,
    this.avatar = false,
    this.bubbles = false,
  });

  @override
  State<AppSkeletonList> createState() => _AppSkeletonListState();
}

class _AppSkeletonListState extends State<AppSkeletonList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900), // 반짝임 주기라 토큰 대신 그대로(짧으면 깜빡거림)
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _bar(double? w, double h) => Container(
    width: w,
    height: h,
    decoration: BoxDecoration(
      color: AppColors.bgMuted,
      borderRadius: BorderRadius.circular(AppRadius.xs),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 1.0, end: 0.45).animate(_c),
      child: ListView.builder(
        // 스크롤 안 하는 자리표시 — 내용 높이만큼만. 없으면 Column·시트 안에서 '높이 무한' 오류로
        // 공고 올리기 [확인하고 올리기] 시트가 통째로 안 그려졌다(12-07 퍼널 점검)
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: widget.rows,
        itemBuilder:
            (_, i) => widget.bubbles
                ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Align(
                    alignment: i % 3 == 1 ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      width: [180.0, 140.0, 220.0, 120.0][i % 4],
                      height: i % 4 == 2 ? 56 : 40,
                      decoration: BoxDecoration(
                        color: i % 3 == 1 ? AppColors.primaryLight : AppColors.bgMuted,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                      ),
                    ),
                  ),
                )
                : Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.avatar) ...[
                    Container(
                      width: 48,
                      height: 48,
                      decoration: const BoxDecoration(
                        color: AppColors.bgMuted,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _bar(i.isEven ? 120 : 90, 12),
                        const SizedBox(height: 8),
                        _bar(double.infinity, 16),
                        const SizedBox(height: 8),
                        _bar(i.isEven ? 160 : 200, 12),
                      ],
                    ),
                  ),
                ],
              ),
            ),
      ),
    );
  }
}

/// 누르는 동안 살짝 작아지는 반응 (2026-10, 토스식). 손가락이 닿는 순간 반응해 '눌렸다'가 바로 느껴진다.
/// 제스처를 가로채지 않는다(Listener) — 안쪽 InkWell·버튼은 그대로 동작한다.
class AppPressScale extends StatefulWidget {
  final Widget child;
  final double scale;

  /// 닿는 순간 가벼운 진동. 주요 버튼만 (목록 줄마다 울리면 시끄럽다)
  final bool haptic;
  const AppPressScale({
    super.key,
    required this.child,
    this.scale = AppMotion.pressScale,
    this.haptic = true,
  });

  @override
  State<AppPressScale> createState() => _AppPressScaleState();
}

class _AppPressScaleState extends State<AppPressScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) {
        _set(true);
        if (widget.haptic) HapticFeedback.selectionClick();
      },
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      // 누르고 떼는 반응 모두 fast·out (12-14 움직임 규칙). 튕김은 결과 화면에만 쓴다.
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: AppMotion.fast,
        curve: AppMotion.out,
        child: widget.child,
      ),
    );
  }
}

/// 큰 선택 카드 (구독 플랜·이용권). 고른 것 = 연파랑 + 파란 테두리, 안 고른 것 = 흰 카드 + 옅은 그림자.
/// 고르면 색이 부드럽게 넘어가고, 누르면 살짝 들어갔다 튕긴다.
class AppSelectCard extends StatelessWidget {
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  const AppSelectCard({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.lg);
    return AppPressScale(
      scale: 0.98,
      child: AnimatedContainer(
        duration: AppMotion.fast,
        curve: AppMotion.out,
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryLight : AppColors.bgCard,
          borderRadius: radius,
          // 안 고른 카드도 같은 굵기의 투명 테두리 — 고를 때 내용이 밀리지 않게
          border: Border.all(
            color: selected ? AppColors.primary : Colors.transparent,
            width: 1.5,
          ),
          boxShadow: selected ? null : AppShadows.card,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(borderRadius: radius, onTap: onTap, child: child),
        ),
      ),
    );
  }
}

/// 마이 상단 프로필 줄 (알바생·사장님 공용). 누르면 프로필 수정.
class AppProfileHeader extends StatelessWidget {
  final String imageUrl;
  final String title;
  final String subtitle;
  final IconData fallbackIcon;
  final bool loading;
  final VoidCallback onTap;

  const AppProfileHeader({
    super.key,
    required this.imageUrl,
    required this.title,
    required this.subtitle,
    this.fallbackIcon = Icons.person_rounded,
    required this.loading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final hasImg = !loading && imageUrl.isNotEmpty;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 16, 16),
        child: Row(
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: AppColors.bgMuted,
              backgroundImage: hasImg ? NetworkImage(imageUrl) : null,
              child:
                  hasImg
                      ? null
                      : Icon(
                        fallbackIcon,
                        size: 32,
                        color: AppColors.textDisabled,
                      ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.h3,
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.body2),
                  ],
                ],
              ),
            ),
            Text(
              '프로필 수정',
              style: AppTextStyles.body2.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

/// 이번 달 근무 금액 (2026-10): 같은 크기 두 칸 → 큰 숫자 하나(토스식 '화면의 포인트')
/// + 예정 한 줄. 입금 확인 데이터가 아니라 근무 기록 합계라 '정산'이라 부르지 않는다.
/// 같은 숫자가 캘린더에 월별로 있어 누르면 캘린더로

/// 마이 맨 아래 사업자 정보 (전자상거래법 표시, 알바생·사장님 공용)
class AppBizInfoRow extends StatefulWidget {
  const AppBizInfoRow({super.key});

  @override
  State<AppBizInfoRow> createState() => AppBizInfoRowState();
}

class AppBizInfoRowState extends State<AppBizInfoRow> {
  bool _open = false;

  static const _items = [
    ('법인명', '주식회사 찾다'),
    ('대표자', '황성민'),
    ('사업자등록번호', '480-88-03690'),
    ('법인등록번호', '120111-0146420'),
    ('통신판매업 번호', '2025-인천연수구-2179호'),
    ('이메일', 'hsm@albailju.co.kr'),
    ('고객센터', '070-4792-3001 / 010-4653-3002'),
    ('개업연월일', '2025년 05월 26일'),
    ('사업장 소재지', '인천광역시 연수구 하모니로178번길 22, 7층 707-나60호 (송도동)'),
    ('본점 소재지', '인천광역시 연수구 하모니로178번길 22, 7층 707-나60호 (송도동)'),
    ('업태', '정보통신업'),
    ('종목', '데이터베이스 및 온라인 정보제공업, 온라인활용마케팅 및 관련사업지원서비스'),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppMenuRow(
          label: '사업자 정보',
          onTap: () => setState(() => _open = !_open),
          trailing: Icon(
            _open
                ? Icons.keyboard_arrow_up_rounded
                : Icons.keyboard_arrow_down_rounded,
            size: 20,
            color: AppColors.textTertiary,
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Column(
              children: [
                for (final (k, v) in _items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 104,
                          child: Text(k, style: AppTextStyles.caption),
                        ),
                        Expanded(
                          child: Text(
                            v,
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 알바생 활동등급 배지 — S 주황 · A 파랑 · B 초록 · C/NEW 회색 (CLAUDE.md 활동등급 규격).
/// 지원자 관리·공고별 지원자 목록이 같이 쓴다.
class AppGradeBadge extends StatelessWidget {
  final int score;
  const AppGradeBadge({super.key, required this.score});

  static String gradeOf(int s) => s >= 100 ? 'S' : s >= 70 ? 'A' : s >= 40 ? 'B' : s >= 20 ? 'C' : 'NEW';

  @override
  Widget build(BuildContext context) {
    final g = gradeOf(score);
    final (fg, bg) = switch (g) {
      'S' => (AppColors.gradeS, const Color(0xFFFFF0E6)),
      'A' => (AppColors.primary, AppColors.primaryLight),
      'B' => (AppColors.gradeB, const Color(0xFFE8F7EF)),
      'C' => (AppColors.textSecondary, AppColors.bgMuted),
      _ => (AppColors.textTertiary, AppColors.bgPage),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.full)),
      child: Text(
        '$g · $score점',
        style: TextStyle(fontSize: AppFontSize.caption, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}

/// 금액 입력칸 '13750' → '13,750' (공고 작성·출근 제안 공용). 읽을 땐 쉼표를 떼고 파싱한다.
class CommaNumberInputFormatter extends TextInputFormatter {
  const CommaNumberInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }

    final formatted = NumberFormat('#,###').format(int.parse(digits));
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

// ─────────────────────────────────────────────────────────
// 브랜드 캐릭터 일주이 (2026-11 리브랜딩). 원본 SVG: design/logo-2026-11/final/
// 12-07 표정·성장·움직임 추가 — 원본: design/2026-12-07-ari-moments/index.html (같은 100×100 좌표를 코드로 그린다)
// 알바생 쪽에만 쓴다. 사장님 화면(특히 지원자 목록)엔 새 표정·움직임을 넣지 않는다.
// ─────────────────────────────────────────────────────────
enum IljuiMood { normal, happy, sad, white, wink, worried, surprised, sleepy, fight }

/// 머리 위 모양 = 신뢰도 등급(NEW 씨앗 · C 새싹 · B 잎 · A 꽃봉오리 · S 꽃). 그림만 쓰지 말고 등급 글자를 같이 단다.
enum IljuiStage { seed, sprout, leaf, bud, flower }

IljuiStage iljuiStageOf(String grade) => switch (grade) {
  'S' => IljuiStage.flower,
  'A' => IljuiStage.bud,
  'B' => IljuiStage.leaf,
  'C' => IljuiStage.sprout,
  _ => IljuiStage.seed,
};

/// 상태가 바뀌는 순간 한두 번만 돌고 멈춘다(DESIGN.md). 계속 움직이는 건 [Iljui.animate](숨쉬기)뿐.
/// jump 신남(퇴근·등급) · wave 손 흔들기(채용) · pop 톡 나타나기 · shake 걱정 흔들림
enum IljuiMotion { none, jump, wave, pop, shake }

/// 일주이. [animate]면 숨쉬듯 오르내린다. [motion]은 처음 보일 때 한 번. 동작 줄이기 설정이면 둘 다 멈춤.
class Iljui extends StatefulWidget {
  final double size;
  final IljuiMood mood;
  final bool animate;
  final IljuiStage stage;
  final IljuiMotion motion;

  const Iljui({
    super.key,
    this.size = 72,
    this.mood = IljuiMood.normal,
    this.animate = false,
    this.stage = IljuiStage.sprout,
    this.motion = IljuiMotion.none,
  });

  @override
  State<Iljui> createState() => _IljuiState();
}

class _IljuiState extends State<Iljui> with TickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2800)); // 일주이 숨쉬기 주기 — 캐릭터 동작이라 토큰 밖
  late final AnimationController _m = AnimationController(vsync: this);

  // (한 번 길이 ms, 몇 번)
  static const _spec = {
    IljuiMotion.jump: (900, 2),
    IljuiMotion.wave: (1300, 2),
    IljuiMotion.pop: (500, 1),
    IljuiMotion.shake: (500, 2),
  };

  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.animate && !_still) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c.stop();
    }
    if (_m.status == AnimationStatus.dismissed) _play();
  }

  @override
  void didUpdateWidget(Iljui old) {
    super.didUpdateWidget(old);
    if (old.motion != widget.motion || old.mood != widget.mood) _play();
  }

  void _play() {
    final s = _spec[widget.motion];
    if (s == null || _still) {
      _m.value = 1;
      return;
    }
    _m.duration = Duration(milliseconds: s.$1 * s.$2);
    _m.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    _m.dispose();
    super.dispose();
  }

  /// 키프레임 [(시점, 값)] 사이를 곧게 잇는다 — 시안 CSS @keyframes 그대로 (캐릭터 동작이라 AppMotion 곡선 밖)
  static double _kf(double t, List<(double, double)> k) {
    for (var i = 1; i < k.length; i++) {
      if (t <= k[i].$1) {
        final (t0, v0) = k[i - 1];
        final (t1, v1) = k[i];
        final p = Curves.easeInOut.transform(((t - t0) / (t1 - t0)).clamp(0, 1));
        return v0 + (v1 - v0) * p;
      }
    }
    return k.last.$2;
  }

  Widget _move(Widget child) {
    final s = _spec[widget.motion];
    if (s == null) return child;
    final u = widget.size / 100; // 시안 px → 크기 비례
    return AnimatedBuilder(
      animation: _m,
      child: child,
      builder: (_, child) {
        final v = _m.value;
        if (v >= 1) return child!;
        final t = (v * s.$2) % 1; // 한 번 안에서의 위치
        switch (widget.motion) {
          case IljuiMotion.jump:
            final ty = _kf(t, [(0, 0), (.15, 2), (.42, -18), (.62, 0), (.78, -5), (1, 0)]);
            final sx = _kf(t, [(0, 1), (.15, 1.07), (.42, .96), (.62, 1.05), (.78, 1), (1, 1)]);
            final sy = _kf(t, [(0, 1), (.15, .93), (.42, 1.04), (.62, .95), (.78, 1), (1, 1)]);
            return Transform.translate(
              offset: Offset(0, ty * u),
              child: Transform(
                alignment: Alignment.bottomCenter,
                transform: Matrix4.diagonal3Values(sx, sy, 1),
                child: child,
              ),
            );
          case IljuiMotion.wave:
            final deg = _kf(t, [(0, 0), (.2, -9), (.45, 8), (.7, -5), (1, 0)]);
            return Transform.rotate(
              angle: deg * math.pi / 180,
              alignment: Alignment.bottomCenter,
              child: child,
            );
          case IljuiMotion.shake:
            final x = _kf(t, [(0, 0), (.25, -3), (.75, 3), (1, 0)]);
            return Transform.translate(
              offset: Offset(x * u, 0),
              child: Transform.rotate(angle: x * math.pi / 180, child: child),
            );
          case IljuiMotion.pop:
            final p = AppMotion.emph.transform(t); // 도착 튕김은 emph 하나로(12-14)
            return Opacity(
              opacity: t.clamp(0, 1),
              child: Transform.scale(scale: .2 + .8 * p, alignment: Alignment.bottomCenter, child: child),
            );
          case IljuiMotion.none:
            return child!;
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // 흰 일주이(파랑 바탕·스플래시)는 원래 그림 그대로
    final Widget img = widget.mood == IljuiMood.white
        ? Image.asset('assets/brand/iljui_white.png', width: widget.size, height: widget.size)
        : CustomPaint(
            size: Size.square(widget.size),
            painter: _IljuiPainter(widget.mood, widget.stage),
          );
    final moved = _move(img);
    if (!widget.animate) return moved;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) {
        final t = Curves.easeInOut.transform(_c.value);
        return Transform.translate(
          offset: Offset(0, -widget.size * 0.04 * t),
          child: Transform.scale(scaleX: 1 + 0.02 * t, scaleY: 1 - 0.01 * t, child: child),
        );
      },
      child: moved,
    );
  }
}

/// 100×100 좌표(원본 SVG와 같음). 땀방울·느낌표·Zz·주먹·꽃잎은 칸 밖으로 조금 나간다.
class _IljuiPainter extends CustomPainter {
  final IljuiMood mood;
  final IljuiStage stage;
  _IljuiPainter(this.mood, this.stage);

  static const _ink = Color(0xFF191F28);
  static const _blue = Color(0xFF3B8AFF);
  static const _blueDark = Color(0xFF1D68E5);
  static const _green = Color(0xFF10B981);
  static const _pink = Color(0xFFFFB3A1);

  Paint _fill(Color c) => Paint()..color = c;
  Paint _line([double w = 3.2, Color c = _ink]) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round;

  void _oval(Canvas c, double x, double y, double rx, double ry, Paint p) =>
      c.drawOval(Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2), p);

  /// M x0 y0 Q cx cy x1 y1
  Path _q(double x0, double y0, double cx, double cy, double x1, double y1) =>
      Path()
        ..moveTo(x0, y0)
        ..quadraticBezierTo(cx, cy, x1, y1);

  /// 크게 웃는 입 M42 y H58 Q57 73 50 73 Q43 73 42 y Z
  Path _openMouth(double y) => Path()
    ..moveTo(42, y)
    ..lineTo(58, y)
    ..quadraticBezierTo(57, 73, 50, 73)
    ..quadraticBezierTo(43, 73, 42, y)
    ..close();

  void _leaves(Canvas c, {double scale = 1}) {
    c.save();
    c.translate(50, 24);
    c.scale(scale);
    c.translate(-50, -24);
    final g = _fill(_green);
    c.drawPath(
      Path()
        ..moveTo(50, 24)
        ..cubicTo(50, 15, 43, 10, 35, 12)
        ..cubicTo(37, 20, 43, 24, 50, 24)
        ..close(),
      g,
    );
    c.drawPath(
      Path()
        ..moveTo(50, 24)
        ..cubicTo(50, 13, 58, 8, 66, 10)
        ..cubicTo(64, 19, 57, 24, 50, 24)
        ..close(),
      g,
    );
    c.restore();
  }

  void _top(Canvas c) {
    switch (stage) {
      case IljuiStage.seed:
        c.drawPath(
          Path()
            ..moveTo(50, 25)
            ..cubicTo(49, 20, 46, 18, 43, 18)
            ..cubicTo(44, 22, 47, 24, 50, 25)
            ..close(),
          _fill(_green),
        );
      case IljuiStage.sprout:
        _leaves(c);
      case IljuiStage.leaf:
        _leaves(c, scale: 1.45);
      case IljuiStage.bud:
        _leaves(c, scale: 1.45);
        c.drawLine(const Offset(50, 22), const Offset(50, 8), _line(2.4, _green)..strokeCap = StrokeCap.butt);
        _oval(c, 50, 6, 5, 6.5, _fill(_pink));
      case IljuiStage.flower:
        _leaves(c, scale: 1.45);
        c.drawLine(const Offset(50, 22), const Offset(50, 10), _line(2.4, _green)..strokeCap = StrokeCap.butt);
        for (var i = 0; i < 5; i++) {
          c.save();
          c.translate(50, 4);
          c.rotate(i * 72 * math.pi / 180);
          c.translate(-50, -4);
          _oval(c, 50, -4, 4.6, 6.4, _fill(_pink));
          c.restore();
        }
        c.drawCircle(const Offset(50, 4), 4, _fill(const Color(0xFFFFC53D)));
    }
  }

  void _face(Canvas c) {
    final ink = _fill(_ink);
    switch (mood) {
      case IljuiMood.normal:
      case IljuiMood.white:
        _oval(c, 40, 54, 3.6, 5.2, ink);
        _oval(c, 60, 54, 3.6, 5.2, ink);
        c.drawPath(_q(43, 65, 50, 72, 57, 65), _line());
      case IljuiMood.happy:
        c.drawPath(_q(35, 55, 40, 49, 45, 55), _line());
        c.drawPath(_q(55, 55, 60, 49, 65, 55), _line());
        c.drawPath(_openMouth(63), ink);
      case IljuiMood.wink:
        _oval(c, 40, 54, 3.6, 5.2, ink);
        c.drawPath(_q(55, 55, 60, 50, 65, 55), _line());
        c.drawPath(_q(43, 65, 50, 72, 57, 65), _line());
      case IljuiMood.sad: // 앱에 있던 iljui_sad.png(final/iljui-sad.svg)와 같은 얼굴
        _oval(c, 40, 56, 3.4, 4.4, ink);
        _oval(c, 60, 56, 3.4, 4.4, ink);
        c.drawPath(_q(44, 69, 50, 64, 56, 69), _line());
        c.drawLine(const Offset(34, 48), const Offset(43, 45), _line(2.6));
        c.drawLine(const Offset(66, 48), const Offset(57, 45), _line(2.6));
      case IljuiMood.worried:
        _oval(c, 40, 56, 3.4, 4.6, ink);
        _oval(c, 60, 56, 3.4, 4.6, ink);
        c.drawLine(const Offset(34, 48), const Offset(44, 44), _line(2.6));
        c.drawLine(const Offset(66, 48), const Offset(56, 44), _line(2.6));
        c.drawPath(
          Path()
            ..moveTo(43, 68)
            ..quadraticBezierTo(46.5, 65, 50, 68)
            ..quadraticBezierTo(53.5, 71, 57, 68),
          _line(2.8),
        );
        final drop = Path()
          ..moveTo(85, 30)
          ..quadraticBezierTo(90, 39, 85, 42)
          ..quadraticBezierTo(80, 39, 85, 30)
          ..close();
        c.drawPath(drop, _fill(const Color(0xFF9CCBFF)));
        c.drawPath(drop, _line(1.4, _blueDark));
      case IljuiMood.surprised:
        c.drawCircle(const Offset(40, 54), 4.6, ink);
        c.drawCircle(const Offset(60, 54), 4.6, ink);
        c.drawCircle(const Offset(41.4, 52.6), 1.4, _fill(Colors.white));
        c.drawCircle(const Offset(61.4, 52.6), 1.4, _fill(Colors.white));
        _oval(c, 50, 68, 4.2, 5.2, ink);
        final bang = _line(3.2, const Color(0xFFFFB020));
        c.drawLine(const Offset(86, 20), const Offset(82, 34), bang);
        c.drawLine(const Offset(94, 30), const Offset(86, 38), bang);
        c.drawLine(const Offset(78, 14), const Offset(78, 26), bang);
      case IljuiMood.sleepy:
        c.drawPath(_q(35, 55, 40, 59, 45, 55), _line());
        c.drawPath(_q(55, 55, 60, 59, 65, 55), _line());
        c.drawPath(_q(46, 67, 50, 70, 54, 67), _line(2.8));
        for (final (t, x, y, fs) in const [('z', 78.0, 30.0, 13.0), ('Z', 86.0, 18.0, 17.0)]) {
          final tp = TextPainter(
            text: TextSpan(
              text: t,
              style: TextStyle(fontSize: fs, fontWeight: FontWeight.w800, color: const Color(0xFF6B7684)),
            ),
            textDirection: ui.TextDirection.ltr,
          )..layout();
          tp.paint(c, Offset(x, y - tp.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
        }
      case IljuiMood.fight:
        c.drawLine(const Offset(34, 46), const Offset(45, 50), _line(2.8));
        c.drawLine(const Offset(66, 46), const Offset(55, 50), _line(2.8));
        _oval(c, 40, 56, 3.6, 4.8, ink);
        _oval(c, 60, 56, 3.6, 4.8, ink);
        c.drawPath(_openMouth(64), ink);
        c.drawCircle(const Offset(88, 58), 9, _fill(_blue));
        c.drawCircle(const Offset(88, 58), 9, _line(2.6, _blueDark));
        final f = _line(1.6, _blueDark);
        c.drawLine(const Offset(84, 54), const Offset(84, 62), f);
        c.drawLine(const Offset(88, 53), const Offset(88, 62), f);
        c.drawLine(const Offset(92, 54), const Offset(92, 61), f);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    _top(canvas);
    canvas.drawCircle(const Offset(50, 58), 34, _fill(_blue));
    canvas.drawCircle(const Offset(50, 58), 27.5, _line(3, _blueDark));
    final cheek = _fill(const Color(0xFFBDD9FF).withValues(alpha: .9));
    canvas.drawCircle(const Offset(31, 65), 4.5, cheek);
    canvas.drawCircle(const Offset(69, 65), 4.5, cheek);
    _face(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IljuiPainter old) => old.mood != mood || old.stage != stage;
}

/// 일주이 + 말풍선 한 줄. 돈·시간 숫자는 말풍선 밖(기본 글꼴 큰 숫자)에 둔다.
class AriSay extends StatelessWidget {
  final IljuiMood mood;
  final String text;
  final double size;
  final IljuiMotion motion;
  final bool blue;

  const AriSay({
    super.key,
    required this.mood,
    required this.text,
    this.size = 56,
    this.motion = IljuiMotion.pop,
    this.blue = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = blue ? AppColors.primaryLight : AppColors.bgCard;
    final border = blue ? const Color(0xFFCFE2FF) : AppColors.border;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Iljui(size: size, mood: mood, motion: motion),
        const SizedBox(width: 10),
        Flexible(
          child: Padding(
            padding: EdgeInsets.only(bottom: size * .12),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // 꼬리 — 일주이 쪽으로
                Positioned(
                  left: -6,
                  bottom: 12,
                  child: Transform.rotate(
                    angle: math.pi / 4,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: bg,
                        border: Border(
                          left: BorderSide(color: border, width: 1.5),
                          bottom: BorderSide(color: border, width: 1.5),
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: border, width: 1.5),
                  ),
                  child: Text(
                    keepWords(text),
                    style: AppTextStyles.body1.copyWith(fontWeight: FontWeight.w700, height: 1.45),
                  ),
                ),
                // 꼬리와 몸 사이 테두리 선 가리기
                Positioned(left: 1.5, bottom: 12, child: Container(width: 3, height: 13, color: bg)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 일주이 한마디 알림 띠(흰 바탕) — [갈게요] 같은 짧은 답에 반응할 때
void showIljuiSnack(BuildContext context, IljuiMood mood, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.bgCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.border),
        ),
        content: Row(
          children: [
            Iljui(size: 40, mood: mood, motion: IljuiMotion.pop),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(fontSize: AppFontSize.button, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
}

/// 신뢰도 등급 일주이 — 머리 모양(성장 단계) + 등급 글자 배지
class IljuiGrade extends StatelessWidget {
  final String grade; // NEW·C·B·A·S
  final double size;
  final IljuiMood mood;
  final IljuiMotion motion;
  const IljuiGrade({
    super.key,
    required this.grade,
    this.size = 72,
    this.mood = IljuiMood.normal,
    this.motion = IljuiMotion.none,
  });

  static String stageName(String g) => switch (g) {
    'S' => '꽃',
    'A' => '꽃봉오리',
    'B' => '잎',
    'C' => '새싹',
    _ => '씨앗',
  };

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Iljui(size: size, mood: mood, stage: iljuiStageOf(grade), motion: motion),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(AppRadius.full)),
        child: Text(
          '$grade ${stageName(grade)}',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF047857)),
        ),
      ),
    ],
  );
}

/// 일주이 + '알바일주' 워드마크 가로 조합. [onBlue]면 파랑 바탕용 흰 버전.
class AlbailjuLockup extends StatelessWidget {
  final double height;
  final bool onBlue;
  const AlbailjuLockup({super.key, this.height = 26, this.onBlue = false});

  @override
  Widget build(BuildContext context) => Image.asset(
    onBlue ? 'assets/brand/lockup_white.png' : 'assets/brand/lockup.png',
    height: height,
    semanticLabel: '알바일주',
  );
}
