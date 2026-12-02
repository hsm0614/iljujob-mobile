import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:iljujob/config/constants.dart';
import 'package:iljujob/data/services/authenticated_http_client.dart';
import 'package:iljujob/widget/app_ui.dart';

/// 사장님 광고성 정보(혜택·소식) 수신 동의 — 홈에서 한 번만 묻는다.
/// 가입 화면 체크값이 서버에 저장되지 않던 버그(2026-11-03 수정) 때문에
/// 기존 사장님 전원이 '미동의'로 남아 있어 다시 받는다.
/// '괜찮아요'는 서버를 부르지 않는다 — 지금 받고 있는 알림 설정을 바꾸지 않기 위해서.
class MarketingConsentSheet {
  static const _askedKey = 'client_marketing_consent_asked_v1';

  static Future<void> maybeShow(BuildContext context, {required bool agreed}) async {
    if (agreed) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_askedKey) == true) return;
    await prefs.setBool(_askedKey, true);
    if (!context.mounted) return;

    final accepted = await showAppSheet(
      context,
      title: '혜택 소식을 받아보시겠어요?',
      message:
          '이용권 할인, 새 기능, 채용 팁을 문자와 앱 알림으로 보내드려요. '
          '선택 사항이고, 마이페이지 > 알림 설정에서 언제든 끌 수 있어요.',
      cancelLabel: '괜찮아요',
      confirmLabel: '받을게요',
    );

    if (accepted != true || !context.mounted) return;
    try {
      final res = await AuthenticatedHttpClient.postJson(
        Uri.parse('$baseUrl/api/client/marketing-consent'),
        body: {'agreed': true},
      );
      if (!context.mounted) return;
      final now = DateTime.now();
      // 처리 결과 통지(정보통신망법 제50조 ⑦): 전송자·일자·처리 내용
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(res.statusCode == 200
            ? '알바일주 혜택 소식 수신에 동의하셨어요 (${now.year}. ${now.month}. ${now.day}.)'
            : '저장하지 못했어요. 알림 설정에서 다시 켜 주세요.'),
      ));
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('저장하지 못했어요. 알림 설정에서 다시 켜 주세요.')),
      );
    }
  }
}
