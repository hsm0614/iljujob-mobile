import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
