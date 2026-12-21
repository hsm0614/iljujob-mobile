import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/presentation/screens/potrone_screen.dart';
import 'package:iljujob/presentation/screens/signup_client_screen/client_welcome_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const paid = {'merchant_uid': 'order1', 'imp_uid': 'imp_123'};
  test('주문이 다르거나 결제와 무관한 링크는 창을 닫지 않는다', () {
    expect(paymentReturn({}, 'order1', fromLink: true), isNull);
    expect(paymentReturn(paid, 'order2', fromLink: true), isNull);
    expect(paymentReturn(paid, 'order2'), isNull);
    expect(
      paymentReturn({'merchant_uid': 'order1'}, 'order1', fromLink: true),
      isNull,
    );
  });
  test('실패·명시적 취소·영수증 누락을 구분한다', () {
    for (final key in ['imp_success', 'success']) {
      expect(
        paymentReturn(
          {...paid, key: 'false'},
          'order1',
          fromLink: true,
        )?['reason'],
        'gateway_failure',
      );
    }
    expect(
      paymentReturn({'error_msg': '사용자가 결제를 취소하였습니다.'}, 'order1')?['reason'],
      'user_cancel',
    );
    expect(
      paymentReturn({'error_msg': '승인 거절'}, 'order1')?['reason'],
      'gateway_failure',
    );
    expect(
      paymentReturn({'success': 'true'}, 'order1')?['reason'],
      'missing_receipt',
    );
  });
  test('주문과 결제번호가 맞으면 서버 확인으로 보낸다', () {
    for (final data in [
      paid,
      {...paid, 'imp_success': 'true'},
      {...paid, 'success': 'true'},
    ]) {
      expect(paymentReturn(data, 'order1'), {...paid, 'success': true});
    }
  });
  for (final write in [true, false]) {
    testWidgets('가입 뒤 첫 공고 또는 홈으로 한 번만 이동 $write', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 568);
      t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(
        MaterialApp(
          home: const ClientWelcomeScreen(),
          routes: {
            '/client_main': (_) => const Scaffold(body: Text('홈')),
            '/post_job': (_) => const Scaffold(body: Text('작성')),
          },
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text(write ? '첫 공고 올리기' : '나중에 올리기'));
      await t.pumpAndSettle();
      if (write) {
        expect(find.text('작성'), findsOneWidget);
        Navigator.of(t.element(find.text('작성'))).pop();
        await t.pumpAndSettle();
      }
      expect(find.text('홈'), findsOneWidget);
      expect(Navigator.of(t.element(find.text('홈'))).canPop(), isFalse);
    });
  }
}
