// 앱 공통 부품 한 벌 (12-07 근무 칸 v7, 기그 모양 + 우리 색·글꼴). DESIGN.md '공통 부품' 절이 원본.
// 화면을 만들 땐 Material 기본 ChoiceChip·ListTile·OutlinedButton·TextButton 대신 이것만 쓴다.
// 큰 버튼은 app_ui.dart의 AppPrimaryButton, 시트 머리는 AppSheetHeader를 그대로 쓴다.
import 'package:flutter/material.dart';
import 'package:iljujob/config/app_theme.dart';

import 'app_ui.dart' show AppPressScale;
import 'app_motion.dart';

/// 부품 안 글자 — AppTextStyles에 없는 기그 결(한 단계 가볍게).
abstract final class KitText {
  static const cardTitle = TextStyle(
    fontFamily: 'NotoSansKR',
    fontSize: 14.5,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    height: 1.35,
    letterSpacing: -0.2,
  );
  static const name = TextStyle(
    fontFamily: 'NotoSansKR',
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
    height: 1.35,
  );
  static const meta = TextStyle(
    fontFamily: 'NotoSansKR',
    fontSize: 12,
    fontWeight: FontWeight.w400,
    color: AppColors.textTertiary,
    height: 1.4,
  );
  static const value = TextStyle(
    fontFamily: 'NotoSansKR',
    fontSize: 14,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    height: 1.35,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const big = TextStyle(
    fontFamily: 'NotoSansKR',
    fontSize: 25,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    height: 1.2,
    letterSpacing: -0.5,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const label = TextStyle(
    fontFamily: 'NotoSansKR',
    fontSize: 11,
    fontWeight: FontWeight.w400,
    color: AppColors.textTertiary,
    height: 1.3,
  );
}

// ── 버튼: 큰 파랑(AppPrimaryButton) · 회색 · 카드 머리 작은 알약, 이 셋만 ──

/// 꽉 찬 회색 버튼(보조). 두 개 나란하면 왼쪽.
class AppGrayButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final double height;
  /// 글자 앞 작은 선 아이콘(길찾기·전화·공유처럼 무엇을 하는지 아이콘이 돕는 버튼만)
  final IconData? icon;
  /// 연파랑 — 회색 버튼 옆에서 먼저 누를 쪽(채팅)
  final bool tint;
  const AppGrayButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.height = 44,
    this.icon,
    this.tint = false,
  });

  Color get _fg =>
      onPressed == null ? AppColors.textTertiary : tint ? AppColors.primaryDark : AppColors.textBody;

  @override
  Widget build(BuildContext context) => AppPressScale(
    haptic: false,
    child: SizedBox(
      width: double.infinity,
      height: height,
      child: Material(
        color: tint && onPressed != null ? AppColors.primaryLight : AppColors.bgMuted,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onPressed,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 17, color: _fg),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'NotoSansKR',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: _fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// 글자만 있는 버튼(다시 확인·채용 홍보 신청·로그아웃). Material TextButton 대신 — 물결 없이
/// 누르면 살짝 작아진다. 보이는 글자는 작아도 누르는 칸은 40. [gray]면 회색 글자.
class AppTextLink extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool gray;
  final IconData? icon;
  const AppTextLink(
    this.label, {
    super.key,
    required this.onPressed,
    this.gray = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        onPressed == null
            ? AppColors.textDisabled
            : gray
            ? AppColors.textSecondary
            : AppColors.primaryDark;
    return Semantics(
      button: true,
      child: AppPressScale(
        haptic: false,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              // 한 덩이 글(아이콘은 WidgetSpan) — 폭이 있으면 줄바꿈, 가로 줄 안처럼 폭 제한이 없어도 오류 없이 그린다.
              // Row+Flexible은 부모 Row 안(77곳 중 다수)에서 '폭 무한' 오류를 낸다(12-15 점검)
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                heightFactor: 1,
                child: Text.rich(
                  TextSpan(children: [
                    if (icon != null) ...[
                      WidgetSpan(alignment: PlaceholderAlignment.middle, child: Icon(icon, size: 16, color: color)),
                      const WidgetSpan(child: SizedBox(width: 4)),
                    ],
                    TextSpan(text: label),
                  ]),
                  style: TextStyle(
                    fontFamily: 'NotoSansKR',
                    fontSize: 14,
                    fontWeight: gray ? FontWeight.w500 : FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 카드 머리 오른쪽·줄 오른쪽에 붙는 작은 알약 버튼. [filled]면 파랑, 아니면 회색.
class AppHeadPill extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  const AppHeadPill(
    this.label, {
    super.key,
    required this.onPressed,
    this.filled = true,
  });

  @override
  Widget build(BuildContext context) {
    final bg =
        onPressed == null
            ? AppColors.bgMuted
            : filled
            ? AppColors.primaryDark
            : AppColors.bgMuted;
    final fg =
        onPressed == null
            ? AppColors.textDisabled
            : filled
            ? Colors.white
            : AppColors.textBody;
    // 보이는 알약은 30 높이, 누르는 칸은 40(작은 알약도 손가락이 닿게)
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── 고르기 ──

/// 회색 통 안 흰 알약. 보기·기간·상태처럼 둘~넷 중 하나 고를 때.
class AppSegment<T> extends StatelessWidget {
  final List<(T, String)> items;
  final T value;
  final ValueChanged<T> onChanged;
  final double height; // 화면을 나누는 자리면 44(테두리까지 50)
  const AppSegment({
    super.key,
    this.height = 34,
    required this.items,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: AppColors.bgMuted,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        for (final (v, label) in items)
          Expanded(
            child: Semantics(
              selected: v == value,
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(v),
                child: AnimatedContainer(
                  duration: AppMotion.fast,
                  height: height,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: v == value ? AppColors.bgCard : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    boxShadow:
                        v == value
                            ? const [
                              BoxShadow(
                                color: Color(0x0D000000),
                                blurRadius: 2,
                                offset: Offset(0, 1),
                              ),
                            ]
                            : null,
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight:
                          v == value ? FontWeight.w700 : FontWeight.w400,
                      color:
                          v == value
                              ? AppColors.textPrimary
                              : AppColors.textTertiary,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// 개수 붙은 필터 알약(가로 줄). 고른 것은 연파랑 + 파란 테두리.
class AppFilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const AppFilterPill(
    this.label, {
    super.key,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Center(
          widthFactor: 1,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              color: selected ? AppColors.primaryLight : AppColors.bgCard,
              border: Border.all(
                color: selected ? AppColors.primary : AppColors.border,
              ),
              borderRadius: BorderRadius.circular(AppRadius.full),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? AppColors.primaryDark : AppColors.textBody,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

// ── 숫자·상태 ──

/// 연회색 칸: 작은 라벨 위, 큰 숫자 아래. [onTap]이 있으면 고르기(고른 것 파란 테두리).
class AppNumTile extends StatelessWidget {
  final String label;
  final String value;
  final Color? dot;
  final bool selected;
  final VoidCallback? onTap;
  const AppNumTile({
    super.key,
    required this.label,
    required this.value,
    this.dot,
    this.selected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
      decoration: BoxDecoration(
        color: selected ? AppColors.bgCard : AppColors.bgSoft,
        border: Border.all(
          color: selected ? AppColors.primary : Colors.transparent,
          width: 1.5,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (dot != null) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KitText.label,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(value, style: KitText.big.copyWith(fontSize: 22)),
        ],
      ),
    ),
  );
}

enum AppTone { gray, green, orange }

/// 상태 칩: 회색·초록·주황 셋만. '기록 없음'은 회색(결근이 아님). 빨강 칩은 없다.
class AppStatusChip extends StatelessWidget {
  final String label;
  final AppTone tone;
  const AppStatusChip(this.label, {super.key, this.tone = AppTone.gray});

  static const _look = {
    AppTone.gray: (Color(0xFFF2F3F6), Color(0xFF6B7684)),
    AppTone.green: (Color(0xFFE8F7F0), Color(0xFF0B7A55)),
    AppTone.orange: (Color(0xFFFDF1DF), Color(0xFFB45309)),
  };

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _look[tone]!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fg,
          height: 1.35,
        ),
      ),
    );
  }
}

// ── 사람 색: 사람(직원 id)마다 하나 고정, 달력·직원·출퇴근·급여에서 같은 색 ──

/// 파스텔 짝(글자색, 바탕색). 파랑은 누르는 것 몫이라 없고, 보라·빨강도 쓰지 않는다.
const personPalette = <(Color, Color)>[
  (Color(0xFF0F766E), Color(0xFFE3F4F1)), // 청록
  (Color(0xFF475569), Color(0xFFEEF1F5)), // 회청
  (Color(0xFFB45309), Color(0xFFFDF1DF)), // 호박
  (Color(0xFFBE185D), Color(0xFFFCE8F1)), // 분홍
  (Color(0xFF4D7C0F), Color(0xFFEEF6E2)), // 올리브
  (Color(0xFF9A3412), Color(0xFFFBEAE2)), // 벽돌
];

/// 사람 id → 고정 색. id가 없으면 이름으로.
(Color ink, Color fill) personColor(Object? id, [String? name]) {
  final key =
      id is int
          ? id
          : (int.tryParse('$id') ??
              (name ?? '').codeUnits.fold<int>(0, (a, b) => a + b));
  return personPalette[key.abs() % personPalette.length];
}

/// 사람 이름 칩(달력 칸·고르기). [dense]면 달력 칸용 10px.
class AppPersonChip extends StatelessWidget {
  final String name;
  final Object? id;
  final bool dense;
  final bool selected;
  const AppPersonChip(
    this.name, {
    super.key,
    this.id,
    this.dense = false,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final (ink, fill) = personColor(id, name);
    return Container(
      width: dense ? double.infinity : null,
      padding:
          dense
              ? const EdgeInsets.symmetric(horizontal: 3, vertical: 1)
              : const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: selected ? AppColors.primary : fill,
        borderRadius: BorderRadius.circular(dense ? 3 : AppRadius.full),
      ),
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.clip,
        softWrap: false,
        style: TextStyle(
          fontSize: dense ? 10 : 13,
          fontWeight: dense ? FontWeight.w500 : FontWeight.w600,
          color: selected ? Colors.white : ink,
          height: 1.3,
        ),
      ),
    );
  }
}

/// 사람 동그라미(이름 첫 글자). 목록 줄 맨 앞.
class AppPersonAvatar extends StatelessWidget {
  final String name;
  final Object? id;
  final double size;
  const AppPersonAvatar(this.name, {super.key, this.id, this.size = 36});

  @override
  Widget build(BuildContext context) {
    final (ink, fill) = personColor(id, name);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
      child: Text(
        name.isEmpty ? '?' : name.characters.first,
        style: TextStyle(
          fontSize: size * .36,
          fontWeight: FontWeight.w700,
          color: ink,
        ),
      ),
    );
  }
}

/// 이름 앞 작은 사람 색 점.
class AppPersonDot extends StatelessWidget {
  final Object? id;
  final String? name;
  const AppPersonDot({super.key, this.id, this.name});
  @override
  Widget build(BuildContext context) => Container(
    width: 7,
    height: 7,
    margin: const EdgeInsets.only(right: 6),
    decoration: BoxDecoration(
      color: personColor(id, name).$1,
      shape: BoxShape.circle,
    ),
  );
}

// ── 틀 ──

/// 회색 바탕 위 흰 카드(그림자 없음). [title]·[trailing]이 있으면 머리줄.
class AppCard extends StatelessWidget {
  final String? title;
  final Widget? trailing;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;
  const AppCard({
    super.key,
    this.title,
    this.trailing,
    this.children = const [],
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.only(bottom: 10),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null || trailing != null)
            Padding(
              padding: EdgeInsets.only(bottom: children.isEmpty ? 0 : 8),
              child: Row(
                children: [
                  Expanded(
                    child:
                        title == null
                            ? const SizedBox()
                            : Text(title!, style: KitText.cardTitle),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
            ),
          ...children,
        ],
      ),
    );
    return Padding(
      padding: margin,
      child: Material(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? body : InkWell(onTap: onTap, child: body),
      ),
    );
  }
}

/// 목록 줄: [앞] 제목 / 보조 · 오른쪽 하나. ListTile 대신. 줄 사이 선은 [divider].
class AppRow extends StatelessWidget {
  final Widget? leading;
  final String title;
  final Widget? titleTail;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool divider;
  final bool chevron;
  final Color? titleColor;
  const AppRow({
    super.key,
    this.leading,
    required this.title,
    this.titleTail,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.divider = false,
    this.chevron = false,
    this.titleColor,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration:
          divider
              ? const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.borderSub)),
              )
              : null,
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: KitText.name.copyWith(color: titleColor),
                      ),
                    ),
                    if (titleTail != null) ...[
                      const SizedBox(width: 6),
                      titleTail!,
                    ],
                  ],
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(subtitle!, style: KitText.meta),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          if (chevron)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.textDisabled,
              ),
            ),
        ],
      ),
    ),
  );
}

/// 회색 묶음 칸(입력 값 모음).
class AppFieldGroup extends StatelessWidget {
  final List<Widget> children;
  const AppFieldGroup({super.key, required this.children});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
    decoration: BoxDecoration(
      color: AppColors.bgSoft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

/// 작은 회색 라벨 위 + 굵은 값 + ›. 누르면 고르기 시트.
class AppField extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onTap;
  final bool placeholder;
  const AppField({
    super.key,
    required this.label,
    required this.value,
    this.onTap,
    this.placeholder = false,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: KitText.label),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color:
                        placeholder
                            ? AppColors.textTertiary
                            : AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null)
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.textDisabled,
            ),
        ],
      ),
    ),
  );
}

/// 밑줄 입력칸 꾸밈(라벨은 위 작은 회색, 테두리 상자 없음).
InputDecoration appUnderlineInput(String label, {String? hint}) =>
    InputDecoration(
      labelText: label,
      hintText: hint,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      labelStyle: KitText.label.copyWith(fontSize: 13),
      filled: false,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      border: const UnderlineInputBorder(
        borderSide: BorderSide(color: AppColors.border, width: 1.5),
      ),
      enabledBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: AppColors.border, width: 1.5),
      ),
      focusedBorder: const UnderlineInputBorder(
        borderSide: BorderSide(color: AppColors.primary, width: 1.5),
      ),
    );

/// 카드 안 줄 사이 얇은 선.
const appRowDivider = Divider(
  height: 1,
  thickness: 1,
  color: AppColors.borderSub,
);
