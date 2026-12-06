import 'package:flutter/material.dart';
import '../config/app_theme.dart';

/// 상대 프로필 보기(알바생·가게) 두 화면이 같이 쓰는 조각 — 12-06 시안.
/// 파랑은 누르는 것에만 쓴다: 여기 조각은 파랑을 쓰지 않는다.

/// 사실 한 줄(아이콘 + 글). [trust]면 올리브색(믿을 만한 사실).
class ProfileFact extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool trust;
  final double? meter; // 0~1 — 있으면 오른쪽에 가는 막대
  const ProfileFact({
    super.key,
    required this.icon,
    required this.text,
    this.trust = false,
    this.meter,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 26),
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: trust ? AppColors.badgeSafe : AppColors.textSecondary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.body1.copyWith(color: AppColors.textPrimary),
            ),
          ),
          if (meter != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: SizedBox(
                width: 64,
                height: 6,
                child: LinearProgressIndicator(
                  value: meter!.clamp(0.0, 1.0),
                  backgroundColor: AppColors.border,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 회색 글자 칩(누를 수 없는 것).
class ProfileTag extends StatelessWidget {
  final String label;
  final String? count;
  const ProfileTag(this.label, {super.key, this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.bgMuted,
        borderRadius: BorderRadius.circular(AppRadius.xs),
      ),
      child: Text.rich(
        TextSpan(
          style: AppTextStyles.body2.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
          children: [
            TextSpan(text: label),
            if (count != null)
              TextSpan(
                text: ' $count',
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Widget profileTags(Iterable<String> items) => Wrap(
  spacing: 6,
  runSpacing: 6,
  children: [for (final t in items) ProfileTag(t)],
);

/// 왼쪽 이름표 + 오른쪽 값 줄들을 한 흰 판에.
class ProfileKvBlock extends StatelessWidget {
  final List<(String, Widget)> rows;
  final Widget? empty; // rows가 비면 대신 보일 안내
  const ProfileKvBlock({super.key, required this.rows, this.empty});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty && empty == null) return const SizedBox();
    return Container(
      width: double.infinity,
      color: AppColors.bgCard,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(20),
      child:
          rows.isEmpty
              ? empty!
              : Column(
                children: [
                  for (var i = 0; i < rows.length; i++)
                    Container(
                      padding: EdgeInsets.only(
                        top: i == 0 ? 0 : 14,
                        bottom: i == rows.length - 1 ? 0 : 14,
                      ),
                      decoration: BoxDecoration(
                        border:
                            i == 0
                                ? null
                                : const Border(
                                  top: BorderSide(color: AppColors.bgMuted),
                                ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 88,
                            child: Text(
                              rows[i].$1,
                              style: AppTextStyles.body2.copyWith(fontSize: 14),
                            ),
                          ),
                          Expanded(child: rows[i].$2),
                        ],
                      ),
                    ),
                ],
              ),
    );
  }
}

/// 비어 있을 때 한 줄 안내 상자.
class ProfileEmptyBox extends StatelessWidget {
  final String text;
  const ProfileEmptyBox(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    decoration: BoxDecoration(
      color: AppColors.bgSoft,
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: Text(
      text,
      style: AppTextStyles.body2.copyWith(fontSize: 14, height: 1.5),
    ),
  );
}

/// [더 보기] — 눌러 펼친다. 접힌 줄 오른쪽에 안에 든 것의 이름을 흐리게.
class ProfileMore extends StatefulWidget {
  final List<(String, Widget)> sections; // (이름표, 내용)
  const ProfileMore({super.key, required this.sections});

  @override
  State<ProfileMore> createState() => _ProfileMoreState();
}

class _ProfileMoreState extends State<ProfileMore> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    if (widget.sections.isEmpty) return const SizedBox();
    final hint = widget.sections.map((s) => s.$1).take(3).join('·');
    return Container(
      color: AppColors.bgCard,
      margin: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Text(
                      '더 보기',
                      style: AppTextStyles.body1.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: AppTextStyles.body2.copyWith(
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _open
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      color: AppColors.textTertiary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (label, body) in widget.sections) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 16, bottom: 8),
                      child: Text(
                        label,
                        style: AppTextStyles.body2.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    body,
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 펼친 안쪽의 한 줄(왼쪽 글, 오른쪽 흐린 글).
Widget profileItem(String left, [String? right]) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 8),
  child: Row(
    children: [
      Expanded(
        child: Text(
          left,
          style: AppTextStyles.body2.copyWith(
            fontSize: 14,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      if (right != null && right.isNotEmpty) ...[
        const SizedBox(width: 8),
        Text(right, style: AppTextStyles.body2),
      ],
    ],
  ),
);
