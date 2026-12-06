// 토스형 공용 부품(#719): 320pt 폰에서 넘치지 않는지 · 내 활동 날짜 줄은 회사 이름부터 줄어드는지.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/presentation/screens/worker_screen/my_applied_jobs_screen.dart';
import 'package:iljujob/widget/app_color_icons.dart';
import 'package:iljujob/widget/app_toss.dart';
import 'package:iljujob/widget/job_list_tile.dart';

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(backgroundColor: Colors.grey, body: ListView(children: [child]))));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('320pt: 날짜 줄 — 회사 이름이 길면 회사 이름만 말줄임, 급여는 다 보인다', (tester) async {
    await _pump(
      tester,
      TossCard(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 52, 14),
          child: CompanyMetaLine(
            company: '주식회사 아주아주긴이름물류센터 평택지점',
            // 테스트 글꼴은 글자마다 14px이라 짧게
            rest: const [
              TextSpan(text: '12.04 · '),
              TextSpan(text: '9만원', style: TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ]),
    );
    expect(tester.takeException(), isNull);
    RenderParagraph para(String s) => tester.renderObject<RenderParagraph>(
        find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().contains(s)));
    expect(para('주식회사').didExceedMaxLines || para('주식회사').size.width < 200, isTrue);
    expect(para('9만원').didExceedMaxLines, isFalse);
  });

  testWidgets('320폭 공고 카드에서 긴 회사명만 줄이고 거리·퇴근 시각·급여는 읽힌다', (t) async {
    await _pump(t, JobListTile(
      company: '아주아주긴회사이름을가진식당 평택점', location: '평택시', distance: '1.2km',
      pay: '120,000원', payType: '일급', negotiablePay: false, sameDayPay: true,
      title: '홀서빙', schedule: '오늘 · 09:00 ~ 18:00', onApply: () {}, onTap: () {},
    ));
    RenderParagraph paragraph(String text) => t.renderObject<RenderParagraph>(
      find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().contains(text)));
    expect(paragraph('아주아주').didExceedMaxLines, isTrue);
    for (final text in ['1.2km', '18:00', '120,000원', '당일지급']) {
      expect(paragraph(text).didExceedMaxLines, isFalse);
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('320pt: 숫자 칸 3개 · 뱃지 줄 넘침 없음', (tester) async {
    await _pump(
      tester,
      TossCard(title: '12월에 일한 금액', action: TossHeaderLink('캘린더', onTap: () {}), children: [
        TossStats([
          TossStat.text('일할 예정', '1,234,000원'),
          TossStat.text('신뢰도', '72점', selected: true),
          TossStat.text('일한 횟수', '120회'),
        ]),
        TossRow(
          icon: AppColorIcon.trust,
          label: 'S등급까지',
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            const Flexible(child: TossBadge('A 높은 신뢰', tone: TossBadgeTone.blue)),
            const SizedBox(width: 6),
            tossValue('28점'),
          ]),
          onTap: () {},
        ),
      ]),
    );
    expect(tester.takeException(), isNull);
  });
}
