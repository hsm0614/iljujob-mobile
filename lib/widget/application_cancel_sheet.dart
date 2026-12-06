import 'package:flutter/material.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/widget/app_ui.dart';

typedef ApplicationCancelReason = ({String code, String text});

Future<ApplicationCancelReason?> showApplicationCancelSheet(
  BuildContext context,
) {
  const reasons = {
    'schedule': '일정이 안 맞아요',
    'found_other': '다른 일을 구했어요',
    'pay': '조건이 달라요',
    'far': '거리가 멀어요',
    'other': '그 밖에요',
  };
  String? selected;
  var detail = '';
  return showModalBottomSheet<ApplicationCancelReason>(
    context: context,
    isScrollControlled: true,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, setState) => AppSheetFrame(
                title: '지원을 취소할까요?',
                subtitle: '다시 지원하려면 새로 신청해야 해요. 취소 이유를 골라 주세요.',
                closeButton: false,
                bodyPadding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
                body: Column(
                  children: [
                    for (final entry in reasons.entries)
                      Semantics(
                        checked: selected == entry.key,
                        inMutuallyExclusiveGroup: true,
                        child: InkWell(
                          onTap: () => setState(() => selected = entry.key),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    entry.value,
                                    style: AppTextStyles.body1.copyWith(
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                Icon(
                                  selected == entry.key
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_unchecked,
                                  size: 20,
                                  color:
                                      selected == entry.key
                                          ? AppColors.primary
                                          : AppColors.textDisabled,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (selected == 'other')
                      TextFormField(
                        initialValue: detail,
                        maxLength: 100,
                        decoration: const InputDecoration(
                          labelText: '취소 이유 (선택)',
                        ),
                        onChanged: (value) => detail = value,
                      ),
                  ],
                ),
                bottom: AppSheetFrame.actions(
                  cancelLabel: '그냥 둘게요',
                  onCancel: () => Navigator.pop(ctx),
                  confirmLabel: '취소하기',
                  destructive: true,
                  onConfirm:
                      selected == null
                          ? null
                          : () => Navigator.pop(ctx, (
                            code: selected!,
                            text: selected == 'other' ? detail.trim() : '',
                          )),
                ),
              ),
        ),
  );
}
