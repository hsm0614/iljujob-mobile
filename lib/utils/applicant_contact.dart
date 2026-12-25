import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:iljujob/config/constants.dart';
import 'package:iljujob/data/services/authenticated_http_client.dart';
import 'package:iljujob/widget/app_ui.dart';

/// 지원자 번호를 보기 전 용도 확인(지원자 화면·채팅 공통)
Future<bool> confirmApplicantPhone(BuildContext context, String name) => showAppSheet(
  context,
  title: '$name님 전화번호를 볼까요?',
  message: '채용 연락과 일정 조율, 출근 확인에만 이용해 주세요. 전화를 걸면 내 번호가 상대에게 보일 수 있어요.',
  cancelLabel: '취소',
  confirmLabel: '확인하고 보기',
);

/// 지원자 번호 정식 조회 — 서버가 권한을 보고 열람을 기록한다. 채팅 목록에 딸려 온 번호는 쓰지 않는다.
/// 서버가 막으면 그 이유(message)를 담아 던진다
Future<String> fetchApplicantPhone(int applicationId) async {
  final res = await AuthenticatedHttpClient.get(
    Uri.parse('$baseUrl/api/applicants/contact/$applicationId'),
  ).timeout(const Duration(seconds: 10));
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  if (res.statusCode != 200) throw ApplicantContactException(body['message']?.toString() ?? '연락처를 볼 수 없어요.');
  final phone = body['worker_phone']?.toString() ?? '';
  if (phone.isEmpty) throw const ApplicantContactException('등록된 연락처가 없어요.');
  return formatPhone(phone);
}

class ApplicantContactException implements Exception {
  final String message;
  const ApplicantContactException(this.message);
}

String formatPhone(String raw) {
  final d = raw.replaceAll(RegExp(r'\D'), '');
  return switch (d.length) {
    11 => '${d.substring(0, 3)}-${d.substring(3, 7)}-${d.substring(7)}',
    10 => '${d.substring(0, 3)}-${d.substring(3, 6)}-${d.substring(6)}',
    _ => raw,
  };
}
