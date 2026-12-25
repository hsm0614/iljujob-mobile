// 공통 완료 화면(showAppSuccess): 작은 화면·큰 글씨·여러 날이어도 급여와 버튼에 닿는다
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/widget/app_motion.dart';

import 'support.dart';

void main() {
  setUpAll(loadAppFonts);
  for (final (name, w, h, scale, days) in [
    ('하루-320', 320.0, 568.0, 1.3, 1),
    ('열나흘-320', 320.0, 568.0, 1.3, 14),
    ('이틀-390', 390.0, 844.0, 1.0, 2),
  ]) {
    testWidgets('완료 화면 $name', (t) async {
      String? result;
      await runScreen(
        t,
        () => Builder(builder: (c) => TextButton(
          onPressed: () async => result = await showAppSuccess(
            c,
            title: days > 1 ? '$days일 같이 일하게 됐어요!' : '같이 일하게 됐어요!',
            message: '근무 전날과 당일에 알려 드려요.',
            facts: [
              ('근무지', '달빛식당 강남역 1번 출구 지점'),
              ('날짜', [for (var i = 0; i < days; i++) '1월 ${16 + i}일 (토)'].join('\n')),
              ('시간', '18:40 ~ 21:40'),
              ('급여', '일급 42,000원'),
            ],
            primaryLabel: '캘린더에서 보기',
            secondaryLabel: '채팅으로 돌아가기',
          ),
          child: const Text('열기'),
        )),
        (_) => null,
        () async {
          await t.tap(find.text('열기'));
          await settle(t);
          await shot(t, '완료-$name');
          for (final b in ['캘린더에서 보기', '채팅으로 돌아가기']) {
            expect(t.getRect(find.text(b)).bottom, lessThanOrEqualTo(h));
          }
          await t.ensureVisible(find.text('일급 42,000원'));
          await settle(t);
          expect(t.getRect(find.text('일급 42,000원')).bottom, lessThanOrEqualTo(t.getRect(find.text('캘린더에서 보기')).top));
          await t.tap(find.text('채팅으로 돌아가기'));
          await settle(t);
          expect(result, 'secondary');
        },
        width: w, height: h, scale: scale,
      );
    });
  }
}
