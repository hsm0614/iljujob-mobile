import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:iljujob/widget/app_ui.dart';
import '../../data/services/work_confirmation_service.dart';
import 'chat_room_controller.dart';
import '../ari/ari_attendance_ui.dart';

enum _Action { measure, request, settings }

Future<void> runChatCheckin(
  BuildContext context,
  ChatRoomController ctrl,
  WorkConfirmation? work, {
  bool retry = false,
}) async {
  if (ctrl.checkinLoading) return;
  String? reason = retry ? work?.checkinRequest?.reason : null;
  while (context.mounted) {
    if (reason == null) {
      final failure = await ctrl.checkinNow(work);
      if (failure == null || !context.mounted) return;
      if (work == null) {
        ctrl.onShowSnackbar?.call('근무 약속을 확인한 뒤 다시 눌러 주세요.');
        await ctrl.fetchWorkConfirmations();
        return;
      }
      final action = await showModalBottomSheet<_Action>(
        context: context,
        isScrollControlled: true,
        builder:
            (sheet) => AppSheetFrame(
              title: '위치를 확인하기 어려워요',
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('사장님께 출근 확인을 요청할까요?'),
                  if (failure.settings)
                    TextButton(
                      onPressed: () => Navigator.pop(sheet, _Action.settings),
                      child: oneLine('설정 열기'),
                    ),
                ],
              ),
              bottom: Row(children: [
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: OutlinedButton(
                      style: ariSecondaryStyle.copyWith(padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4))),
                      onPressed: () => Navigator.pop(sheet, _Action.measure),
                      child: oneLine('위치 다시 확인'),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: AppPrimaryButton(
                  label: '출근 요청',
                  onPressed: () => Navigator.pop(sheet, _Action.request),
                )),
              ]),
            ),
      );
      if (!context.mounted || action == null) return;
      if (action == _Action.settings) {
        await Geolocator.openAppSettings();
        return;
      }
      if (action == _Action.measure) continue;
      reason = failure.reason;
    }
    if (work != null) await ctrl.sendCheckinRequest(work, reason);
    return;
  }
}

Future<String?> showRejectCheckin(BuildContext context) {
  var reason = '';
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder:
        (sheet) => StatefulBuilder(
          builder:
              (context, setState) => AppSheetFrame(
                title: '출근 요청 거절',
                subtitle: '적은 이유는 알바생에게 보여요',
                body: TextField(
                  autofocus: true,
                  maxLength: 200,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: '거절 이유'),
                  onChanged: (value) => setState(() => reason = value.trim()),
                ),
                bottom: AppSheetFrame.actions(
                  confirmLabel: '거절',
                  destructive: true,
                  onConfirm:
                      reason.isEmpty || reason.length > 200
                          ? null
                          : () => Navigator.pop(sheet, reason),
                ),
              ),
        ),
  );
}
