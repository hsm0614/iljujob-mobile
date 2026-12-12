import 'dart:convert';

import 'package:flutter/material.dart';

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
