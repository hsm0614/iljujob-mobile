import 'dart:convert';

import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../widget/app_ui.dart';

/// 반복 취소 규칙(서버 lib/applyCancelRule.js) — 취소 전에 보여 준다
const applyCancelRule = '7일 안에 3번 취소하면 활동 점수가 깎이고, 5번이면 3일 동안 지원할 수 없어요.';

/// 취소 응답을 보여 준다. 7일 안 2번째부터는 금방 사라지는 알림 대신 창으로 — 경고를 놓치지 않게
Future<void> showApplyCancelResult(BuildContext context, String body) async {
  Map? d;
  try {
    d = jsonDecode(body) as Map?;
  } catch (_) {}
  final msg = d?['message'] is String ? d!['message'] as String : '지원을 취소했어요.';
  if (((d?['cancelCount7d'] as num?) ?? 0) >= 2) {
    await showAppSheet(context, title: '지원을 취소했어요', message: msg.replaceFirst('지원을 취소했어요.', '').trim());
  } else {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

/// 지원 취소 확인 시트(B). 채팅 목록·채팅방 공용. 취소하기를 누르면 true.
Future<bool> showApplyCancelConfirm(BuildContext context, {bool withRule = false}) {
  return showAppSheet(
    context,
    title: '지원 취소하시겠어요?',
    message: '이 공고에 대한 지원이 취소되며, 다시 지원하려면 새로 지원해야 할 수 있어요.',
    confirmLabel: '네, 지원을 취소할게요',
    cancelLabel: '그냥 둘게요',
    destructive: true,
    child: Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: AppColors.bgPage, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.textTertiary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '취소 이후에는 채팅만 남고,\n해당 공고와의 매칭은 해제됩니다.${withRule ? '\n$applyCancelRule' : ''}',
              style: AppTextStyles.caption.copyWith(height: 1.4, color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
    ),
  );
}
