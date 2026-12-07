// 바텀시트 공통 틀(#719) — 작은 폰·키보드에서 넘침 없이 뜨고, 버튼이 값을 그대로 돌려주는지.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/config/app_theme.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/picker_sheets.dart';

Future<BuildContext> _host(WidgetTester t, {Size size = const Size(375, 667), double keyboard = 0}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.view.padding = const FakeViewPadding(bottom: 34);
  t.view.viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(t.view.reset);
  late BuildContext ctx;
  await t.pumpWidget(MaterialApp(
    theme: AppTheme.theme,
    home: Builder(builder: (c) {
      ctx = c;
      return const Scaffold();
    }),
  ));
  return ctx;
}

void main() {
  testWidgets('좁은 주 버튼은 큰 글씨 그대로 줄을 바꾸고 높이가 늘어난다', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      home: Builder(builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
        child: Scaffold(body: Center(child: SizedBox(
          width: 170,
          child: AppPrimaryButton(label: '이용권 결제하기', icon: Icons.payment, onPressed: () {}),
        ))),
      )),
    ));
    final button = find.byWidgetPredicate((widget) => widget is ElevatedButton);
    expect(find.descendant(of: button, matching: find.byType(FittedBox)), findsNothing);
    expect(t.getSize(button).height, greaterThan(52));
    expect(t.takeException(), isNull);
  });

  testWidgets('확인 시트: 긴 설명 + child, 확인 = true', (t) async {
    final ctx = await _host(t);
    late Future<bool> r;
    r = showAppSheet(
      ctx,
      title: '즉시게시로 전환할까요?',
      message: '12시간 기다리지 않고 지금 바로 공개해요. ' * 6,
      child: Column(children: List.generate(3, (i) => SizedBox(height: 56, child: Text('카드 $i')))),
      cancelLabel: '취소',
      confirmLabel: '바로 공개',
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.tap(find.text('바로 공개'));
    await t.pumpAndSettle();
    expect(await r, isTrue);
  });

  testWidgets('입력 시트: 키보드가 올라와도 넘치지 않고 아래 버튼이 보인다', (t) async {
    final ctx = await _host(t, keyboard: 300);
    var sent = false;
    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      builder: (_) => AppSheetFrame(
        title: '긴급호출 문구 수정',
        body: Column(children: [
          const TextField(minLines: 3, maxLines: 5),
          for (var i = 0; i < 8; i++) const SizedBox(height: 40, child: Text('줄')),
        ]),
        bottom: AppPrimaryButton(label: '보내기', onPressed: () => sent = true),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.tap(find.text('보내기'));
    expect(sent, isTrue);
  });

  testWidgets('근무 시간 시트: 확인 = (시작, 종료)', (t) async {
    final ctx = await _host(t);
    final r = pickTimeRangeSheet(
      ctx,
      start: const TimeOfDay(hour: 9, minute: 3),
      end: const TimeOfDay(hour: 18, minute: 0),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.tap(find.text('확인'));
    await t.pumpAndSettle();
    // 숫자판은 1분 단위 그대로(굴림 바퀴의 10분 맞춤 없음, 12-07)
    expect(await r, (const TimeOfDay(hour: 9, minute: 3), const TimeOfDay(hour: 18, minute: 0)));
  });

  testWidgets('고르기 줄: 고른 줄에만 체크', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Material(
        child: Column(children: const [
          AppSheetTile(title: '추천순', selected: true),
          AppSheetTile(title: '최신순'),
        ]),
      ),
    ));
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
  });

  testWidgets('선택 시트: 빼기 = false, 바깥 누르기 = null(급여 넣기/빼기를 닫기로 정하지 않음)', (t) async {
    final ctx = await _host(t);
    var r = showAppChoiceSheet(ctx, title: '일정 밖 12분도 넣을까요?', cancelLabel: '빼기', confirmLabel: '넣기');
    await t.pumpAndSettle();
    await t.tap(find.text('빼기'));
    await t.pumpAndSettle();
    expect(await r, isFalse);
    r = showAppChoiceSheet(ctx, title: '일정 밖 12분도 넣을까요?', cancelLabel: '빼기', confirmLabel: '넣기');
    await t.pumpAndSettle();
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(await r, isNull);
  });
}
