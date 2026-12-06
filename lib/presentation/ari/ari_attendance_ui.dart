import 'package:flutter/material.dart';
import '../../config/app_theme.dart';
import '../../widget/app_ui.dart';

const ariSecondaryStyle = ButtonStyle(
  backgroundColor: WidgetStatePropertyAll(AppColors.bgCard),
  side: WidgetStatePropertyAll(BorderSide(color: AppColors.border)),
);

Widget ariButtonTheme(BuildContext context, Widget child) => OutlinedButtonTheme(
  data: OutlinedButtonThemeData(style: ariSecondaryStyle.merge(OutlinedButtonTheme.of(context).style)),
  child: child,
);

Iterable<Map> ariAttendanceTodos(Map? data) =>
    (data?['todos'] as List? ?? const []).whereType<Map>().where(
      (row) => const {'checkin_request', 'correction', 'disputed', 'missing_out', 'not_in', 'same_device'}.contains(row['kind']),
    );

// 채팅이나 출퇴근에서 요청을 처리하면 오늘 건수를 서버에서 다시 읽는다.
final ariAttendanceChanges = ValueNotifier<int>(0);

Future<bool?> showAriChoiceSheet(
  BuildContext context, {
  required String title,
  String? message,
  required String cancelLabel,
  required String confirmLabel,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  builder:
      (sheet) => ariButtonTheme(
        sheet,
        AppSheetFrame(
          title: title,
          subtitle: message,
          closeButton: false,
          body: const SizedBox.shrink(),
          bodyPadding: const EdgeInsets.only(bottom: 12),
          bottom: AppSheetFrame.actions(
            cancelLabel: cancelLabel,
            onCancel: () => Navigator.pop(sheet, false),
            confirmLabel: confirmLabel,
            onConfirm: () => Navigator.pop(sheet, true),
          ),
        ),
      ),
);

class AriAttendanceNavItem extends StatelessWidget {
  final bool active;
  final int count;
  final VoidCallback onTap;

  const AriAttendanceNavItem({super.key, required this.active, required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) => AppBottomNavItem(
    isActive: active,
    icon: Icons.schedule_outlined,
    activeIcon: Icons.schedule_rounded,
    label: '출퇴근',
    badgeLabel: count > 0 ? (count > 99 ? '99+' : '$count') : null,
    badgeColor: AppColors.error,
    onTap: onTap,
  );
}
