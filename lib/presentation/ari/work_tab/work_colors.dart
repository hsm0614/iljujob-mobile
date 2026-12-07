import 'package:flutter/material.dart';
import '../../../config/app_theme.dart';
import '../../../widget/app_kit.dart';

// 사람·현장 색은 공통 부품 personPalette 하나(달력·직원·출퇴근·급여 같은 색). 4개 묶음은 옛 호출 호환.
final workColors = [for (final p in personPalette.take(4)) p.$1];
final workFills = [for (final p in personPalette.take(4)) p.$2];

/// 상태 → 칩 톤. 기록 없음·퇴근 기록 없음은 회색(결근이 아님), 빨강 없음.
AppTone statusTone(String status) => switch (status) {
  'work' || 'working' || 'done' || 'ok' || 'on_time' => AppTone.green,
  'late' || 'pending_fix' => AppTone.orange,
  _ => AppTone.gray,
};
Color statusColor(String status) => switch (statusTone(status)) {
  AppTone.green => const Color(0xFF0B7A55),
  AppTone.orange => const Color(0xFFB45309),
  AppTone.gray => AppColors.textTertiary,
};

/// 시안의 빈자리와 예정 근무에 쓰는 점선 테두리.
class WorkDashedBorder extends CustomPainter {
  final Color color;
  const WorkDashedBorder(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 2 || size.height < 2) return;
    final path =
        Path()..addRRect(
          RRect.fromRectAndRadius(
            (Offset.zero & size).deflate(.75),
            const Radius.circular(AppRadius.xs),
          ),
        );
    final pen =
        Paint()
          ..color = color
          ..strokeWidth = 1.5
          ..style = PaintingStyle.stroke;
    for (final metric in path.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 7) {
        canvas.drawPath(metric.extractPath(at, at + 4), pen);
      }
    }
  }

  @override
  bool shouldRepaint(WorkDashedBorder oldDelegate) =>
      oldDelegate.color != color;
}
