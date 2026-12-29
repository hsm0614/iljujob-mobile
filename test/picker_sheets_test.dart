import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iljujob/widget/app_ui.dart';
import 'package:iljujob/widget/picker_sheets.dart';

void main() {
  test('숫자판 글자 → 시각', () {
    expect(timeFromDigits('9'), const TimeOfDay(hour: 9, minute: 0));
    expect(timeFromDigits('18'), const TimeOfDay(hour: 18, minute: 0));
    expect(timeFromDigits('930'), const TimeOfDay(hour: 9, minute: 30));
    expect(timeFromDigits('1530'), const TimeOfDay(hour: 15, minute: 30));
    expect(timeFromDigits('2460'), isNull);
    expect(timeFromDigits(''), isNull);
  });

  testWidgets('근무 시간 시트: 출근 네 자리 → 퇴근으로 넘어가고 확인', (t) async {
    (TimeOfDay, TimeOfDay)? got;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => got = await pickTimeRangeSheet(c,
              start: const TimeOfDay(hour: 9, minute: 0), end: const TimeOfDay(hour: 18, minute: 0)),
          child: const Text('열기'),
        ),
      ),
    ));
    await t.tap(find.text('열기'));
    await t.pumpAndSettle();
    for (final k in ['2', '2', '0', '0', '0', '6']) {
      await t.tap(find.text(k).last);
      await t.pump();
    }
    expect(find.textContaining('퇴근은 다음 날'), findsOneWidget);
    await t.tap(find.text('확인'));
    await t.pumpAndSettle();
    expect(got, (const TimeOfDay(hour: 22, minute: 0), const TimeOfDay(hour: 6, minute: 0)));
  });

  testWidgets('공고 근무 시간 시트: 직접 적으면 퇴근으로 넘어가고, 다음 날 퇴근은 확인해야 적용된다', (t) async {
    (TimeOfDay, TimeOfDay)? got;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(onPressed: () async => got = await pickPostTimeSheet(c), child: const Text('열기')),
      ),
    ));
    await t.tap(find.text('열기'));
    await t.pumpAndSettle();
    bool ready() => t.widget<AppPrimaryButton>(find.byType(AppPrimaryButton)).onPressed != null;
    expect(ready(), isFalse); // 비어 있는 시각을 대신 정하지 않는다
    await t.enterText(find.byType(TextField), '2560');
    await t.pumpAndSettle();
    expect(find.textContaining(keepWords('출근 시각을 확인해 주세요')), findsOneWidget);
    await t.enterText(find.byType(TextField), '2200');
    await t.pumpAndSettle();
    expect(find.text('퇴근 시각 · 24시간제'), findsOneWidget);
    await t.enterText(find.byType(TextField), '22');
    await t.pumpAndSettle();
    expect((ready(), find.textContaining(keepWords('출근과 퇴근이 같아요')).evaluate().length), (false, 1));
    await t.enterText(find.byType(TextField), '630');
    await t.pumpAndSettle();
    expect(ready(), isFalse);
    await t.tap(find.text('다음 날 06:30 퇴근 확인'));
    await t.pumpAndSettle();
    expect(find.text(keepWords('22:00 – 다음 날 06:30 · 총 8시간 30분')), findsOneWidget);
    await t.tap(find.text('근무 시간 적용'));
    await t.pumpAndSettle();
    expect(got, (const TimeOfDay(hour: 22, minute: 0), const TimeOfDay(hour: 6, minute: 30)));
  });
}
