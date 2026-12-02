import 'package:flutter/material.dart';
import 'package:iljujob/data/services/client_tracking_service.dart';
import 'package:iljujob/presentation/screens/purchase_screen.dart';
import 'package:iljujob/widget/app_ui.dart';

/// 무료 월 한도 소진 안내.
///
/// 막다른 길로 두지 않고 이용권 구매로 이어준다. 공고 등록(post_job_form)과
/// 재등록(quick_post_sheet) 두 경로에서 같은 화면을 쓴다.
/// [message]는 서버 문구('이번 달 무료 등록 3건을 모두 사용했어요.') — 제목과 같은 말이라
/// 건수만 꺼내 '언제 다시 되는지 + 지금 할 수 있는 것'으로 바꿔 보여준다(12-02 대표 승인, 서버 리셋 매월 1일).
Future<void> showFreeLimitSheet(BuildContext context, String message) async {
  final n = RegExp(r'(\d+)건').firstMatch(message)?.group(1) ?? '3';
  final go = await showAppSheet(
    context,
    title: '이번 달 무료 등록을 다 쓰셨어요',
    message: '무료 $n건은 다음 달 1일에 다시 생겨요. 지금 올리려면 즉시게시 이용권을 써 주세요.',
    cancelLabel: '닫기',
    confirmLabel: '즉시게시로 올리기',
  );
  if (!go || !context.mounted) return;
  ClientTrackingService.instance.track('job_post_free_limit_purchase');
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => const PurchasePassScreen(fromPostJob: true),
    ),
  );
}
