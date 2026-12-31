import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/widget/referral_ask_sheet.dart';

void main() {
  testWidgets('추천인 코드: 틀리면 그 자리에서 알려 주고, 맞으면 닫힌다', (tester) async {
    final sent = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => ReferralCodeSheet(submit: (code) async {
                sent.add(code);
                return code == 'MANGO' ? null : '없는 추천인 코드예요.';
              }),
            ),
            child: const Text('열기'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('확인'));
    expect(sent, isEmpty);
    await tester.enterText(find.byType(TextField), 'WRONG');
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.text('없는 추천인 코드예요.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), ' MANGO ');
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(sent, ['WRONG', 'MANGO']);
    expect(find.byType(ReferralCodeSheet), findsNothing);
    expect(find.text('추천인 코드를 확인했어요.'), findsOneWidget);
  });
}
