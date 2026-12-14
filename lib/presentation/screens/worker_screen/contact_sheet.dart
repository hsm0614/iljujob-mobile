import 'package:flutter/material.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/widget/app_kit.dart';
import 'package:iljujob/widget/app_ui.dart';

/// [연락하기] 시트 — 할 말 + 전화 + 문자. 옵션을 더 넣을 땐 [extra]에 버튼을 추가한다.
Future<void> showContactSheet(
  BuildContext context, {
  required String script,
  required VoidCallback onCopy,
  required VoidCallback onCall,
  VoidCallback? onSms, // 번호를 모르면(지원 뒤에야 번호를 받는 공고) null — 문자 버튼을 숨긴다
  List<Widget> extra = const [],
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => AppSheetFrame(
      title: '연락하기',
      subtitle: '전화에서 이렇게 말해 보세요',
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.bgCard,
              border: Border.all(color: AppColors.borderSub),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Text(script, style: AppTextStyles.body1),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onCopy,
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('복사'),
            ),
          ),
          const SizedBox(height: 8),
          AppPrimaryButton(
            label: '전화 걸기',
            icon: Icons.call_outlined,
            onPressed: () {
              Navigator.pop(ctx);
              onCall();
            },
          ),
          if (onSms != null) ...[
            const SizedBox(height: 8),
            AppGrayButton(
              height: 52,
              label: '문자 보내기',
              icon: Icons.sms_outlined,
              onPressed: () {
                Navigator.pop(ctx);
                onSms();
              },
            ),
          ],
          ...extra,
        ],
      ),
    ),
  );
}
