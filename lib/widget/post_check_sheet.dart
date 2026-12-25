import 'package:flutter/material.dart';
import 'package:iljujob/widget/app_ui.dart';

/// 공고 등록·수정 서버 되묻기(12-15 제품 1549) — 성별·나이 문구, 급여 0원·협의, 업체명 빈칸.
/// 이 칸을 보내야 서버가 되묻는다(옛 앱은 그대로 통과).
const postCheckFields = {'fairness_check': '1', 'company_check': '1'};

bool isPostCheckCode(Object? code) =>
    code == 'FAIRNESS_CONFIRM' || code == 'PAY_NUMBER_CONFIRM' || code == 'COMPANY_NAME_REQUIRED';

/// 다시 보낼 때 덧붙일 칸을 돌려준다. null이면 사장님이 고치러 간 것(아무것도 안 보냄).
/// 업체명은 '그대로 올리기'가 없다 — 적어야 올라간다.
Future<Map<String, String>?> askPostCheck(BuildContext context, String code, String? message, {bool beforePublish = false}) async {
  if (code == 'COMPANY_NAME_REQUIRED') {
    // ponytail: 시트가 닫히는 중에도 쓰여서 dispose 안 함 — 한 번 쓰고 버리는 작은 컨트롤러
    final ctrl = TextEditingController();
    final ok = await showAppSheet(
      context,
      title: '가게 이름을 알려 주세요',
      message: message ?? '알바생은 가게 이름을 보고 지원해요. 한 번 적으면 다음 공고부터 그대로 써요.',
      cancelLabel: '취소',
      confirmLabel: beforePublish ? '계속하기' : '저장하고 올리기',
      child: TextField(
        controller: ctrl,
        autofocus: true,
        maxLength: 40,
        decoration: const InputDecoration(hintText: '예: 찾다 카페 성수점'),
      ),
    );
    final name = ctrl.text.trim();
    if (!ok || name.isEmpty) return null;
    return {'company_name': name};
  }
  final pay = code == 'PAY_NUMBER_CONFIRM';
  final ok = await showAppSheet(
    context,
    title: pay ? '급여를 숫자로 적어 볼까요?' : '이 문구 그대로 올릴까요?',
    message: message,
    cancelLabel: '고치기',
    confirmLabel: pay && beforePublish ? '협의로 두기' : '그대로 올리기',
  );
  if (!ok) return null;
  return {pay ? 'pay_number_confirmed' : 'fairness_confirmed': '1'};
}
