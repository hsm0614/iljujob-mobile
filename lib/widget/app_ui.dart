import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:iljujob/config/app_theme.dart';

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
          Text(
            label,
            style: TextStyle(
              color: _color,
              fontSize: pill ? AppFontSize.meta : AppFontSize.caption,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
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
    // 모양은 테마(_primaryButtonStyle) 하나에서 — 여기서 다시 정하지 않는다
    const ButtonStyle? style = null;

    final onPressed = loading ? null : this.onPressed;
    final button = SizedBox(
      width: double.infinity,
      height: height,
      child:
          icon == null || loading
              ? ElevatedButton(
                onPressed: onPressed,
                style: style,
                child:
                    loading
                        ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                        : oneLine(label),
              )
              : ElevatedButton.icon(
                onPressed: onPressed,
                icon: Icon(icon, size: 18),
                label: oneLine(label),
                style: style,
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

  const AppBottomNavItem({
    super.key,
    required this.isActive,
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.onTap,
    this.badgeLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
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
                      duration: const Duration(milliseconds: 450),
                      curve: Curves.elasticOut,
                      builder: (_, sc, c) => Transform.scale(scale: sc, child: c),
                      child: Icon(
                        isActive ? activeIcon : icon,
                        size: 21,
                        color:
                            isActive
                                ? AppColors.primary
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
                            color: AppColors.badgeUrgent,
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
                  color: isActive ? AppColors.primary : AppColors.textSecondary,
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

class AppSheetFrame extends StatelessWidget {
  final String? title;

  /// 제목 아래 회색 한 줄(무엇이 되는지). 문단을 넣지 않는다
  final String? subtitle;
  final Widget body;
  final Widget? bottom;
  final EdgeInsetsGeometry bodyPadding;

  /// 기존 호출부의 확인 시트(false)는 설명을 제목 아래에 둔다.
  final bool closeButton;

  const AppSheetFrame({
    super.key,
    this.title,
    this.subtitle,
    required this.body,
    this.bottom,
    EdgeInsetsGeometry? bodyPadding,
    this.closeButton = true,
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
    return Row(
      children: [
        if (cancelLabel != null) ...[
          Expanded(
            child: SizedBox(
              height: 48,
              // 좁은 폭에서 '직원 넣기'가 두 줄로 깨졌다(12-06 점검) — 한 줄로
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
                onPressed: onCancel,
                child: Text(cancelLabel, maxLines: 1, softWrap: false, overflow: TextOverflow.fade),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          flex: cancelLabel == null || destructive ? 1 : 2,
          child: destructive
              ? SizedBox(
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: AppColors.error),
                    onPressed: loading ? null : onConfirm,
                    child: oneLine(confirmLabel),
                  ),
                )
              : AppPrimaryButton(height: 48, label: confirmLabel, onPressed: onConfirm, loading: loading),
        ),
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
        constraints: BoxConstraints(maxHeight: mq.size.height * 0.85),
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
                const SizedBox(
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
                ),
                if (title != null || subtitle != null)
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
}) async {
  final ok = await showModalBottomSheet<bool>(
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
  return ok == true;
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
    duration: const Duration(milliseconds: 900),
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
    this.scale = 0.97,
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
      // 누를 땐 빠르게 들어가고, 뗄 땐 살짝 넘쳤다가(easeOutBack) 제자리 — 고무 버튼 같은 반동
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 90 : 260),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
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
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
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
// ─────────────────────────────────────────────────────────
enum IljuiMood { normal, happy, sad, white }

/// 일주이. [animate]면 숨쉬듯 오르내린다(동작 줄이기 설정이면 멈춤).
class Iljui extends StatefulWidget {
  final double size;
  final IljuiMood mood;
  final bool animate;

  const Iljui({super.key, this.size = 72, this.mood = IljuiMood.normal, this.animate = false});

  @override
  State<Iljui> createState() => _IljuiState();
}

class _IljuiState extends State<Iljui> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2800));

  static const _asset = {
    IljuiMood.normal: 'assets/brand/iljui.png',
    IljuiMood.happy: 'assets/brand/iljui_happy.png',
    IljuiMood.sad: 'assets/brand/iljui_sad.png',
    IljuiMood.white: 'assets/brand/iljui_white.png',
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.animate && !still) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final img = Image.asset(_asset[widget.mood]!, width: widget.size, height: widget.size);
    if (!widget.animate) return img;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) {
        final t = Curves.easeInOut.transform(_c.value);
        return Transform.translate(
          offset: Offset(0, -widget.size * 0.04 * t),
          child: Transform.scale(scaleX: 1 + 0.02 * t, scaleY: 1 - 0.01 * t, child: child),
        );
      },
      child: img,
    );
  }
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
