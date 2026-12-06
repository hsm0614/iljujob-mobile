import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:iljujob/config/constants.dart';
import '../../data/services/contract_service.dart';
import '../../config/app_theme.dart';
import '../screens/webview_screen.dart';

/// 계약서 열기 — 교부 링크(브라우저에서 열람·인쇄·PDF 저장)
Future<void> openLaborContract(BuildContext context, int confirmId) async {
  final c = await ContractService.forConfirmation(confirmId);
  final url = c?['viewUrl'] as String?;
  if (url == null) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('계약서를 찾을 수 없어요.')));
    return;
  }
  await launchUrl(Uri.parse(url), mode: LaunchMode.inAppBrowserView);
}

/// 알바생: 서명 전에 주소(선택)를 받는다. 비워도 된다. 닫으면 null(서명 안 함), 아니면 적은 주소('' 가능)
Future<String?> askWorkerAddress(BuildContext context) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const WorkerAddressSheet(),
    );

class WorkerAddressSheet extends StatefulWidget {
  const WorkerAddressSheet({super.key});
  @override
  State<WorkerAddressSheet> createState() => _WorkerAddressSheetState();
}

class _WorkerAddressSheetState extends State<WorkerAddressSheet> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom + 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('근로계약서에 서명해요', style: AppTextStyles.h2),
            const SizedBox(height: 4),
            const Text('계약서에 내 주소를 적을 수 있어요. 안 적어도 괜찮아요.', style: AppTextStyles.body2),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('workerAddress'),
              controller: _c,
              maxLength: 100,
              decoration: const InputDecoration(labelText: '주소 (선택)', hintText: '예: 서울 마포구 ○○로 1', counterText: ''),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(onPressed: () => Navigator.pop(context, _c.text.trim()), child: const Text('본인인증하고 서명하기')),
            ),
          ],
        ),
      );
}

/// 일주봇 메시지 [PDF 저장] — 로그인한 당사자에게 10분짜리 링크를 받아 폰 브라우저로 내려받는다
/// (iOS: 파일 앱 '다운로드', 안드로이드: 다운로드 폴더). 새 패키지 없이 브라우저 다운로드를 쓴다
Future<void> openLaborContractPdf(BuildContext context, int contractId) async {
  final c = await ContractService.byId(contractId);
  final url = c?['pdfUrl'] as String?;
  if (url == null) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('계약서를 열 수 없어요.')));
    return;
  }
  await launchUrl(Uri.parse('$url?download=1'), mode: LaunchMode.externalApplication);
}

/// 알바생: 근로계약서 서명 직전 본인인증(가입 때와 같은 다날 PASS·문자). 성공하면 imp_uid, 취소·실패면 null
Future<String?> verifyIdentityForSigning(BuildContext context) async {
  try {
    final r = await http.post(Uri.parse('$baseUrl/api/worker/danal-certification-url'),
        headers: {'Content-Type': 'application/json'});
    final url = (jsonDecode(r.body) as Map)['certificationUrl']?.toString();
    if (url == null || url.isEmpty || !context.mounted) return null;
    return await Navigator.of(context).push<String>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => WebViewScreen(url: url)),
    );
  } catch (e) {
    debugPrint('서명 본인인증 실패: $e');
    return null;
  }
}
