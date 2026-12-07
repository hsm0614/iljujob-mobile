import 'package:flutter/material.dart';
import '../../../config/app_theme.dart';

const workColors = [
  Color(0xff0f766e),
  Color(0xff475569),
  Color(0xffb45309),
  Color(0xffbe185d),
];
const workFills = [
  Color(0xffe3f4f1),
  Color(0xffeef1f5),
  Color(0xfffdf1df),
  Color(0xfffce8f1),
];
Color statusColor(String status) => switch (status) {
  'work' || 'working' => AppColors.success,
  'late' => AppColors.badgeUrgent,
  'no' || 'not_in' || 'absent' || 'missing_out' => AppColors.error,
  _ => AppColors.textTertiary,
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
